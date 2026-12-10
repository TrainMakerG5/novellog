import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/project/project_config.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory project;
  late File configFile;
  final configError = throwsA(isA<ProjectConfigException>());

  setUp(() {
    temp = Directory.systemTemp.createTempSync('novellog-config-test-');
    project = Directory(p.join(temp.path, '星読みの庭'))..createSync();
    configFile = File(p.join(project.path, ProjectConfig.fileName));
  });

  tearDown(() => temp.deleteSync(recursive: true));

  void writeConfig(Map<String, Object?> data) =>
      configFile.writeAsStringSync(jsonEncode(data));

  Directory folder(String relativePath) =>
      Directory(p.joinAll([project.path, ...relativePath.split('/')]))
        ..createSync(recursive: true);

  test('設定ファイルがなければ既定値を返す', () {
    final config = ProjectConfig.load(project);
    expect(config.schemaVersion, 1);
    expect(config.title, isNull);
    expect(config.directories, isEmpty);
    expect(config.sync.commitFormat, isNull);
    expect(configFile.existsSync(), isFalse);
  });

  test('保存と再読込で既知の設定と各階層の未知の項目を保持する', () {
    const initial = ProjectConfig(
      title: '星読みの庭',
      directories: {DirectoryRole.manuscripts: '執筆/第1部'},
      sync: SyncConfig(commitFormat: '{title} {date}'),
    );
    initial.save(project);

    final saved =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    saved['appearance'] = {
      'palette': ['月白', null],
    };
    saved['directories']['maps'] = '地図';
    saved['sync']['futureOption'] = true;
    writeConfig(saved);

    final loaded = ProjectConfig.load(project);
    expect(loaded.schemaVersion, initial.schemaVersion);
    expect(loaded.title, initial.title);
    expect(loaded.directories, initial.directories);
    expect(loaded.sync.commitFormat, initial.sync.commitFormat);
    loaded
        .copyWith(
          clearTitle: true,
          directories: {...loaded.directories, DirectoryRole.notes: '追記'},
          sync: const SyncConfig(),
        )
        .save(project);

    saved.remove('title');
    saved['directories']['notes'] = '追記';
    saved['sync'].remove('commitFormat');
    expect(jsonDecode(configFile.readAsStringSync()), saved);
    expect(ProjectConfig.load(project).directories[DirectoryRole.notes], '追記');
    expect(project.listSync().map((entry) => p.basename(entry.path)), [
      ProjectConfig.fileName,
    ]);
  });

  test('不正な相対パスを拒否し、既存の設定を上書きしない', () {
    writeConfig({'schemaVersion': 1, 'title': '元の設定'});
    final original = configFile.readAsBytesSync();
    final invalidPaths = [
      '',
      ' ',
      ' 章',
      '章 ',
      'a/ b',
      'a /b',
      '.',
      '..',
      '../secret',
      'a/../b',
      'a/./b',
      '/abs',
      'a//b',
      'a/',
      r'C:\abs',
      'C:/abs',
      'C:abs',
      r'\\server\share',
      r'a\b',
      '.git',
      '.hidden',
      'a/.hidden',
      'a/trailing.',
      'CON',
      'prn.txt',
      'AuX',
      'NuL .txt',
      'COM1',
      'lPt9.txt',
      'a/<bad>',
      'a/"bad"',
      'a/bad|name',
      'a/bad?name',
      'a/bad*name',
      'a/control\u0000char',
      'a/control\u007fchar',
      '章' * 86,
    ];
    for (final path in invalidPaths) {
      expect(
        ProjectConfig.validateRelativePath(path),
        isNotEmpty,
        reason: path,
      );
      expect(ProjectConfig.normalizeRelativePath(path), isNull, reason: path);
      expect(
        () => ProjectConfig(
          directories: {DirectoryRole.notes: path},
        ).save(project),
        configError,
        reason: path,
      );
      expect(configFile.readAsBytesSync(), original);
      writeConfig({
        'schemaVersion': 1,
        'directories': {'manuscripts': '原稿/第一章', 'notes': path},
      });
      expect(ProjectConfig.load(project).directories, {
        DirectoryRole.manuscripts: '原稿/第一章',
      }, reason: path);
      configFile.writeAsBytesSync(original);
    }
    for (final path in ['原稿/第一章', '第 1 部/設定.v2', '章' * 85, 'COM10']) {
      expect(ProjectConfig.validateRelativePath(path), isNull, reason: path);
      expect(ProjectConfig.normalizeRelativePath(path), path);
    }
  });

  test('既知の項目の値が不正でも有効な設定を読み込む', () {
    writeConfig({
      'title': 42,
      'directories': {'notes': false, 'manuscripts': '原稿'},
      'sync': {
        'commitFormat': ['unexpected'],
      },
    });
    final config = ProjectConfig.load(project);
    expect(config.schemaVersion, 1);
    expect(config.title, isNull);
    expect(config.directories, {DirectoryRole.manuscripts: '原稿'});
    expect(config.sync.commitFormat, isNull);
  });

  test('不正な JSON、非オブジェクト、非対応バージョンを検出する', () {
    for (final input in [
      '{',
      '[]',
      'null',
      '{"schemaVersion": 2}',
      '{"schemaVersion": 1.0}',
      '{"schemaVersion": "1"}',
      '{"schemaVersion": null}',
    ]) {
      configFile.writeAsStringSync(input);
      expect(() => ProjectConfig.load(project), configError, reason: input);
      final safe = ProjectConfig.loadSafe(project);
      expect(safe.schemaVersion, 1);
      expect(safe.directories, isEmpty);
    }
    configFile.writeAsBytesSync([0xff]);
    expect(() => ProjectConfig.load(project), configError);
    expect(ProjectConfig.loadSafe(project).title, isNull);
  });

  test('設定ファイルの位置にあるフォルダを読み書きしない', () {
    final directory = Directory(configFile.path)..createSync();
    expect(() => ProjectConfig.load(project), configError);
    expect(ProjectConfig.loadSafe(project).title, isNull);
    expect(() => const ProjectConfig().save(project), configError);
    expect(directory.listSync(), isEmpty);
  });

  test('シンボリックリンクの設定ファイルを読み書きしない', () {
    final outside = File(p.join(temp.path, '外部.json'))
      ..writeAsStringSync('{"schemaVersion":1,"title":"外部"}');
    final link = Link(configFile.path);
    if (!_createLink(link, outside.path)) return;

    expect(() => ProjectConfig.load(project), configError);
    expect(ProjectConfig.loadSafe(project).title, isNull);
    expect(() => const ProjectConfig(title: '変更').save(project), configError);
    expect(outside.readAsStringSync(), '{"schemaVersion":1,"title":"外部"}');
    outside.deleteSync();
    expect(() => ProjectConfig.load(project), configError);
  });

  test('実在しないプロジェクトやファイルを保存先に使用しない', () {
    final missing = Directory(p.join(temp.path, '存在しない作品'));
    final notDirectory = File(p.join(temp.path, '作品.txt'))..createSync();
    expect(() => const ProjectConfig().save(missing), configError);
    expect(missing.existsSync(), isFalse);
    expect(
      () => const ProjectConfig().save(Directory(notDirectory.path)),
      configError,
    );
    final alias = Link(p.join(temp.path, '作品リンク'));
    if (!_createLink(alias, project.path)) return;
    expect(
      () => const ProjectConfig().save(Directory(alias.path)),
      configError,
    );
    expect(configFile.existsSync(), isFalse);
  });

  test('6 種類の役割を日本語と英語のフォルダ名から推定する', () {
    const names = {
      DirectoryRole.manuscripts: ('本文', 'DrAfTs'),
      DirectoryRole.characters: ('登場人物', 'ChArAcTeRs'),
      DirectoryRole.plots: ('プロット', 'OuTlInEs'),
      DirectoryRole.references: ('設定資料', 'ReFeReNcEs'),
      DirectoryRole.ideas: ('エピソード案', 'Episode_Ideas'),
      DirectoryRole.notes: ('メモ', 'NoTeS'),
    };
    for (final entry in names.entries) {
      final (label, english) = entry.value;
      expect(entry.key.label, label);
      expect(entry.key.key, entry.key.name);
      expect(entry.key.isReference, entry.key != DirectoryRole.manuscripts);
      expect(DirectoryRole.fromKey(entry.key.key), entry.key);
      expect(ProjectConfig.detectRoleByName(label), entry.key);
      expect(ProjectConfig.detectRoleByName(english), entry.key);
      folder(english);
    }
    expect(DirectoryRole.fromKey('future'), isNull);
    expect(ProjectConfig.detectRoleByName('写真'), isNull);
    expect(const ProjectConfig().resolveRootFolderRoles(project), {
      for (final entry in names.entries) entry.value.$2: entry.key,
    });
  });

  test('明示設定の役割とパスを自動判定より優先し、未存在の指定を省く', () {
    folder('manuscripts');
    final plots = folder('Plots');
    folder('メモ');
    final references = folder('参考資料');
    const config = ProjectConfig(
      directories: {
        DirectoryRole.manuscripts: 'Plots',
        DirectoryRole.notes: '未作成/メモ',
      },
    );

    expect(
      config
          .resolveDirectories(project)
          .map((role, dir) => MapEntry(role, dir.path)),
      {
        DirectoryRole.manuscripts: plots.path,
        DirectoryRole.references: references.path,
      },
    );
    expect(config.resolveRootFolderRoles(project), {
      'Plots': DirectoryRole.manuscripts,
      '参考資料': DirectoryRole.references,
    });
  });

  test('ファイルとフォルダの役割は最も深い指定に従う', () {
    final manuscripts = folder('本文');
    final notes = folder('本文/備考');
    final main = File(p.join(manuscripts.path, '星の序章.md'))..createSync();
    final memo = File(p.join(notes.path, '庭の謎.md'))..createSync();
    final outside = File(p.join(temp.path, '外部.txt'))..createSync();
    const config = ProjectConfig(directories: {DirectoryRole.notes: '本文/備考'});

    expect(config.resolveRootFolderRoles(project), {
      '本文': DirectoryRole.manuscripts,
    });
    expect(
      config.roleForEntity(project, manuscripts),
      DirectoryRole.manuscripts,
    );
    expect(config.roleForEntity(project, main), DirectoryRole.manuscripts);
    expect(config.roleForEntity(project, notes), DirectoryRole.notes);
    expect(config.roleForEntity(project, memo), DirectoryRole.notes);
    expect(config.roleForEntity(project, outside), isNull);
  });

  test('役割の解決は途中または末尾のシンボリックリンクを経由しない', () {
    final outside = Directory(p.join(temp.path, 'outside'))..createSync();
    final outsideNotes = Directory(p.join(outside.path, 'ノート'))..createSync();
    final outsideFile = File(p.join(outsideNotes.path, '外部.txt'))..createSync();
    final manuscripts = folder('本文');
    final link = Link(p.join(manuscripts.path, '抜け道'));
    if (!_createLink(link, outside.path)) return;
    final references = Link(p.join(project.path, '資料'));
    if (!_createLink(references, outsideNotes.path)) return;

    const config = ProjectConfig(
      directories: {DirectoryRole.notes: '本文/抜け道/ノート'},
    );
    expect(config.resolveDirectories(project).keys, [
      DirectoryRole.manuscripts,
    ]);
    expect(config.roleForEntity(project, references), isNull);
    expect(
      config.roleForEntity(
        project,
        File(p.join(link.path, 'ノート', p.basename(outsideFile.path))),
      ),
      isNull,
    );
  });

  test('コミットメッセージに日時、作品名、変更情報を展開する', () {
    final now = DateTime(2026, 2, 3, 4, 5, 6);
    const config = ProjectConfig(
      title: '星読みの庭',
      sync: SyncConfig(
        commitFormat:
            '{datetime} / {date} / {time} / {title} / {project} / '
            '{count} / {files} / {future}',
      ),
    );
    expect(
      config.formatCommitMessage(
        now: now,
        projectFolderName: '星読み',
        changedFileCount: 3,
        changedFiles: ['章.md', '地図.txt'],
      ),
      '2026-02-03 04:05:06 / 2026-02-03 / 04:05:06 / 星読みの庭 / 星読み / '
      '3 / 章.md, 地図.txt / {future}',
    );
    for (final format in [null, '', '  ']) {
      expect(
        ProjectConfig(
          sync: SyncConfig(commitFormat: format),
        ).formatCommitMessage(now: now),
        '2026-02-03 04:05:06',
      );
    }
    const noTitle = ProjectConfig(
      sync: SyncConfig(commitFormat: '{title}/{count}/{files}'),
    );
    expect(
      noTitle.formatCommitMessage(
        projectFolderName: '星読み',
        changedFiles: ['章.md'],
      ),
      '星読み/1/章.md',
    );
    expect(noTitle.formatCommitMessage(), '/0/');
  });

  test('フォルダ改名・移動時に .novellog.json の明示役割パスが追従し、破損設定は変更しない', () {
    const ProjectConfig(
      title: '星読みの庭',
      directories: {
        DirectoryRole.characters: '資料/人物',
        DirectoryRole.references: '資料/世界観/地理',
        DirectoryRole.manuscripts: '本文',
      },
    ).save(project);

    expect(
      ProjectConfig.updateDirectoriesOnMove(project, '資料', '設定資料'),
      isTrue,
    );
    final updated = ProjectConfig.load(project);
    expect(updated.directories[DirectoryRole.characters], '設定資料/人物');
    expect(updated.directories[DirectoryRole.references], '設定資料/世界観/地理');
    expect(updated.directories[DirectoryRole.manuscripts], '本文');

    // 破損した .novellog.json は上書きせず false を返します。
    final broken = File(p.join(project.path, ProjectConfig.fileName))
      ..writeAsStringSync('{invalid-json');
    expect(ProjectConfig.updateDirectoriesOnMove(project, '本文', '原稿'), isFalse);
    expect(broken.readAsStringSync(), '{invalid-json');
  });
}

bool _createLink(Link link, String target) {
  try {
    link.createSync(target);
    return true;
  } on FileSystemException {
    if (!Platform.isWindows) rethrow;
    markTestSkipped('この環境ではシンボリックリンクを作成できません。');
    return false;
  }
}
