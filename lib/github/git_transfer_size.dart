import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_history.dart';

/// 変更一覧に対して集計した更新ファイル容量のサマリーを保持します。
class GitChangeSizeSummary {
  /// 合計バイト数、相対パスごとの容量、集計対象ファイル数、削除ファイル数を指定して生成します。
  const GitChangeSizeSummary({
    required this.totalBytes,
    required this.fileSizes,
    required this.countedFileCount,
    required this.deletedFileCount,
  });

  /// 変更が存在しない場合や対象ディレクトリが無効な場合の空サマリーです。
  static const GitChangeSizeSummary empty = GitChangeSizeSummary(
    totalBytes: 0,
    fileSizes: <String, int>{},
    countedFileCount: 0,
    deletedFileCount: 0,
  );

  /// 追加・変更されたファイルの合計バイト数です。
  final int totalBytes;

  /// リポジトリルートからの相対パスごとのファイルバイト数です。
  final Map<String, int> fileSizes;

  /// 容量を集計できた追加・変更ファイルの数です。
  final int countedFileCount;

  /// 変更一覧に含まれる削除ファイルの数です。
  final int deletedFileCount;
}

/// Git の変更一覧や作業ツリースナップショットから更新ファイル容量を安全に集計します。
class GitTransferSizeCalculator {
  const GitTransferSizeCalculator._();

  static const String _gitDirectoryName = '.git';
  static const String _savePrefix = '.novellog-save-';
  static const String _importPrefix = '.novellog-import-';

  /// 指定されたプロジェクト内の変更一覧について、パス境界を検証しながら更新容量を集計します。
  ///
  /// `..` を含むパスや絶対パス、プロジェクト外のパス、シンボリックリンク経由のパスは除外します。
  /// [GitChangeKind.added] と [GitChangeKind.modified] のファイル容量を合算し、
  /// [GitChangeKind.deleted] は削除件数としてカウントします。
  static GitChangeSizeSummary measureChanges(
    Directory project,
    List<GitChange> changes,
  ) {
    final root = _normalizeProjectDirectory(project);
    if (root == null || changes.isEmpty) {
      return GitChangeSizeSummary.empty;
    }

    var totalBytes = 0;
    var countedFileCount = 0;
    var deletedFileCount = 0;
    final fileSizes = <String, int>{};
    final seenPaths = <String>{};

    for (final change in changes) {
      final segments = _parseSafeRelativeSegments(change.path);
      if (segments == null) {
        continue;
      }
      final targetPath = p.normalize(p.joinAll([root, ...segments]));
      if (!p.isWithin(root, targetPath)) {
        continue;
      }
      final normalizedKey = segments.join('/');
      if (!seenPaths.add(normalizedKey)) {
        continue;
      }

      if (change.kind == GitChangeKind.deleted) {
        if (!_hasSymlinkAlongExistingPrefix(root, segments)) {
          deletedFileCount += 1;
        }
        continue;
      }

      final file = _resolveSafeRegularFile(root, segments);
      if (file == null) {
        continue;
      }

      final int size;
      try {
        size = file.lengthSync();
      } on FileSystemException {
        continue;
      }

      fileSizes[change.path] = size;
      if (size > 0) {
        totalBytes += size;
      }
      countedFileCount += 1;
    }

    return GitChangeSizeSummary(
      totalBytes: totalBytes,
      fileSizes: Map<String, int>.unmodifiable(fileSizes),
      countedFileCount: countedFileCount,
      deletedFileCount: deletedFileCount,
    );
  }

  /// `fastForward` などの同期前後で更新容量を比較するため、作業ツリー内ファイルのスナップショットを取得します。
  ///
  /// `.git` および一時保存ディレクトリ（`.novellog-save-*` / `.novellog-import-*`）と
  /// シンボリックリンクは除外し、`.novellog/graphs/*.json` を含む通常ファイルを記録します。
  static Map<String, ({int size, int modifiedMicros})> captureWorktreeSnapshot(
    Directory project,
  ) {
    final root = _normalizeProjectDirectory(project);
    if (root == null) {
      return const <String, ({int size, int modifiedMicros})>{};
    }

    final snapshot = <String, ({int size, int modifiedMicros})>{};
    final stack = <Directory>[Directory(root)];

    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      final List<FileSystemEntity> entries;
      try {
        entries = current.listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }

      for (final entity in entries) {
        final entityPath = p.normalize(entity.path);
        if (!p.isWithin(root, entityPath)) {
          continue;
        }
        final name = p.basename(entityPath);
        if (_isIgnoredSegment(name)) {
          continue;
        }

        final FileSystemEntityType type;
        try {
          type = FileSystemEntity.typeSync(entityPath, followLinks: false);
        } on FileSystemException {
          continue;
        }

        if (type == FileSystemEntityType.directory) {
          stack.add(Directory(entityPath));
          continue;
        }
        if (type != FileSystemEntityType.file) {
          // シンボリックリンク等の通常ファイル以外はスキップします。
          continue;
        }

        try {
          final stat = File(entityPath).statSync();
          if (stat.type != FileSystemEntityType.file) {
            continue;
          }
          final relativePath = p.posix.joinAll(
            p.split(p.relative(entityPath, from: root)),
          );
          snapshot[relativePath] = (
            size: stat.size,
            modifiedMicros: stat.modified.microsecondsSinceEpoch,
          );
        } on FileSystemException {
          continue;
        }
      }
    }

    return Map<String, ({int size, int modifiedMicros})>.unmodifiable(snapshot);
  }

  /// 同期前後のスナップショットを比較し、追加または更新されたファイルの合計バイト数を返します。
  static int measureSnapshotUpdateBytes(
    Map<String, ({int size, int modifiedMicros})> before,
    Map<String, ({int size, int modifiedMicros})> after,
  ) {
    var totalBytes = 0;
    for (final entry in after.entries) {
      final previous = before[entry.key];
      if (previous == null ||
          previous.size != entry.value.size ||
          previous.modifiedMicros != entry.value.modifiedMicros) {
        if (entry.value.size > 0) {
          totalBytes += entry.value.size;
        }
      }
    }
    return totalBytes;
  }

  /// バイト数を画面表示向けの読みやすい単位文字列（`B` / `KB` / `MB` / `GB`）へ整形します。
  static String formatBytes(int bytes) {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  static String? _normalizeProjectDirectory(Directory project) {
    final root = p.normalize(project.absolute.path);
    try {
      if (FileSystemEntity.typeSync(root, followLinks: false) !=
          FileSystemEntityType.directory) {
        return null;
      }
      return root;
    } on FileSystemException {
      return null;
    }
  }

  static List<String>? _parseSafeRelativeSegments(String rawPath) {
    if (rawPath.isEmpty || rawPath.contains('\u0000')) {
      return null;
    }
    if (p.isAbsolute(rawPath) ||
        p.posix.isAbsolute(rawPath) ||
        p.windows.isAbsolute(rawPath)) {
      return null;
    }
    // Windows のドライブ文字付き相対パス（例: C:secret.txt）を拒否します。
    if (rawPath.length >= 2 && rawPath[1] == ':') {
      return null;
    }
    final segments = rawPath.split(RegExp(r'[/\\]'));
    if (segments.isEmpty) {
      return null;
    }
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') {
        return null;
      }
    }
    return segments;
  }

  static bool _hasSymlinkAlongExistingPrefix(
    String root,
    List<String> segments,
  ) {
    var current = root;
    try {
      for (final segment in segments) {
        current = p.join(current, segment);
        final type = FileSystemEntity.typeSync(current, followLinks: false);
        if (type == FileSystemEntityType.link) {
          return true;
        }
        if (type == FileSystemEntityType.notFound) {
          return false;
        }
      }
      return false;
    } on FileSystemException {
      return true;
    }
  }

  static File? _resolveSafeRegularFile(String root, List<String> segments) {
    var current = root;
    try {
      for (var i = 0; i < segments.length; i++) {
        current = p.join(current, segments[i]);
        final expected = i == segments.length - 1
            ? FileSystemEntityType.file
            : FileSystemEntityType.directory;
        if (FileSystemEntity.typeSync(current, followLinks: false) !=
            expected) {
          return null;
        }
      }
      return File(current);
    } on FileSystemException {
      return null;
    }
  }

  static bool _isIgnoredSegment(String name) {
    return name.toLowerCase() == _gitDirectoryName ||
        name.startsWith(_savePrefix) ||
        name.startsWith(_importPrefix);
  }
}
