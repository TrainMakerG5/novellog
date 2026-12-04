import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

class LibraryException implements Exception {
  const LibraryException(this.message);

  final String message;
}

class Draft {
  const Draft(this.text, this.lineEnding, this.hasBom);

  final String text;
  final String lineEnding;
  final bool hasBom;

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
      text.replaceAll(RegExp(r'\r\n|\r'), '\n'),
      endings.firstOrNull ?? '\n',
      hasBom,
    );
  }

  List<int> encode(String text) => [
    if (hasBom) ...[239, 187, 191],
    ...utf8.encode(text.replaceAll('\n', lineEnding)),
  ];
}

class LocalLibrary {
  LocalLibrary(this.root);

  final Directory root;

  Directory get _projects => Directory(p.join(root.path, 'projects'));

  File get _preferences => File(p.join(root.path, 'preferences.json'));

  Map<String, dynamic> _readPreferences() {
    if (!_preferences.existsSync()) return {};
    try {
      final data = jsonDecode(_preferences.readAsStringSync());
      return data is Map<String, dynamic> ? data : {};
    } on FormatException {
      return {};
    }
  }

  String? get theme {
    final value = _readPreferences()['theme'];
    return value is String ? value : null;
  }

  void setTheme(String name) {
    _writePreferences({..._readPreferences(), 'theme': name});
  }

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

  void markOpened(Directory project) {
    _check(project, FileSystemEntityType.directory);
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

  Directory createProject(String name) {
    _projects.createSync(recursive: true);
    return Directory(_available(_projects, name))..createSync();
  }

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

  Directory createFolder(Directory parent, String name) {
    _check(parent, FileSystemEntityType.directory);
    return Directory(_available(parent, name))..createSync();
  }

  File createDraft(Directory parent, String name) {
    _check(parent, FileSystemEntityType.directory);
    if (!_isDraft(name)) {
      throw const LibraryException('拡張子は .txt または .md を指定してください。');
    }
    return File(_available(parent, name))..createSync(exclusive: true);
  }

  Draft read(File file) {
    _check(file, FileSystemEntityType.file);
    return Draft.decode(file.readAsBytesSync());
  }

  void save(File file, Draft format, String text) {
    _check(file, FileSystemEntityType.file);
    _atomicWrite(file, format.encode(text));
  }

  void rename(FileSystemEntity entry, String name) {
    _checkEntry(entry);
    if (p.basename(entry.path) == name) return;
    if (entry is File && !_isDraft(name)) {
      throw const LibraryException('拡張子は .txt または .md を指定してください。');
    }
    entry.renameSync(_available(entry.parent, name));
  }

  void move(FileSystemEntity entry, Directory destination) {
    _checkEntry(entry);
    _check(destination, FileSystemEntityType.directory);
    final source = p.normalize(entry.path);
    final target = p.normalize(destination.path);
    if (p.relative(source, from: _projects.path).split(p.separator).first !=
        p.relative(target, from: _projects.path).split(p.separator).first) {
      throw const LibraryException('同じプロジェクト内を指定してください。');
    }
    if (source == target || p.isWithin(source, target)) {
      throw const LibraryException('自身のフォルダ内には移動できません。');
    }
    if (p.dirname(source) == target) return;
    entry.renameSync(_available(destination, p.basename(source)));
  }

  void trash(File file) {
    _checkEntry(file);
    final trash = Directory(p.join(root.path, 'trash'))
      ..createSync(recursive: true);
    final folder = trash.createTempSync('draft-');
    file.renameSync(p.join(folder.path, p.basename(file.path)));
  }

  void _checkEntry(FileSystemEntity entry) {
    _check(
      entry,
      entry is Directory
          ? FileSystemEntityType.directory
          : FileSystemEntityType.file,
    );
    if (p.equals(entry.parent.path, _projects.path)) {
      throw const LibraryException('プロジェクト直下の項目を指定してください。');
    }
  }

  void _check(FileSystemEntity entity, FileSystemEntityType kind) {
    final base = p.normalize(_projects.absolute.path);
    final path = p.normalize(entity.absolute.path);
    if (entity.absolute.path != path ||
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
        name.contains(RegExp(r'[<>:"/\\|?*\x00-\x1f]'))) {
      throw const LibraryException('使用できない名前です。');
    }
  }

  bool _isDraft(String name) => const {
    '.txt',
    '.md',
    '.markdown',
  }.contains(p.extension(name).toLowerCase());

  void _atomicWrite(File target, List<int> bytes) {
    final staging = target.parent.createTempSync('.novellog-save-');
    try {
      final temporary = File(p.join(staging.path, 'draft'));
      temporary.writeAsBytesSync(bytes, flush: true);
      temporary.renameSync(target.path);
    } finally {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
    }
  }
}
