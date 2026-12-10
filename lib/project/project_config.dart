import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// プロジェクト内のフォルダの役割を表します。
enum DirectoryRole {
  manuscripts('本文'),
  characters('登場人物'),
  plots('プロット'),
  references('設定資料'),
  ideas('エピソード案'),
  notes('メモ');

  const DirectoryRole(this.label);

  final String label;

  String get key => name;
  bool get isReference => this != manuscripts;

  static DirectoryRole? fromKey(String key) {
    for (final role in values) {
      if (role.key == key) return role;
    }
    return null;
  }
}

/// プロジェクト設定の読み込み・検証・保存で発生する例外を表します。
class ProjectConfigException implements Exception {
  const ProjectConfigException(this.message);

  final String message;

  @override
  String toString() => 'ProjectConfigException: $message';
}

/// 同期およびコミットに関するプロジェクト設定を保持します。
class SyncConfig {
  const SyncConfig({this.commitFormat});

  final String? commitFormat;
}

/// プロジェクト直下の設定と、フォルダの役割を管理します。
class ProjectConfig {
  const ProjectConfig({
    this.schemaVersion = currentSchemaVersion,
    this.title,
    this.directories = const {},
    this.sync = const SyncConfig(),
  }) : _extra = const {},
       _extraDirectories = const {},
       _extraSync = const {};

  ProjectConfig._withExtras({
    this.schemaVersion = currentSchemaVersion,
    required this.title,
    required this.directories,
    required this.sync,
    required Map<String, dynamic> extra,
    required Map<String, dynamic> extraDirectories,
    required Map<String, dynamic> extraSync,
  }) : _extra = extra,
       _extraDirectories = extraDirectories,
       _extraSync = extraSync;

  static const int currentSchemaVersion = 1;
  static const String fileName = '.novellog.json';
  static const String defaultCommitFormat = '{datetime}';

  final int schemaVersion;
  final String? title;
  final Map<DirectoryRole, String> directories;
  final SyncConfig sync;

  final Map<String, dynamic> _extra;
  final Map<String, dynamic> _extraDirectories;
  final Map<String, dynamic> _extraSync;

  /// 読み込んだ未知の項目を保持しながら、既知の設定を更新します。
  ProjectConfig copyWith({
    String? title,
    bool clearTitle = false,
    Map<DirectoryRole, String>? directories,
    SyncConfig? sync,
  }) => ProjectConfig._withExtras(
    schemaVersion: schemaVersion,
    title: clearTitle ? null : title ?? this.title,
    directories: directories ?? this.directories,
    sync: sync ?? this.sync,
    extra: _extra,
    extraDirectories: _extraDirectories,
    extraSync: _extraSync,
  );

  static final _invalidNameChars = RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f-\x9f]');
  static final _windowsReservedName = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?: *\.|$)',
    caseSensitive: false,
  );
  static final _roleNameSeparators = RegExp(r'[\s_-]+');
  static final _commitPlaceholder = RegExp(
    r'\{(datetime|date|time|title|project|count|files)\}',
  );
  static const _roleNames = {
    DirectoryRole.manuscripts: {
      '本文',
      '原稿',
      '小説',
      '章',
      '本編',
      '下書き',
      'manuscript',
      'manuscripts',
      'draft',
      'drafts',
      'text',
      'texts',
      'chapter',
      'chapters',
      'story',
      'stories',
      'novel',
      'novels',
      'main',
    },
    DirectoryRole.characters: {
      '登場人物',
      '人物',
      '人物設定',
      '登場人物設定',
      'キャラ',
      'キャラクター',
      'キャラ設定',
      'character',
      'characters',
      'char',
      'chars',
      'cast',
      'characterprofiles',
    },
    DirectoryRole.plots: {
      'プロット',
      'あらすじ',
      '構成',
      '筋書き',
      'アウトライン',
      'plot',
      'plots',
      'outline',
      'outlines',
      'synopsis',
      'structure',
    },
    DirectoryRole.references: {
      '設定資料',
      '設定',
      '資料',
      '参考資料',
      '世界観',
      '世界設定',
      '参考文献',
      'reference',
      'references',
      'research',
      'material',
      'materials',
      'setting',
      'settings',
      'worldbuilding',
      'lore',
    },
    DirectoryRole.ideas: {
      'エピソード案',
      'エピソード',
      '話案',
      'アイデア',
      'ネタ',
      'ネタ帳',
      '案',
      'idea',
      'ideas',
      'episode',
      'episodes',
      'episodeidea',
      'episodeideas',
      'brainstorm',
      'brainstorming',
      'prompt',
      'prompts',
    },
    DirectoryRole.notes: {
      'メモ',
      'ノート',
      '覚書',
      '備忘録',
      '作業メモ',
      'note',
      'notes',
      'memo',
      'memos',
      'notebook',
      'notebooks',
    },
  };

  /// スラッシュ区切りの相対パスを検証し、問題があればその理由を返します。
  static String? validateRelativePath(String raw) {
    if (raw.isEmpty || raw != raw.trim() || raw.startsWith('/')) {
      return 'プロジェクト内の相対パスを指定してください。';
    }
    for (final segment in raw.split('/')) {
      if (segment.isEmpty ||
          segment != segment.trim() ||
          segment.startsWith('.') ||
          segment.endsWith('.') ||
          _invalidNameChars.hasMatch(segment) ||
          _windowsReservedName.hasMatch(segment)) {
        return 'パスに使用できないフォルダ名が含まれています。';
      }
      if (utf8.encode(segment).length > 255) {
        return 'パスに長すぎるフォルダ名が含まれています。';
      }
    }
    return null;
  }

  /// 有効なパスをスラッシュ区切りのまま返し、不正なパスは拒否します。
  static String? normalizeRelativePath(String raw) =>
      validateRelativePath(raw) == null ? raw : null;

  /// 設定を読み込み、設定ファイルがない場合は既定値を返します。
  static ProjectConfig load(Directory project) {
    final root = Directory(p.normalize(project.absolute.path));
    _checkProjectDirectory(root);
    final file = File(p.join(root.path, fileName));
    if (_configFileType(file) == FileSystemEntityType.notFound) {
      return const ProjectConfig();
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(file.readAsBytesSync()));
    } on FormatException {
      throw const ProjectConfigException('プロジェクト設定の JSON を読み込めませんでした。');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ProjectConfigException('プロジェクト設定は JSON オブジェクトで指定してください。');
    }
    _checkSchemaVersion(
      decoded.containsKey('schemaVersion')
          ? decoded['schemaVersion']
          : currentSchemaVersion,
    );

    final directories = <DirectoryRole, String>{};
    final extraDirectories = <String, dynamic>{};
    final rawDirectories = decoded['directories'];
    if (rawDirectories is Map<String, dynamic>) {
      for (final entry in rawDirectories.entries) {
        final role = DirectoryRole.fromKey(entry.key);
        final value = entry.value;
        if (role == null) {
          extraDirectories[entry.key] = value;
        } else if (value is String && validateRelativePath(value) == null) {
          directories[role] = value;
        }
      }
    }
    final rawSync = decoded['sync'];
    final sync = rawSync is Map<String, dynamic>
        ? rawSync
        : <String, dynamic>{};
    final commitFormat = sync['commitFormat'];
    final title = decoded['title'];
    return ProjectConfig._withExtras(
      title: title is String ? title : null,
      directories: directories,
      sync: SyncConfig(
        commitFormat: commitFormat is String ? commitFormat : null,
      ),
      extra: {...decoded}
        ..remove('schemaVersion')
        ..remove('title')
        ..remove('directories')
        ..remove('sync'),
      extraDirectories: extraDirectories,
      extraSync: {...sync}..remove('commitFormat'),
    );
  }

  /// 設定の破損やアクセス失敗があれば、一覧表示用に既定値を返します。
  static ProjectConfig loadSafe(Directory project) {
    try {
      return load(project);
    } on ProjectConfigException {
      return const ProjectConfig();
    } on FileSystemException {
      return const ProjectConfig();
    }
  }

  /// フォルダの改名・移動に追従して `.novellog.json` の明示的な役割パスを更新します。
  ///
  /// 設定ファイルが存在しない場合や破損して読み込めない場合は既存ファイルを変更せず `false` を返します。
  static bool updateDirectoriesOnMove(
    Directory project,
    String oldRelativePath,
    String newRelativePath,
  ) {
    final normalizedOld = _normalizeSlashPath(oldRelativePath);
    final normalizedNew = _normalizeSlashPath(newRelativePath);
    if (normalizedOld.isEmpty ||
        normalizedNew.isEmpty ||
        normalizedOld == normalizedNew) {
      return false;
    }
    final root = Directory(p.normalize(project.absolute.path));
    final target = File(p.join(root.path, fileName));
    if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    final ProjectConfig current;
    try {
      current = load(root);
    } on ProjectConfigException {
      return false;
    } on FileSystemException {
      return false;
    }
    if (current.directories.isEmpty) return false;

    var changed = false;
    final updated = <DirectoryRole, String>{};
    for (final entry in current.directories.entries) {
      final value = _normalizeSlashPath(entry.value);
      if (value == normalizedOld) {
        updated[entry.key] = normalizedNew;
        changed = true;
      } else if (value.startsWith('$normalizedOld/')) {
        updated[entry.key] =
            '$normalizedNew${value.substring(normalizedOld.length)}';
        changed = true;
      } else {
        updated[entry.key] = entry.value;
      }
    }
    if (!changed) return false;

    current.copyWith(directories: updated).save(root);
    return true;
  }

  static String _normalizeSlashPath(String raw) =>
      raw.trim().replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');

  /// 未知の項目を保持し、同じファイルシステム内で設定を原子的に置換します。
  void save(Directory project) {
    _checkSchemaVersion(schemaVersion);
    for (final value in directories.values) {
      final error = validateRelativePath(value);
      if (error != null) throw ProjectConfigException(error);
    }

    final root = Directory(p.normalize(project.absolute.path));
    _checkProjectDirectory(root);
    final target = File(p.join(root.path, fileName));
    _configFileType(target);
    final json = const JsonEncoder.withIndent('  ').convert({
      ..._extra,
      'schemaVersion': schemaVersion,
      if (title != null) 'title': title,
      if (directories.isNotEmpty || _extraDirectories.isNotEmpty)
        'directories': {
          ..._extraDirectories,
          for (final entry in directories.entries) entry.key.key: entry.value,
        },
      if (sync.commitFormat != null || _extraSync.isNotEmpty)
        'sync': {
          ..._extraSync,
          if (sync.commitFormat != null) 'commitFormat': sync.commitFormat,
        },
    });

    final staging = root.createTempSync('.novellog-config-');
    final temporary = File(p.join(staging.path, 'config.json'));
    try {
      temporary.createSync(exclusive: true);
      temporary.writeAsStringSync('$json\n', flush: true);
      _checkProjectDirectory(root);
      _configFileType(target);
      try {
        temporary.renameSync(target.path);
      } on FileSystemException {
        throw const ProjectConfigException('プロジェクト設定ファイルを保存できませんでした。');
      }
    } finally {
      try {
        _checkProjectDirectory(root);
        if (FileSystemEntity.typeSync(staging.path, followLinks: false) ==
            FileSystemEntityType.directory) {
          if (FileSystemEntity.typeSync(temporary.path, followLinks: false) ==
              FileSystemEntityType.file) {
            temporary.deleteSync();
          }
          staging.deleteSync();
        }
      } on ProjectConfigException {
        // プロジェクトが移動した場合は、元の保存結果を優先します。
      } on FileSystemException {
        // 一時領域の後片付けに失敗しても、保存処理の結果を優先します。
      }
    }
  }

  static void _checkSchemaVersion(Object? version) {
    if (version is! int || version != currentSchemaVersion) {
      throw const ProjectConfigException('対応していないプロジェクト設定のバージョンです。');
    }
  }

  static void _checkProjectDirectory(Directory project) {
    if (FileSystemEntity.typeSync(project.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const ProjectConfigException('プロジェクトのフォルダを開けませんでした。');
    }
  }

  static FileSystemEntityType _configFileType(File file) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const ProjectConfigException('プロジェクト設定は通常のファイルで指定してください。');
    }
    return type;
  }

  /// 日本語または英語のフォルダ名から役割を推定します。
  static DirectoryRole? detectRoleByName(String folderName) {
    final name = folderName.toLowerCase().replaceAll(_roleNameSeparators, '');
    for (final entry in _roleNames.entries) {
      if (entry.value.contains(name)) return entry.key;
    }
    return null;
  }

  /// 明示設定を優先し、実在するフォルダを役割ごとに返します。
  Map<DirectoryRole, Directory> resolveDirectories(Directory project) {
    final root = Directory(p.normalize(project.absolute.path));
    final resolved = <DirectoryRole, Directory>{};
    try {
      _checkProjectDirectory(root);
    } on ProjectConfigException {
      return resolved;
    } on FileSystemException {
      return resolved;
    }

    for (final role in DirectoryRole.values) {
      final value = directories[role];
      if (value == null || validateRelativePath(value) != null) continue;
      final segments = value.split('/');
      if (_hasEntity(root.path, segments, FileSystemEntityType.directory)) {
        resolved[role] = Directory(p.joinAll([root.path, ...segments]));
      }
    }
    final explicitRoots = resolved.entries
        .where((entry) => p.equals(p.dirname(entry.value.path), root.path))
        .toList();
    final List<FileSystemEntity> entries;
    try {
      entries = root.listSync(followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      return resolved;
    }
    for (final entry in entries.whereType<Directory>()) {
      final name = p.basename(entry.path);
      if (validateRelativePath(name) != null ||
          !_hasEntity(root.path, [name], FileSystemEntityType.directory)) {
        continue;
      }
      final claims = explicitRoots.where(
        (claim) => _sameDirectory(claim.value, entry),
      );
      if (claims.isNotEmpty) {
        for (final claim in claims) {
          resolved[claim.key] = entry;
        }
        continue;
      }
      final role = detectRoleByName(name);
      if (role != null &&
          !directories.containsKey(role) &&
          !resolved.containsKey(role)) {
        resolved[role] = entry;
      }
    }
    return resolved;
  }

  static bool _sameDirectory(Directory first, Directory second) {
    if (p.equals(first.path, second.path)) return true;
    try {
      return FileSystemEntity.identicalSync(first.path, second.path);
    } on FileSystemException {
      return false;
    }
  }

  /// 役割が割り当てられたプロジェクト直下のフォルダを名前で参照できる形にします。
  Map<String, DirectoryRole> resolveRootFolderRoles(Directory project) {
    final root = p.normalize(project.absolute.path);
    final roles = resolveDirectories(project);
    final result = <String, DirectoryRole>{};
    for (final entry in roles.entries) {
      if (p.equals(p.dirname(entry.value.path), root)) {
        result.putIfAbsent(p.basename(entry.value.path), () => entry.key);
      }
    }
    return result;
  }

  /// 項目を含む役割フォルダのうち、最も深いものの役割を返します。
  DirectoryRole? roleForEntity(Directory project, FileSystemEntity entity) {
    final root = p.normalize(project.absolute.path);
    final rawPath = entity.absolute.path;
    final path = p.normalize(rawPath);
    if (p.split(rawPath).contains('..') || !p.isWithin(root, path)) return null;
    final segments = p.split(p.relative(path, from: root));
    final type = switch (entity) {
      File() => FileSystemEntityType.file,
      Directory() => FileSystemEntityType.directory,
      _ => null,
    };
    if (type == null ||
        segments.any((segment) => segment.startsWith('.')) ||
        !_hasEntity(root, segments, type)) {
      return null;
    }

    DirectoryRole? role;
    var depth = 0;
    for (final entry in resolveDirectories(project).entries) {
      final directory = entry.value.path;
      final directoryDepth = p.split(directory).length;
      if (directoryDepth > depth &&
          (p.equals(directory, path) || p.isWithin(directory, path))) {
        role = entry.key;
        depth = directoryDepth;
      }
    }
    return role;
  }

  /// 各階層を順に検証し、途中のシンボリックリンクを経由しないようにします。
  static bool _hasEntity(
    String root,
    List<String> segments,
    FileSystemEntityType finalType,
  ) {
    var path = root;
    try {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return false;
      }
      for (var i = 0; i < segments.length; i++) {
        path = p.join(path, segments[i]);
        final type = i == segments.length - 1
            ? finalType
            : FileSystemEntityType.directory;
        if (FileSystemEntity.typeSync(path, followLinks: false) != type) {
          return false;
        }
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// 日時や変更情報を設定のプレースホルダーへ展開します。
  String formatCommitMessage({
    DateTime? now,
    String? projectFolderName,
    int? changedFileCount,
    List<String>? changedFiles,
  }) {
    final timestamp = now ?? DateTime.now();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    final year = timestamp.year.toString().padLeft(4, '0');
    final date =
        '$year-${twoDigits(timestamp.month)}-${twoDigits(timestamp.day)}';
    final time =
        '${twoDigits(timestamp.hour)}:${twoDigits(timestamp.minute)}:'
        '${twoDigits(timestamp.second)}';
    final values = {
      'datetime': '$date $time',
      'date': date,
      'time': time,
      'title': title ?? projectFolderName ?? '',
      'project': projectFolderName ?? '',
      'count': (changedFileCount ?? changedFiles?.length ?? 0).toString(),
      'files': changedFiles?.join(', ') ?? '',
    };
    final format = sync.commitFormat;
    return (format == null || format.trim().isEmpty
            ? defaultCommitFormat
            : format)
        .replaceAllMapped(_commitPlaceholder, (match) => values[match[1]]!);
  }
}
