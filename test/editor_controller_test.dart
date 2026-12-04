import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/editor_controller.dart';
import 'package:novellog/local_library.dart';

void main() {
  test('空の原稿でも 1 行・0 文字となり、書記素単位で改行を除いて数える', () {
    final controller = DraftEditorController(
      draft: const Draft('', '\n', false),
      save: (_, _) {},
    );
    addTearDown(controller.dispose);

    expect(controller.lineCount, 1);
    expect(controller.characterCount, 0);
    expect(controller.statusLabel, '端末に保存済み');

    // 絵文字（複数コードポイントの書記素）と CRLF 混入を含むテキストを検証します。
    controller.handleEditingValue(
      const TextEditingValue(text: '家族👨‍👩‍👧‍👦\r\n朝\r夜'),
    );
    expect(controller.lineCount, 3);
    expect(controller.characterCount, 5);
    expect(controller.committedText, '家族👨‍👩‍👧‍👦\n朝\n夜');
    expect(controller.hasUnsavedChanges, isTrue);
    expect(controller.statusLabel, '編集中');
  });

  test('IME 変換中は保存を予約せず、確定後に自動保存される', () async {
    final saved = <String>[];
    final controller = DraftEditorController(
      draft: const Draft('', '\n', false),
      save: (_, text) => saved.add(text),
      autoSaveDelay: const Duration(milliseconds: 50),
    );
    addTearDown(controller.dispose);

    controller.handleEditingValue(
      const TextEditingValue(
        text: 'よあけ',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      ),
    );
    expect(controller.isComposing, isTrue);
    expect(controller.statusLabel, '編集中');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(saved, isEmpty);

    controller.handleEditingValue(
      const TextEditingValue(
        text: '夜明け',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    expect(controller.isComposing, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(saved, ['夜明け']);
    expect(controller.statusLabel, '端末に保存済み');
  });

  test('保存失敗時に理由を保持し、再試行成功でエラー状態を解除する', () {
    var shouldFail = true;
    final saved = <String>[];
    final controller = DraftEditorController(
      draft: const Draft('', '\n', false),
      save: (_, text) {
        if (shouldFail) throw const FileSystemException('容量不足');
        saved.add(text);
      },
    );
    addTearDown(controller.dispose);

    controller.handleEditingValue(const TextEditingValue(text: '霧の向こう'));
    expect(controller.flush(), isFalse);
    expect(controller.hasSaveError, isTrue);
    expect(controller.errorMessage, isNotNull);
    expect(controller.statusLabel, '保存に失敗しました');

    shouldFail = false;
    expect(controller.flush(), isTrue);
    expect(controller.hasSaveError, isFalse);
    expect(controller.errorMessage, isNull);
    expect(controller.statusLabel, '端末に保存済み');
    expect(saved, ['霧の向こう']);
  });

  test('長文入力時の遅延集計が flush で直ちに最新値へ同期される', () {
    final saved = <String>[];
    final controller = DraftEditorController(
      draft: const Draft('', '\n', false),
      save: (_, text) => saved.add(text),
      immediateMetricsThreshold: 5,
      metricsDebounceDelay: const Duration(seconds: 5),
    );
    addTearDown(controller.dispose);

    controller.handleEditingValue(const TextEditingValue(text: 'あいうえおかきくけこ'));
    expect(controller.flush(), isTrue);
    expect(controller.characterCount, 10);
    expect(controller.lineCount, 1);
    expect(saved, ['あいうえおかきくけこ']);
  });
}
