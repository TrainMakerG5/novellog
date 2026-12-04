import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/editor.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/main.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets('作品と原稿を作成し、保存後に開き直す', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-');
    addTearDown(() => root.deleteSync(recursive: true));
    await tester.pumpWidget(NovellogApp(library: LocalLibrary(root)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('プロジェクトを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '夜明けの記録');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ファイルを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '序章.md');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '庭に霧が降りた。');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('端末に保存済み'), findsOneWidget);
    expect(find.text('8 文字 · 1 行'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('序章.md'));
    await tester.pumpAndSettle();
    expect(find.text('庭に霧が降りた。'), findsOneWidget);
  });

  testWidgets('クローンした作品で変更を確認し、日時のメッセージでコミットする', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-git-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    Directory(p.join(project.path, '.git')).createSync();

    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var committed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['path'], project.path);
      switch (call.method) {
        case 'review':
          return {
            'branch': 'refs/heads/master',
            'head': 'base',
            'tree': 'reviewed-tree',
            'changes': [
              if (!committed) {'kind': 'modified', 'path': '原稿/序章.md'},
            ],
          };
        case 'commit':
          expect(call.arguments['head'], 'base');
          expect(call.arguments['tree'], 'reviewed-tree');
          expect(
            call.arguments['message'],
            matches(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$'),
          );
          expect(call.arguments['email'], 'novellog@localhost');
          committed = true;
          return null;
        default:
          fail('想定外の Git 操作です。');
      }
    });

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('夜明けの記録'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('変更とコミット'));
    await tester.pumpAndSettle();
    expect(find.text('原稿/序章.md'), findsOneWidget);
    await tester.tap(find.text('端末にコミット'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'コミット'));
    await tester.pumpAndSettle();
    expect(committed, isTrue);
    expect(find.text('コミットする変更はありません。'), findsOneWidget);
    expect(find.text('端末にコミットしました。'), findsOneWidget);
  });

  testWidgets('フォルダ作成・名前変更・移動・ごみ箱への削除と復元を行える', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-ops-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    library.createDraft(project, '冒頭.md').writeAsStringSync('霧が晴れる。');

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('夜明けの記録'));
    await tester.pumpAndSettle();

    // フォルダを作成します。
    await tester.tap(find.byTooltip('フォルダを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '原稿');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(find.text('原稿'), findsOneWidget);

    // ファイルを名前変更します。
    final draftTile = find.ancestor(
      of: find.text('冒頭.md'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: draftTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('名前を変更'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '第一章.md');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    // ファイルを「原稿」フォルダへ移動します。
    final renamedTile = find.ancestor(
      of: find.text('第一章.md'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: renamedTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('移動'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('原稿')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ここに移動'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsNothing);

    // 「原稿」フォルダを開き、削除キャンセルと削除確定を確認します。
    await tester.tap(find.text('原稿'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    final movedTile = find.ancestor(
      of: find.text('第一章.md'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: movedTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    await tester.tap(
      find.descendant(of: movedTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除').last);
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsNothing);

    // プロジェクト一覧へ戻り、ごみ箱画面から復元します。
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('ごみ箱'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    await tester.tap(find.byTooltip('項目の操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('復元'));
    await tester.pumpAndSettle();
    expect(find.text('ごみ箱は空です。'), findsOneWidget);
    expect(
      File(p.join(project.path, '原稿', '第一章.md')).readAsStringSync(),
      '霧が晴れる。',
    );
  });

  testWidgets('テーマ切り替えとプロジェクトの名前変更・削除を行える', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-proj-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    library.createProject('夜明けの記録');

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('テーマ'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('ダーク'),
        matching: find.byType(CheckedPopupMenuItem<ThemeMode>),
      ),
    );
    await tester.pumpAndSettle();
    expect(library.theme, 'dark');

    await tester.tap(find.byTooltip('プロジェクトの操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('名前を変更'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '霧の記録');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(find.text('霧の記録'), findsOneWidget);

    await tester.tap(find.byTooltip('プロジェクトの操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除').last);
    await tester.pumpAndSettle();
    expect(find.text('霧の記録'), findsNothing);
    expect(library.trashItems(), hasLength(1));
  });

  testWidgets('不正な UTF-8 や混在改行ファイルは開かずにエラーを表示する', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-bad-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('検証用作品');
    File(
      p.join(project.path, '混在.txt'),
    ).writeAsBytesSync(utf8.encode('朝\n昼\r\n夜'));

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('検証用作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('混在.txt'));
    await tester.pumpAndSettle();

    expect(find.text('複数の改行コードが混在しています。'), findsOneWidget);
    expect(find.byType(DraftEditor), findsNothing);
  });

  testWidgets('IME の未確定文字を保存せず、選択範囲を保持し戻る操作を抑止する', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '本文.txt',
          draft: const Draft('', '\n', false),
          save: (_, text) => saved.add(text),
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    const composing = TextEditingValue(
      text: 'あさ',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump(const Duration(seconds: 1));
    expect(saved, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(find.text('入力を確定してから戻ってください。'), findsOneWidget);

    final committed = composing.copyWith(
      text: '朝',
      selection: const TextSelection.collapsed(offset: 1),
      composing: TextRange.empty,
    );
    tester.testTextInput.updateEditingValue(committed);
    await tester.pump(const Duration(milliseconds: 400));
    expect(saved, ['朝']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.value,
      committed,
    );
  });

  testWidgets('バックグラウンド移行時は待機中の編集を保存する', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '本文.txt',
          draft: const Draft('', '\n', false),
          save: (_, text) => saved.add(text),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '朝の光');
    expect(saved, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(saved, ['朝の光']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('保存に失敗した内容は画面に残り再試行できる', (tester) async {
    var fail = true;
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '本文.txt',
          draft: const Draft('', '\n', false),
          save: (_, text) {
            if (fail) throw const FileSystemException('書き込めません。');
            saved.add(text);
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '霧の庭');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(find.text('保存に失敗しました'), findsOneWidget);
    expect(find.text('霧の庭'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('再試行'));
    await tester.pump();
    expect(saved, ['霧の庭']);
  });

  testWidgets('保存失敗が続く場合も確認のうえで保存せずに戻れる', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => DraftEditor(
                      fileName: '本文.txt',
                      draft: const Draft('', '\n', false),
                      save: (_, _) => throw const FileSystemException('容量不足'),
                    ),
                  ),
                );
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '未保存の文');
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('変更を保存できませんでした'), findsOneWidget);
    await tester.tap(find.text('保存せずに戻る'));
    await tester.pumpAndSettle();
    expect(find.text('開く'), findsOneWidget);
  });
}
