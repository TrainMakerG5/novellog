import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/project/project_config.dart';
import 'package:novellog/project/project_search.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory project;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('novellog-search-test-');
    project = Directory(p.join(temp.path, '月の船便'))..createSync();
  });

  tearDown(() => temp.deleteSync(recursive: true));

  File writeDraft(String relativePath, String text) {
    final file = File(p.joinAll([project.path, ...relativePath.split('/')]));
    file.parent.createSync(recursive: true);
    return file..writeAsStringSync(text);
  }

  String highlightedText(SearchMatch match) => match.snippet.substring(
    match.matchStartInSnippet,
    match.matchEndInSnippet,
  );

  test('ファイル名、本文、両方を大文字・小文字を区別せず検索する', () {
    final named = writeDraft('LANTERN.md', 'The boat left.');
    final body = writeDraft('場面/夜明け.txt', 'A Lantern lit the shore.');
    final both = writeDraft('Old Lantern.md', 'A lantern, a LANTERN.');
    writeDraft('月.md', 'An empty sky.');

    final filenames = ProjectSearch.search(
      project,
      'laNTeRn',
      mode: SearchMode.filename,
    );
    expect(filenames.searchedFileCount, 4);
    expect(filenames.skippedCount, 0);
    expect(filenames.matches.map((match) => match.file.path), [
      named.path,
      both.path,
    ]);
    final nameMatch = filenames.matches.first;
    expect(nameMatch.fileName, 'LANTERN.md');
    expect(nameMatch.relativePath, 'LANTERN.md');
    expect(nameMatch.isFilenameMatch, isTrue);
    expect(nameMatch.lineNumber, isNull);
    expect(highlightedText(nameMatch), 'LANTERN');

    final content = ProjectSearch.search(
      project,
      'LANTERN',
      mode: SearchMode.content,
    );
    expect(content.matches.map((match) => match.file.path), [
      both.path,
      body.path,
    ]);
    expect(content.matches.every((match) => !match.isFilenameMatch), isTrue);
    expect(content.matches.last.relativePath, '場面/夜明け.txt');
    expect(highlightedText(content.matches.last), 'Lantern');

    final all = ProjectSearch.search(project, 'lantern');
    expect(all.matches.where((match) => match.isFilenameMatch), hasLength(2));
    expect(all.matches.where((match) => !match.isFilenameMatch), hasLength(2));
  });

  test('対応する拡張子だけを読み込む', () {
    for (final name in [
      '原稿.TXT',
      '場面.Md',
      '結末.MARKDOWN',
      '資料.pdf',
      '画像.png',
      '拡張子なし',
      '原稿.txt.bak',
    ]) {
      writeDraft(name, '灯台');
    }

    final result = ProjectSearch.search(project, '灯台');
    expect(
      result.matches.map((match) => match.fileName),
      unorderedEquals(['原稿.TXT', '場面.Md', '結末.MARKDOWN']),
    );
    expect(result.searchedFileCount, 3);
    expect(result.skippedCount, 0);
  });

  test('隠し項目と Git 内部項目を除外し、不正な UTF-8 を集計する', () {
    writeDraft('見える.txt', '星の便り');
    writeDraft('.星.txt', '星の便り');
    writeDraft('.隠し/星.md', '星の便り');
    writeDraft('.git/星.md', '星の便り');
    writeDraft('本文/.git/星.md', '星の便り');
    writeDraft('壊れた星.txt', '').writeAsBytesSync([0xff, 0xfe]);
    writeDraft('.隠し/壊れた星.txt', '').writeAsBytesSync([0xff, 0xfe]);

    final result = ProjectSearch.search(project, '星');
    expect(result.matches.single.relativePath, '見える.txt');
    expect(result.skippedCount, 1);
    expect(result.searchedFileCount, 1);

    final filename = ProjectSearch.search(
      project,
      '星',
      mode: SearchMode.filename,
    );
    expect(filename.matches, isEmpty);
    expect(filename.skippedCount, 1);
  });

  test('ファイルとフォルダのシンボリックリンクをたどらない', () {
    final realDraft = writeDraft('本文/船.txt', '灯台');
    final outside = Directory(p.join(temp.path, '外部'))..createSync();
    final outsideDraft = File(p.join(outside.path, '灯台.md'))
      ..writeAsStringSync('灯台');
    bool createLink(String name, String target) {
      try {
        Link(p.join(project.path, name)).createSync(target);
        return true;
      } on FileSystemException {
        if (!Platform.isWindows) rethrow;
        markTestSkipped('この環境ではシンボリックリンクを作成できません。');
        return false;
      }
    }

    if (!createLink('灯台リンク.md', outsideDraft.path) ||
        !createLink('リンク資料', outside.path)) {
      return;
    }
    final result = ProjectSearch.search(project, '灯台');
    expect(result.matches.single.file.path, realDraft.path);
    expect(result.searchedFileCount, 1);
    expect(result.skippedCount, 0);
    expect(
      ProjectSearch.search(
        Directory(p.join(project.path, 'リンク資料')),
        '灯台',
      ).matches,
      isEmpty,
    );
  });

  test('UTF-8 BOM を除き、改行コードをまたいで行番号と抜粋の範囲を返す', () {
    final draft = writeDraft('航海.md', '');
    final longLine = '${'あ' * 150}LANTERN${'🚢' * 150}';
    draft.writeAsBytesSync([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode('Lantern が灯る。\r\n空行の次。\r  $longLine  \n\t 小さな lantern  '),
    ]);
    final result = ProjectSearch.search(
      project,
      'lantern',
      mode: SearchMode.content,
    );
    expect(result.matches.map((match) => match.lineNumber), [1, 3, 4]);
    final first = result.matches.first;
    expect(first.snippet, 'Lantern が灯る。');
    expect(first.matchStartInSnippet, 0);
    expect(first.matchEndInSnippet, 7);
    final cropped = result.matches[1];
    expect(cropped.snippet, startsWith('…'));
    expect(cropped.snippet, endsWith('…'));
    expect(cropped.snippet.length, lessThan(longLine.length));
    expect(utf8.decode(utf8.encode(cropped.snippet)), cropped.snippet);
    expect(highlightedText(cropped), 'LANTERN');
    expect(result.matches.last.snippet, '小さな lantern');
    expect(highlightedText(result.matches.last), 'lantern');
  });

  test('正規表現の記号を文字どおりに検索し、抜粋より長い一致を保持する', () {
    final literal = writeDraft('船.md', 'AXB\nA.B');
    final longTerm = '月' * 150;
    writeDraft('月.md', '${'波' * 200}$longTerm${'波' * 200}');

    final punctuation = ProjectSearch.search(project, 'a.b');
    expect(punctuation.matches.single.file.path, literal.path);
    expect(punctuation.matches.single.lineNumber, 2);
    expect(highlightedText(punctuation.matches.single), 'A.B');
    final long = ProjectSearch.search(project, longTerm);
    expect(long.matches.single.snippet, '…$longTerm…');
    expect(highlightedText(long.matches.single), longTerm);
  });

  test('自動判定と明示設定を使い、入れ子では最も深い役割で絞り込む', () {
    writeDraft('Characters/第一部/船長.md', '灯台');
    writeDraft('Characters/第一部/メモ/日誌.md', '灯台');
    writeDraft('Plots/第一章.md', '灯台');
    writeDraft('メモ/保留.md', '灯台');
    writeDraft('分類なし.txt', '灯台');

    final auto = ProjectSearch.search(
      project,
      '灯台',
      roles: {DirectoryRole.plots},
    );
    expect(auto.matches.single.relativePath, 'Plots/第一章.md');
    expect(auto.matches.single.role, DirectoryRole.plots);

    const config = ProjectConfig(
      directories: {
        DirectoryRole.manuscripts: 'Plots',
        DirectoryRole.notes: 'Characters/第一部/メモ',
      },
    );
    final characters = ProjectSearch.search(
      project,
      '灯台',
      roles: {DirectoryRole.characters},
      config: config,
    );
    expect(characters.matches.single.relativePath, 'Characters/第一部/船長.md');
    expect(characters.matches.single.role, DirectoryRole.characters);
    expect(characters.searchedFileCount, 1);

    config.save(project);
    final explicit = ProjectSearch.search(
      project,
      '灯台',
      roles: {DirectoryRole.manuscripts, DirectoryRole.notes},
    );
    expect(
      {for (final match in explicit.matches) match.relativePath: match.role},
      {
        'Characters/第一部/メモ/日誌.md': DirectoryRole.notes,
        'Plots/第一章.md': DirectoryRole.manuscripts,
      },
    );
    expect(
      ProjectSearch.search(project, '灯台', roles: {DirectoryRole.plots}).matches,
      isEmpty,
    );
    final unfiltered = ProjectSearch.search(project, '灯台', roles: {});
    expect(unfiltered.matches, hasLength(5));
    expect(
      unfiltered.matches
          .singleWhere((match) => match.relativePath == '分類なし.txt')
          .role,
      isNull,
    );
  });

  test('空のクエリと結果件数の上限を処理する', () {
    writeDraft('灯台.md', '灯台\n灯台\n灯台');
    expect(ProjectSearch.search(project, '  ').searchedFileCount, 0);
    expect(ProjectSearch.search(project, '灯台', maxMatches: 0).matches, isEmpty);
    final capped = ProjectSearch.search(project, '灯台', maxMatches: 2);
    expect(capped.matches.map((match) => match.lineNumber), [null, 1]);
    expect(capped.searchedFileCount, 1);
  });
}
