import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/local_library.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late LocalLibrary library;
  late Directory project;

  setUp(() {
    root = Directory.systemTemp.createTempSync('novellog-test-');
    library = LocalLibrary(root);
    project = library.createProject('夜明けの記録');
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('クローン完了時だけプロジェクトを登録し、Git 内部項目を一覧から除外する', () async {
    final imported = await library.importProject('霧の庭', (checkout) async {
      expect(library.projects().map((entry) => entry.path), [project.path]);
      Directory(p.join(checkout.path, '.git')).createSync(recursive: true);
      File(p.join(checkout.path, '序章.md')).writeAsStringSync('庭に霧が降りた。');
    });
    expect(library.projects(), hasLength(2));
    final entries = library.entries(imported);
    expect(entries, hasLength(1));
    expect(library.read(entries.single as File).text, '庭に霧が降りた。');
  });

  test('失敗したクローンを片付け、完了時に同名作品が現れても上書きしない', () async {
    late Directory checkoutPath;
    await expectLater(
      library.importProject('霧の庭', (checkout) async {
        checkoutPath = checkout;
        checkout.createSync();
        throw const LibraryException('通信が切断されました。');
      }),
      throwsA(isA<LibraryException>()),
    );
    expect(checkoutPath.parent.existsSync(), isFalse);
    expect(library.projects(), hasLength(1));

    await expectLater(
      library.importProject('霧の庭', (checkout) async {
        Directory(p.join(checkout.path, '.git')).createSync(recursive: true);
        final existing = library.createProject('霧の庭');
        library.createDraft(existing, '原稿.txt').writeAsStringSync('保存済み原稿');
      }),
      throwsA(isA<LibraryException>()),
    );
    final existing = library.projects().singleWhere(
      (item) => p.basename(item.path) == '霧の庭',
    );
    expect(
      library.read(library.entries(existing).single as File).text,
      '保存済み原稿',
    );
  });

  test('UTF-8 BOM と CRLF を保存時に維持する', () {
    final file = library.createDraft(project, '冒頭.md');
    file.writeAsBytesSync([239, 187, 191, ...utf8.encode('一行目\r\n二行目')]);
    final draft = library.read(file);
    expect(draft.text, '一行目\n二行目');
    library.save(file, draft, '${draft.text}\n三行目');
    expect(file.readAsBytesSync(), [
      239,
      187,
      191,
      ...utf8.encode('一行目\r\n二行目\r\n三行目'),
    ]);
    expect(library.entries(project), hasLength(1));
  });

  test('貼り付け等で CRLF や CR が混入しても元の改行コードで保存でき再読込できる', () {
    final crlfFile = library.createDraft(project, '第一話.txt');
    crlfFile.writeAsBytesSync(utf8.encode('冒頭\r\n本文'));
    final crlfDraft = library.read(crlfFile);
    library.save(crlfFile, crlfDraft, '冒頭\r\n貼り付け\r末尾\n');
    expect(crlfFile.readAsBytesSync(), utf8.encode('冒頭\r\n貼り付け\r\n末尾\r\n'));
    expect(library.read(crlfFile).text, '冒頭\n貼り付け\n末尾\n');

    final lfFile = library.createDraft(project, '第二話.md');
    final lfDraft = library.read(lfFile);
    library.save(lfFile, lfDraft, '朝\r\n昼\r夜');
    expect(lfFile.readAsBytesSync(), utf8.encode('朝\n昼\n夜'));
    expect(library.read(lfFile).text, '朝\n昼\n夜');
  });

  test('CR 単独改行と空ファイルを安全に読み書きできる', () {
    final emptyFile = library.createDraft(project, '白紙.txt');
    final emptyDraft = library.read(emptyFile);
    expect(emptyDraft.text, isEmpty);
    expect(emptyDraft.lineEnding, '\n');

    final crFile = library.createDraft(project, '旧原稿.txt');
    crFile.writeAsBytesSync(utf8.encode('第一節\r第二節'));
    final crDraft = library.read(crFile);
    expect(crDraft.lineEnding, '\r');
    expect(crDraft.text, '第一節\n第二節');
    library.save(crFile, crDraft, '第一節\n第二節\n第三節');
    expect(crFile.readAsBytesSync(), utf8.encode('第一節\r第二節\r第三節'));
  });

  test('不正な UTF-8 や混在改行を検出する', () {
    expect(() => Draft.decode([255]), throwsA(isA<LibraryException>()));
    expect(
      () => Draft.decode(utf8.encode('朝\n昼\r\n夜')),
      throwsA(isA<LibraryException>()),
    );
  });

  test('名前の衝突を拒否し、移動とごみ箱で原稿を保持する', () {
    final source = library.createDraft(project, '冒頭.md')
      ..writeAsStringSync('夜明け');
    final destination = library.createFolder(project, '原稿');
    final existing = library.createDraft(destination, '冒頭.md');
    expect(
      () => library.move(source, destination),
      throwsA(isA<LibraryException>()),
    );
    expect(existing.readAsStringSync(), isEmpty);
    expect(source.readAsStringSync(), '夜明け');
    library.rename(source, '序章.md');
    library.move(File(p.join(project.path, '序章.md')), destination);
    final moved = File(p.join(destination.path, '序章.md'));
    library.trash(moved);
    expect(moved.existsSync(), isFalse);
    expect(
      Directory(
        p.join(root.path, 'trash'),
      ).listSync(recursive: true).whereType<File>().single.readAsStringSync(),
      '夜明け',
    );
  });

  test('作成・名前変更の同名衝突と無効な名前を拒否する', () {
    expect(
      () => library.createProject('夜明けの記録'),
      throwsA(isA<LibraryException>()),
    );
    library.createFolder(project, '設定');
    expect(
      () => library.createFolder(project, '設定'),
      throwsA(isA<LibraryException>()),
    );
    final first = library.createDraft(project, '無題.txt');
    expect(
      () => library.createDraft(project, '無題.txt'),
      throwsA(isA<LibraryException>()),
    );
    final second = library.createDraft(project, '下書き.md');
    expect(
      () => library.rename(second, '無題.txt'),
      throwsA(isA<LibraryException>()),
    );
    expect(
      () => library.rename(first, '拡張子なし'),
      throwsA(isA<LibraryException>()),
    );
    expect(
      () => library.createDraft(project, 'CON.txt'),
      throwsA(isA<LibraryException>()),
    );
    expect(
      () => library.createFolder(project, '末尾ドット.'),
      throwsA(isA<LibraryException>()),
    );
    expect(
      () => library.createFolder(project, 'あ' * 100),
      throwsA(isA<LibraryException>()),
    );
    expect(library.suggestDraftName(project), '無題2.txt');
  });

  test('プロジェクト自体の不正操作と不正な移動を拒否する', () {
    final otherProject = library.createProject('霧の庭');
    final folder = library.createFolder(project, '第一章');
    final child = library.createFolder(folder, '第一節');
    final file = library.createDraft(folder, '本文.txt');

    expect(
      () => library.rename(project, '別名'),
      throwsA(isA<LibraryException>()),
    );
    expect(() => library.trash(project), throwsA(isA<LibraryException>()));
    expect(() => library.move(folder, child), throwsA(isA<LibraryException>()));
    expect(
      () => library.move(file, otherProject),
      throwsA(isA<LibraryException>()),
    );
  });

  test('パス逸脱とシンボリックリンクを拒否する', () {
    final outside = File(p.join(root.path, '作品外.txt'))..writeAsStringSync('原稿');
    final link = Link(p.join(project.path, 'リンク.txt'))
      ..createSync(outside.path);
    Directory(p.join(project.path, '.git')).createSync();
    expect(library.entries(project), isEmpty);
    expect(
      () => library.createDraft(project, '../作品外.txt'),
      throwsA(isA<LibraryException>()),
    );
    expect(
      () => library.read(File(link.path)),
      throwsA(isA<LibraryException>()),
    );
    expect(() => library.trash(outside), throwsA(isA<LibraryException>()));
    expect(outside.readAsStringSync(), '原稿');
  });

  test('最近開いた作品とテーマを再起動後も保持する', () {
    final newest = library.createProject('霧の庭');
    library.markOpened(project);
    library.markOpened(newest);
    library.setTheme('dark');
    final restarted = LocalLibrary(root);
    expect(restarted.projects().map((item) => item.path), [
      newest.path,
      project.path,
    ]);
    expect(restarted.theme, 'dark');
  });

  test('プロジェクトの名前変更とごみ箱退避・復元を正しく扱う', () {
    final second = library.createProject('霧の庭');
    library.markOpened(project);
    library.markOpened(second);
    final renamed = library.renameProject(second, '朝の庭');
    expect(p.basename(renamed.path), '朝の庭');
    expect(library.projects().map((item) => p.basename(item.path)), [
      '朝の庭',
      '夜明けの記録',
    ]);

    library.trashProject(renamed);
    expect(library.projects().map((item) => p.basename(item.path)), ['夜明けの記録']);
    final trashed = library.trashItems().single;
    expect(trashed.isProject, isTrue);
    expect(trashed.name, '朝の庭');

    library.restoreTrashItem(trashed);
    expect(library.trashItems(), isEmpty);
    expect(
      library.projects().map((item) => p.basename(item.path)),
      contains('朝の庭'),
    );
  });

  test('フォルダとファイルのごみ箱復元で同名衝突を拒否し、完全削除できる', () {
    final folder = library.createFolder(project, '原稿');
    final draft = library.createDraft(folder, '序章.md')
      ..writeAsStringSync('静かな朝');
    library.trash(draft);
    library.trash(folder);

    final items = library.trashItems();
    expect(items, hasLength(2));

    // 親フォルダが消えている状態でもファイルを復元すると親フォルダが再作成されます。
    final draftTrash = items.firstWhere((item) => item.name == '序章.md');
    library.restoreTrashItem(draftTrash);
    final restored = File(p.join(project.path, '原稿', '序章.md'));
    expect(restored.readAsStringSync(), '静かな朝');

    // 同名の「原稿」フォルダが既に存在するため、フォルダの復元は上書きせず拒否されます。
    final folderTrash = library.trashItems().single;
    expect(
      () => library.restoreTrashItem(folderTrash),
      throwsA(isA<LibraryException>()),
    );
    expect(restored.readAsStringSync(), '静かな朝');

    // 完全削除と空にする処理を確認します。
    library.deleteTrashItem(folderTrash);
    expect(library.trashItems(), isEmpty);

    library.trash(restored);
    expect(library.trashItems(), hasLength(1));
    library.emptyTrash();
    expect(library.trashItems(), isEmpty);
  });

  test('破損した設定ファイルから安全に復旧し、残留一時フォルダを掃除できる', () {
    File(p.join(root.path, 'preferences.json')).writeAsStringSync('{壊れたJSON');
    expect(library.theme, isNull);
    expect(library.projects(), hasLength(1));

    final stale = Directory(p.join(project.path, '.novellog-save-stale'))
      ..createSync();
    library.cleanupStaleStaging(project);
    expect(stale.existsSync(), isFalse);
  });

  test('Git コミット作成者情報を永続化し、破損や不正値から安全に復旧する', () {
    expect(library.gitAuthor, isNull);

    library.setGitAuthor(name: ' 綾乃 ', email: ' ayano@example.com ');
    final restarted = LocalLibrary(root);
    expect(restarted.gitAuthor, (name: '綾乃', email: 'ayano@example.com'));

    expect(
      () => library.setGitAuthor(name: '   ', email: 'ayano@example.com'),
      throwsA(isA<LibraryException>()),
    );
    expect(
      () => library.setGitAuthor(name: '綾乃', email: 'a\nb@example.com'),
      throwsA(isA<LibraryException>()),
    );

    final prefs = File(p.join(root.path, 'preferences.json'));
    prefs.writeAsStringSync('{壊れたJSON');
    expect(library.gitAuthor, isNull);

    prefs.writeAsStringSync(
      jsonEncode({'gitAuthorName': 123, 'gitAuthorEmail': 'a@b.c'}),
    );
    expect(library.gitAuthor, isNull);

    prefs.writeAsStringSync(
      jsonEncode({'gitAuthorName': '   ', 'gitAuthorEmail': 'a@b.c'}),
    );
    expect(library.gitAuthor, isNull);
  });

  test('ごみ箱復元で復元先が既に存在する場合に上書きや余分なフォルダ作成を行わない', () {
    final folder = library.createFolder(project, '原稿');
    final trashedDraft = library.createDraft(folder, '序章.md')
      ..writeAsStringSync('退避前の本文');
    library.trash(trashedDraft);
    final trashItem = library.trashItems().single;

    final currentDraft = library.createDraft(folder, '序章.md')
      ..writeAsStringSync('現在の本文');

    expect(
      () => library.restoreTrashItem(trashItem),
      throwsA(isA<LibraryException>()),
    );
    expect(currentDraft.readAsStringSync(), '現在の本文');
    expect(library.trashItems(), hasLength(1));

    final blockingFile = library.createDraft(project, '障害物.txt')
      ..writeAsStringSync('既存ファイル');
    final blockedItem = TrashItem(
      id: trashItem.id,
      name: trashItem.name,
      originalSegments: [p.basename(project.path), '障害物.txt', '序章.md'],
      isDirectory: false,
      isProject: false,
      deletedAt: trashItem.deletedAt,
    );
    expect(
      () => library.restoreTrashItem(blockedItem),
      throwsA(isA<LibraryException>()),
    );
    expect(blockingFile.readAsStringSync(), '既存ファイル');
  });

  test('親プロジェクトが削除済みの原稿を復元しても孤立プロジェクトを生成せず拒否する', () {
    final draft = library.createDraft(project, '序章.md')
      ..writeAsStringSync('霧の朝');
    library.trash(draft);
    final draftTrash = library.trashItems().single;

    library.trashProject(project);
    expect(library.projects(), isEmpty);

    expect(
      () => library.restoreTrashItem(draftTrash),
      throwsA(isA<LibraryException>()),
    );
    expect(library.projects(), isEmpty);
  });

  test('ごみ箱メタデータ保存失敗時は原稿を元の場所へロールバックして保護する', () {
    final draft = library.createDraft(project, '大切な原稿.md')
      ..writeAsStringSync('消えてはいけない本文');
    // trash_metadata.json の場所に同名ディレクトリを置いてメタデータ書き込みを失敗させます。
    Directory(
      p.join(root.path, 'trash_metadata.json'),
    ).createSync(recursive: true);

    expect(() => library.trash(draft), throwsA(isA<FileSystemException>()));
    expect(draft.existsSync(), isTrue);
    expect(draft.readAsStringSync(), '消えてはいけない本文');
  });
}
