import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// ローカルライブラリ操作で発生する、ユーザーへ通知すべき例外を表します。
class LibraryException implements Exception {
  const LibraryException(this.message);

  final String message;

  @override
  String toString() => 'LibraryException: $message';
}

/// 読み込んだ原稿の本文と、保存時に維持すべき書式情報を保持します。
class Draft {
  const Draft(this.text, this.lineEnding, this.hasBom);

  final String text;
  final String lineEnding;
  final bool hasBom;

  /// 外部からの貼り付け等で混入し得る CRLF・CR を LF へ統一します。
  static String normalizeLineEndings(String text) =>
      text.replaceAll(RegExp(r'\r\n|\r'), '\n');

  /// UTF-8 バイト列を検証し、BOM と統一された改行コードを保持した原稿へ変換します。
  static Draft decode(List<int> bytes) {
    final hasBom =
        bytes.length >= 3 &&
        bytes[0] == 239 &&
        bytes[1] == 187 &&
        bytes[2] == 191;
    final String text;
    try {
      text = utf8.decode(hasBom ? bytes.sublist(3) : bytes);
    } on FormatException {
      throw const LibraryException('UTF-8 として読み込めませんでした。');
    }
    final endings = RegExp(
      r'\r\n|\r|\n',
    ).allMatches(text).map((match) => match[0]!).toSet();
    if (endings.length > 1) {
      throw const LibraryException('複数の改行コードが混在しています。');
    }
    return Draft(
      normalizeLineEndings(text),
      endings.firstOrNull ?? '\n',
      hasBom,
    );
  }

  /// 改行コードを正規化したうえで、元の BOM と改行コードを維持して UTF-8 化します。
  List<int> encode(String text) => [
    if (hasBom) ...[239, 187, 191],
    ...utf8.encode(normalizeLineEndings(text).replaceAll('\n', lineEnding)),
  ];
}

/// ごみ箱に退避された項目のメタデータを表します。
class TrashItem {
  const TrashItem({
    required this.id,
    required this.name,
    required this.originalSegments,
    required this.isDirectory,
    required this.isProject,
    required this.deletedAt,
  });

  final String id;
  final String name;
  final List<String> originalSegments;
  final bool isDirectory;
  final bool isProject;
  final DateTime deletedAt;

  /// 元の場所をスラッシュ区切りで表示用に返します。
  String get originalLocationLabel => originalSegments.join('/');

  /// 復元先の経路情報を持っているかどうかを返します。
  bool get canRestore => originalSegments.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'originalSegments': originalSegments,
    'isDirectory': isDirectory,
    'isProject': isProject,
    'deletedAt': deletedAt.toIso8601String(),
  };

  static TrashItem? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id'];
    final name = raw['name'];
    final segments = raw['originalSegments'];
    final isDirectory = raw['isDirectory'];
    final isProject = raw['isProject'];
    final deletedAtRaw = raw['deletedAt'];
    if (id is! String ||
        name is! String ||
        segments is! List ||
        isDirectory is! bool ||
        isProject is! bool ||
        deletedAtRaw is! String) {
      return null;
    }
    final parsedSegments = segments.whereType<String>().toList();
    if (parsedSegments.length != segments.length) return null;
    final deletedAt = DateTime.tryParse(deletedAtRaw);
    if (deletedAt == null) return null;
    return TrashItem(
      id: id,
      name: name,
      originalSegments: parsedSegments,
      isDirectory: isDirectory,
      isProject: isProject,
      deletedAt: deletedAt,
    );
  }
}

/// 端末内の作品ディレクトリ、設定、ごみ箱を安全に管理するファイル層です。
class LocalLibrary {
  LocalLibrary(Directory root)
    : root = Directory(p.normalize(root.absolute.path));

  /// アプリのローカルデータ保存先ディレクトリです。
  final Directory root;

  static const String _stagingPrefix = '.novellog-save-';
  static const String _importPrefix = '.novellog-import-';
  static const String _appSettingsKey = 'appSettings';

  static final RegExp _invalidNameChars = RegExp(r'[<>:"/\\|?*\x00-\x1f]');

  /// Windows と同期した際にチェックアウト不能となる予約デバイス名を検出します。
  static final RegExp _windowsReservedName = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
    caseSensitive: false,
  );

  Directory get _projects => Directory(p.join(root.path, 'projects'));

  Directory get _trash => Directory(p.join(root.path, 'trash'));

  File get _preferences => File(p.join(root.path, 'preferences.json'));

  File get _trashMetadata => File(p.join(root.path, 'trash_metadata.json'));

  /// 設定ファイルを読み込みます。破損や読み取り失敗時は既定値として空マップを返します。
  Map<String, dynamic> _readPreferences() {
    try {
      if (!_preferences.existsSync()) return {};
      final data = jsonDecode(_preferences.readAsStringSync());
      return data is Map<String, dynamic> ? data : {};
    } on FormatException {
      return {};
    } on FileSystemException {
      return {};
    }
  }

  /// 保存されているテーマ名を取得します。
  String? get theme {
    final value = _readPreferences()['theme'];
    return value is String ? value : null;
  }

  /// テーマ名を永続化します。構造化設定が存在する場合は themeMode も同期します。
  void setTheme(String name) {
    final prefs = _readPreferences();
    final next = <String, dynamic>{...prefs, 'theme': name};
    final rawAppSettings = prefs[_appSettingsKey];
    if (rawAppSettings is Map) {
      final updatedSettings = <String, dynamic>{
        for (final entry in rawAppSettings.entries)
          if (entry.key is String) entry.key as String: entry.value,
      };
      updatedSettings['themeMode'] = name;
      next[_appSettingsKey] = updatedSettings;
    }
    _writePreferences(next);
  }

  /// 構造化されたアプリ設定を読み込みます。未設定または破損時は空マップを返します。
  Map<String, dynamic> readAppSettings() {
    final raw = _readPreferences()[_appSettingsKey];
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }

  /// 構造化されたアプリ設定を永続化し、`themeMode` 変更時は既存の `theme` も同期します。
  void writeAppSettings(Map<String, dynamic> settings) {
    final prefs = _readPreferences();
    final sanitized = Map<String, dynamic>.from(settings);
    final next = <String, dynamic>{...prefs, _appSettingsKey: sanitized};
    final themeMode = sanitized['themeMode'];
    if (themeMode is String && themeMode.isNotEmpty) {
      next['theme'] = themeMode;
    }
    _writePreferences(next);
  }

  /// 保存されている Git コミット作成者情報を取得します。
  ({String name, String email})? get gitAuthor {
    final settings = _readPreferences();
    final rawName = settings['gitAuthorName'];
    final rawEmail = settings['gitAuthorEmail'];
    if (rawName is! String || rawEmail is! String) return null;
    final name = rawName.trim();
    final email = rawEmail.trim();
    if (name.isEmpty ||
        email.isEmpty ||
        name.contains(RegExp(r'[\r\n]')) ||
        email.contains(RegExp(r'[\r\n]'))) {
      return null;
    }
    return (name: name, email: email);
  }

  /// Git コミット作成者情報を永続化します。
  void setGitAuthor({required String name, required String email}) {
    final trimmedName = name.trim();
    final trimmedEmail = email.trim();
    if (trimmedName.isEmpty ||
        trimmedEmail.isEmpty ||
        trimmedName.contains(RegExp(r'[\r\n]')) ||
        trimmedEmail.contains(RegExp(r'[\r\n]'))) {
      throw const LibraryException('作成者名とメールアドレスを正しく入力してください。');
    }
    _writePreferences({
      ..._readPreferences(),
      'gitAuthorName': trimmedName,
      'gitAuthorEmail': trimmedEmail,
    });
  }

  /// 最近開いた順でプロジェクト一覧を返します。
  List<Directory> projects() {
    _projects.createSync(recursive: true);
    final recent = _readPreferences()['recent'];
    final ranks = <String, int>{
      if (recent is List)
        for (final (index, name) in recent.indexed)
          if (name is String) name: index,
    };
    return _projects
        .listSync(followLinks: false)
        .whereType<Directory>()
        .where((dir) => !p.basename(dir.path).startsWith('.'))
        .toList()
      ..sort((a, b) {
        final aName = p.basename(a.path);
        final bName = p.basename(b.path);
        final rank = (ranks[aName] ?? ranks.length).compareTo(
          ranks[bName] ?? ranks.length,
        );
        return rank == 0 ? aName.compareTo(bName) : rank;
      });
  }

  /// 作品直下の Git 管理領域を確認します。
  bool hasGitDirectory(Directory project) {
    try {
      _checkProject(project);
      return FileSystemEntity.typeSync(
            p.join(project.path, '.git'),
            followLinks: false,
          ) ==
          FileSystemEntityType.directory;
    } on LibraryException {
      return false;
    } on FileSystemException {
      return false;
    }
  }

  /// 指定したプロジェクトを最近開いた先頭へ記録します。
  void markOpened(Directory project) {
    _checkProject(project);
    final settings = _readPreferences();
    final recent = settings['recent'];
    final name = p.basename(project.path);
    _writePreferences({
      ...settings,
      'recent': [
        name,
        if (recent is List)
          ...recent.whereType<String>().where((v) => v != name),
      ],
    });
  }

  void _writePreferences(Map<String, dynamic> values) {
    root.createSync(recursive: true);
    _atomicWrite(_preferences, utf8.encode(jsonEncode(values)));
  }

  /// 新しいプロジェクトディレクトリを作成します。
  Directory createProject(String name) {
    _projects.createSync(recursive: true);
    return Directory(_available(_projects, name))..createSync();
  }

  /// クローンが完了してから、作業ツリー全体を作品一覧に登録します。
  Future<Directory> importProject(
    String name,
    Future<void> Function(Directory checkout) populate,
  ) async {
    _projects.createSync(recursive: true);
    _available(_projects, name);
    final staging = _projects.createTempSync(_importPrefix);
    final checkout = Directory(p.join(staging.path, 'checkout'));
    try {
      await populate(checkout);
      if (FileSystemEntity.typeSync(checkout.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(
                p.join(checkout.path, '.git'),
                followLinks: false,
              ) !=
              FileSystemEntityType.directory) {
        throw const LibraryException('クローンしたリポジトリを開けませんでした。');
      }
      return checkout.renameSync(_available(_projects, name));
    } finally {
      _deleteIfExists(staging);
    }
  }

  /// 起動時に前回中断されたクローンの一時領域を掃除します。
  void cleanupInterruptedImports() {
    try {
      if (FileSystemEntity.typeSync(_projects.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      for (final entry in _projects.listSync(followLinks: false)) {
        if (entry is Directory &&
            p.basename(entry.path).startsWith(_importPrefix)) {
          _deleteIfExists(entry);
        }
      }
    } on FileSystemException {
      // 一時領域の一覧を読めない場合もアプリを起動できます。
    }
  }

  /// プロジェクト名を変更し、最近開いた一覧の記録も追従させます。
  Directory renameProject(Directory project, String newName) {
    _checkProject(project);
    final oldName = p.basename(project.path);
    if (oldName == newName) return project;
    final targetPath = _available(_projects, newName);
    final renamed = project.renameSync(targetPath);
    final settings = _readPreferences();
    final recent = settings['recent'];
    if (recent is List) {
      final updated = recent
          .whereType<String>()
          .map((item) => item == oldName ? newName : item)
          .toList();
      _writePreferences({...settings, 'recent': updated});
    }
    return renamed;
  }

  /// プロジェクト全体をごみ箱へ退避し、最近開いた一覧から取り除きます。
  void trashProject(Directory project) {
    _checkProject(project);
    final name = p.basename(project.path);
    _moveToTrash(project, originalSegments: [name], isProject: true);
    final settings = _readPreferences();
    final recent = settings['recent'];
    if (recent is List) {
      final updated = recent
          .whereType<String>()
          .where((item) => item != name)
          .toList();
      _writePreferences({...settings, 'recent': updated});
    }
  }

  /// 指定ディレクトリ内のフォルダおよび対応原稿ファイルの一覧を返します。
  ///
  /// 隠し項目、Git 内部項目、シンボリックリンクは除外します。
  List<FileSystemEntity> entries(Directory directory) {
    _check(directory, FileSystemEntityType.directory);
    return directory.listSync(followLinks: false).where((entry) {
      final name = p.basename(entry.path);
      return !name.startsWith('.') &&
          (entry is Directory || (entry is File && _isDraft(name)));
    }).toList()..sort((a, b) {
      if (a is Directory && b is! Directory) return -1;
      if (a is! Directory && b is Directory) return 1;
      return p.basename(a.path).compareTo(p.basename(b.path));
    });
  }

  /// 指定フォルダ内で重複しない新規原稿ファイル名の初期候補を返します。
  String suggestDraftName(
    Directory parent, {
    String baseName = '無題',
    String extension = '.txt',
  }) {
    _check(parent, FileSystemEntityType.directory);
    var candidate = '$baseName$extension';
    var suffix = 2;
    while (FileSystemEntity.typeSync(
          p.join(parent.path, candidate),
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound) {
      candidate = '$baseName$suffix$extension';
      suffix++;
    }
    return candidate;
  }

  /// 指定フォルダ配下に新しいサブフォルダを作成します。
  Directory createFolder(Directory parent, String name) {
    _check(parent, FileSystemEntityType.directory);
    return Directory(_available(parent, name))..createSync();
  }

  /// 指定フォルダ配下に新しい原稿ファイルを作成します。
  File createDraft(Directory parent, String name) {
    _check(parent, FileSystemEntityType.directory);
    if (!_isDraft(name)) {
      throw const LibraryException('拡張子は .txt、.md、.markdown のいずれかを指定してください。');
    }
    return File(_available(parent, name))..createSync(exclusive: true);
  }

  /// 原稿ファイルを読み込み、UTF-8 と改行コードを検証します。
  Draft read(File file) {
    _check(file, FileSystemEntityType.file);
    return Draft.decode(file.readAsBytesSync());
  }

  /// 原稿ファイルを元の書式を保ったまま原子的に保存します。
  void save(File file, Draft format, String text) {
    _check(file, FileSystemEntityType.file);
    _atomicWrite(file, format.encode(text));
  }

  /// プロジェクト内のファイルまたはフォルダの名前を変更します。
  FileSystemEntity rename(FileSystemEntity entry, String name) {
    _checkEntry(entry);
    if (p.basename(entry.path) == name) return entry;
    if (entry is File && !_isDraft(name)) {
      throw const LibraryException('拡張子は .txt、.md、.markdown のいずれかを指定してください。');
    }
    return entry.renameSync(_available(entry.parent, name));
  }

  /// プロジェクト内のファイルまたはフォルダを同じプロジェクト内の別フォルダへ移動します。
  FileSystemEntity move(FileSystemEntity entry, Directory destination) {
    _checkEntry(entry);
    _check(destination, FileSystemEntityType.directory);
    final base = p.normalize(_projects.absolute.path);
    final source = p.normalize(entry.absolute.path);
    final target = p.normalize(destination.absolute.path);
    if (p.split(p.relative(source, from: base)).first !=
        p.split(p.relative(target, from: base)).first) {
      throw const LibraryException('同じプロジェクト内を指定してください。');
    }
    if (source == target || p.isWithin(source, target)) {
      throw const LibraryException('自身のフォルダ内には移動できません。');
    }
    if (p.dirname(source) == target) return entry;
    return entry.renameSync(_available(destination, p.basename(source)));
  }

  /// プロジェクト内のファイルまたはフォルダをごみ箱へ退避します。
  void trash(FileSystemEntity entry) {
    _checkEntry(entry);
    final base = p.normalize(_projects.absolute.path);
    final normalized = p.normalize(entry.absolute.path);
    final segments = p.split(p.relative(normalized, from: base));
    _moveToTrash(entry, originalSegments: segments, isProject: false);
  }

  /// ごみ箱に保管されている項目を新しい順で返します。
  List<TrashItem> trashItems() {
    if (!_trash.existsSync()) return const [];
    final recorded = _readTrashMetadata();
    final recordedById = <String, TrashItem>{
      for (final item in recorded) item.id: item,
    };
    final result = <TrashItem>[];

    for (final bucket in _trash.listSync(followLinks: false)) {
      if (bucket is! Directory) continue;
      final id = p.basename(bucket.path);
      final meta = recordedById[id];
      if (meta != null) {
        final storedPath = p.join(bucket.path, meta.name);
        if (FileSystemEntity.typeSync(storedPath, followLinks: false) !=
            FileSystemEntityType.notFound) {
          result.add(meta);
          continue;
        }
      }
      // メタデータが存在しない旧形式の退避フォルダも安全に一覧へ含めます。
      final children = bucket
          .listSync(followLinks: false)
          .where((e) => e is File || e is Directory)
          .toList();
      if (children.isEmpty) continue;
      final first = children.first;
      final stat = first.statSync();
      result.add(
        TrashItem(
          id: id,
          name: p.basename(first.path),
          originalSegments: const [],
          isDirectory: first is Directory,
          isProject: false,
          deletedAt: stat.modified,
        ),
      );
    }

    result.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return result;
  }

  /// ごみ箱の項目を元の場所へ安全に復元します。同名項目がある場合は上書きせず拒否します。
  void restoreTrashItem(TrashItem item) {
    if (!item.canRestore) {
      throw const LibraryException('元の場所が記録されていないため復元できません。');
    }
    final bucket = _resolveTrashBucket(item.id);
    _validateName(item.name);
    final storedPath = p.join(bucket.path, item.name);
    final expectedKind = item.isDirectory
        ? FileSystemEntityType.directory
        : FileSystemEntityType.file;
    if (FileSystemEntity.typeSync(storedPath, followLinks: false) !=
        expectedKind) {
      throw const LibraryException('ごみ箱内の項目が見つかりませんでした。');
    }

    // 復元先パスの各セグメントを検証し、パス逸脱やシンボリックリンク経由の復元を防ぎます。
    for (final segment in item.originalSegments) {
      _validateName(segment);
    }
    _projects.createSync(recursive: true);
    var parentPath = p.normalize(_projects.absolute.path);
    final createdDirs = <Directory>[];
    try {
      for (var i = 0; i < item.originalSegments.length - 1; i++) {
        final segment = item.originalSegments[i];
        parentPath = p.join(parentPath, segment);
        final kind = FileSystemEntity.typeSync(parentPath, followLinks: false);
        if (kind == FileSystemEntityType.notFound) {
          // 作品内項目の復元時に親プロジェクト自体が存在しない場合は、孤立プロジェクトを作らず拒否します。
          if (!item.isProject && i == 0) {
            throw const LibraryException('元のプロジェクトが見つからないため復元できません。');
          }
          final created = Directory(parentPath)..createSync();
          createdDirs.add(created);
        } else if (kind != FileSystemEntityType.directory) {
          throw const LibraryException('復元先のフォルダを作成できませんでした。');
        }
      }

      final destinationParent = Directory(parentPath);
      final destinationPath = _available(
        destinationParent,
        item.originalSegments.last,
      );
      final FileSystemEntity stored = item.isDirectory
          ? Directory(storedPath)
          : File(storedPath);
      stored.renameSync(destinationPath);
    } catch (_) {
      for (final dir in createdDirs.reversed) {
        try {
          if (dir.existsSync() && dir.listSync(followLinks: false).isEmpty) {
            dir.deleteSync();
          }
        } on FileSystemException {
          // 復元失敗時の後片付け失敗では元の例外を優先します。
        }
      }
      rethrow;
    }
    _removeTrashMetadata(item.id);
    _deleteIfExists(bucket);
  }

  /// ごみ箱の指定項目を完全に削除します。
  void deleteTrashItem(TrashItem item) {
    final bucket = _resolveTrashBucket(item.id);
    bucket.deleteSync(recursive: true);
    _removeTrashMetadata(item.id);
  }

  /// ごみ箱内の項目をすべて完全に削除します。
  void emptyTrash() {
    if (_trash.existsSync()) {
      for (final entity in _trash.listSync(followLinks: false)) {
        if (entity is Directory) {
          entity.deleteSync(recursive: true);
        } else if (entity is File) {
          entity.deleteSync();
        }
      }
    }
    _writeTrashMetadata(const []);
  }

  /// 異常終了などでプロジェクト内に残留した原子的保存用の一時ディレクトリを掃除します。
  void cleanupStaleStaging(Directory directory) {
    _check(directory, FileSystemEntityType.directory);
    for (final entity in directory.listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is Directory && name.startsWith(_stagingPrefix)) {
        _deleteIfExists(entity);
      }
    }
  }

  /// 入力された名前がファイル／フォルダ／プロジェクト名として安全かを検証します。
  String? validateEntryName(String name, {bool requireDraftExtension = false}) {
    try {
      _validateName(name);
      if (requireDraftExtension && !_isDraft(name)) {
        return '拡張子は .txt、.md、.markdown のいずれかを指定してください。';
      }
      return null;
    } on LibraryException catch (error) {
      return error.message;
    }
  }

  void _moveToTrash(
    FileSystemEntity entry, {
    required List<String> originalSegments,
    required bool isProject,
  }) {
    _trash.createSync(recursive: true);
    final bucket = _trash.createTempSync('item-');
    final name = p.basename(entry.path);
    final targetPath = p.join(bucket.path, name);
    try {
      entry.renameSync(targetPath);
    } catch (_) {
      _deleteIfExists(bucket);
      rethrow;
    }
    final item = TrashItem(
      id: p.basename(bucket.path),
      name: name,
      originalSegments: originalSegments,
      isDirectory: entry is Directory,
      isProject: isProject,
      deletedAt: DateTime.now(),
    );
    try {
      final existing = _readTrashMetadata();
      _writeTrashMetadata([...existing, item]);
    } catch (_) {
      // メタデータの保存に失敗した場合は退避した項目を元の場所へ戻します。
      var rolledBack = false;
      try {
        final moved = entry is Directory
            ? Directory(targetPath)
            : File(targetPath);
        moved.renameSync(entry.path);
        rolledBack = true;
      } on FileSystemException {
        // 元の場所へ戻せない場合は唯一のコピーを守るため退避先を残します。
      }
      if (rolledBack) {
        _deleteIfExists(bucket);
        rethrow;
      }
      throw const LibraryException(
        'ごみ箱情報の記録に失敗したため削除を完了できませんでした。データ保護のため項目はごみ箱内に残されています。',
      );
    }
  }

  Directory _resolveTrashBucket(String id) {
    _validateName(id);
    final trashBase = p.normalize(_trash.absolute.path);
    final bucketPath = p.normalize(p.join(trashBase, id));
    if (!p.isWithin(trashBase, bucketPath) ||
        FileSystemEntity.typeSync(bucketPath, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw const LibraryException('ごみ箱内の項目が見つかりませんでした。');
    }
    return Directory(bucketPath);
  }

  List<TrashItem> _readTrashMetadata() {
    try {
      if (!_trashMetadata.existsSync()) return const [];
      final decoded = jsonDecode(_trashMetadata.readAsStringSync());
      if (decoded is! List) return const [];
      return decoded.map(TrashItem.fromJson).whereType<TrashItem>().toList();
    } on FormatException {
      return const [];
    } on FileSystemException {
      return const [];
    }
  }

  void _writeTrashMetadata(List<TrashItem> items) {
    root.createSync(recursive: true);
    final payload = items.map((item) => item.toJson()).toList();
    _atomicWrite(_trashMetadata, utf8.encode(jsonEncode(payload)));
  }

  void _removeTrashMetadata(String id) {
    final remaining = _readTrashMetadata()
        .where((item) => item.id != id)
        .toList();
    _writeTrashMetadata(remaining);
  }

  void _checkProject(Directory project) {
    _check(project, FileSystemEntityType.directory);
    final base = p.normalize(_projects.absolute.path);
    final parentPath = p.normalize(project.absolute.parent.path);
    if (!p.equals(parentPath, base)) {
      throw const LibraryException('プロジェクトを指定してください。');
    }
  }

  void _checkEntry(FileSystemEntity entry) {
    _check(
      entry,
      entry is Directory
          ? FileSystemEntityType.directory
          : FileSystemEntityType.file,
    );
    final base = p.normalize(_projects.absolute.path);
    final parentPath = p.normalize(entry.absolute.parent.path);
    if (p.equals(parentPath, base)) {
      throw const LibraryException('プロジェクト自体は操作できません。');
    }
  }

  /// 対象がプロジェクト保存領域の配下にあり、途中にシンボリックリンクを含まないことを検証します。
  void _check(FileSystemEntity entity, FileSystemEntityType kind) {
    final base = p.normalize(_projects.absolute.path);
    final rawAbsolute = entity.absolute.path;
    final path = p.normalize(rawAbsolute);
    if (rawAbsolute != path ||
        !p.isWithin(base, path) ||
        FileSystemEntity.typeSync(base, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw const LibraryException('プロジェクト内の場所を指定してください。');
    }
    var current = base;
    for (final segment in p.split(p.relative(path, from: base))) {
      _validateName(segment);
      current = p.join(current, segment);
      final expected = current == path ? kind : FileSystemEntityType.directory;
      if (FileSystemEntity.typeSync(current, followLinks: false) != expected) {
        throw const LibraryException('項目を開けませんでした。');
      }
    }
  }

  String _available(Directory parent, String name) {
    _validateName(name);
    final path = p.join(parent.path, name);
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const LibraryException('同じ名前の項目がすでにあります。');
    }
    return path;
  }

  void _validateName(String name) {
    if (name.isEmpty ||
        name != name.trim() ||
        name.startsWith('.') ||
        name.endsWith('.') ||
        _invalidNameChars.hasMatch(name) ||
        _windowsReservedName.hasMatch(name)) {
      throw const LibraryException('使用できない名前です。');
    }
    if (utf8.encode(name).length > 255) {
      throw const LibraryException('名前が長すぎます。');
    }
  }

  bool _isDraft(String name) => const {
    '.txt',
    '.md',
    '.markdown',
  }.contains(p.extension(name).toLowerCase());

  /// 同一ディレクトリ内の一時領域へ書き出して flush した後に置換し、途中破損を防ぎます。
  void _atomicWrite(File target, List<int> bytes) {
    final staging = target.parent.createTempSync(_stagingPrefix);
    try {
      final temporary = File(p.join(staging.path, 'draft'));
      temporary.writeAsBytesSync(bytes, flush: true);
      temporary.renameSync(target.path);
    } finally {
      _deleteIfExists(staging);
    }
  }

  void _deleteIfExists(Directory directory) {
    try {
      if (directory.existsSync()) {
        directory.deleteSync(recursive: true);
      }
    } on FileSystemException {
      // 保存・復元自体は完了しているため、後片付けの失敗では処理を失敗扱いにしません。
    }
  }
}
