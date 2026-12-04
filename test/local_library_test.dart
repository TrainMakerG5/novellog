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
}
