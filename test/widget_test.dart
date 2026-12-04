import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/editor.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/main.dart';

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

  testWidgets('IME の未確定文字を保存せず、選択範囲を保持する', (tester) async {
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
}
