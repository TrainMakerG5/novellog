import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novellog/ui/export_page.dart';
import 'package:novellog/ui/preview_page.dart';
import 'package:novellog/writing/novel_markup.dart';
import 'package:novellog/writing/ruby_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  group('NovelMarkupParser', () {
    test('空文字と通常本文、改行コード正規化を正しく解析する', () {
      expect(NovelMarkupParser.parse(''), isEmpty);
      expect(NovelMarkupParser.parse('朝焼け\r\n昼下がり\r夕暮れ'), const [
        PlainTextToken('朝焼け\n昼下がり\n夕暮れ'),
      ]);
    });

    test('明示ルビと半角パイプを解析する', () {
      expect(NovelMarkupParser.parse('ここは｜カタカナ《るび》と|ひらがな《かな》の世界だ。'), const [
        PlainTextToken('ここは'),
        RubyToken(base: 'カタカナ', ruby: 'るび', hasExplicitPipe: true),
        PlainTextToken('と'),
        RubyToken(base: 'ひらがな', ruby: 'かな', hasExplicitPipe: true),
        PlainTextToken('の世界だ。'),
      ]);
    });

    test('暗黙の漢字ルビと反復記号を解析する', () {
      expect(
        NovelMarkupParser.parse('あの日、銀河鉄道《ぎんがてつどう》で人々《ひとびと》は〇〇《まるまる》を見た。'),
        const [
          PlainTextToken('あの日、'),
          RubyToken(base: '銀河鉄道', ruby: 'ぎんがてつどう', hasExplicitPipe: false),
          PlainTextToken('で'),
          RubyToken(base: '人々', ruby: 'ひとびと', hasExplicitPipe: false),
          PlainTextToken('は'),
          RubyToken(base: '〇〇', ruby: 'まるまる', hasExplicitPipe: false),
          PlainTextToken('を見た。'),
        ],
      );
    });

    test('漢字直後でない山括弧は通常テキストとして扱う', () {
      expect(NovelMarkupParser.parse('《システム通知》ひらがな《るび》'), const [
        PlainTextToken('《システム通知》ひらがな《るび》'),
      ]);
    });

    test('傍点記法と漢字直後の傍点を正しく区別する', () {
      expect(NovelMarkupParser.parse('それは《《絶対》》に漢字《《重要》》だ。'), const [
        PlainTextToken('それは'),
        BoutenToken('絶対'),
        PlainTextToken('に漢字'),
        BoutenToken('重要'),
        PlainTextToken('だ。'),
      ]);
    });

    test('未閉じ括弧・空括弧・複数パイプ・改行またぎを安全に処理する', () {
      expect(NovelMarkupParser.parse('｜未閉じ《るび'), const [
        PlainTextToken('｜未閉じ《るび'),
      ]);
      expect(NovelMarkupParser.parse('漢字《未閉じ'), const [
        PlainTextToken('漢字《未閉じ'),
      ]);
      expect(NovelMarkupParser.parse('《《未閉じ》'), const [
        PlainTextToken('《《未閉じ》'),
      ]);
      expect(NovelMarkupParser.parse('｜親文字《》と漢字《》と｜《空親》と《《》》'), const [
        PlainTextToken('｜親文字《》と漢字《》と｜《空親》と《《》》'),
      ]);
      expect(NovelMarkupParser.parse('｜前の文｜親文字《るび》'), const [
        PlainTextToken('｜前の文'),
        RubyToken(base: '親文字', ruby: 'るび', hasExplicitPipe: true),
      ]);
      expect(NovelMarkupParser.parse('｜親文字\n《るび》と《《改行\nまたぎ》》'), const [
        PlainTextToken('｜親文字\n《るび》と《《改行\nまたぎ》》'),
      ]);
      expect(NovelMarkupParser.parse('漢字《未閉じ 《《強調》》と｜未閉じ《あ ｜次《つぎ》'), const [
        PlainTextToken('漢字《未閉じ '),
        BoutenToken('強調'),
        PlainTextToken('と｜未閉じ《あ '),
        RubyToken(base: '次', ruby: 'つぎ', hasExplicitPipe: true),
      ]);
    });
  });

  group('NovelExporter', () {
    const sample = '｜魔法少女《まじかるがーる》は夜空《よぞら》で《《決意》》した。\n\n次の行<test>&"';

    test('小説家になろう形式で出力する', () {
      expect(
        NovelExporter.export(sample, format: ExportFormat.narou),
        '｜魔法少女《まじかるがーる》は｜夜空《よぞら》で｜決《・》｜意《・》した。\n\n次の行<test>&"',
      );
    });

    test('カクヨム形式で出力する', () {
      expect(
        NovelExporter.export(sample, format: ExportFormat.kakuyomu),
        '｜魔法少女《まじかるがーる》は｜夜空《よぞら》で《《決意》》した。\n\n次の行<test>&"',
      );
    });

    test('HTML 形式でエスケープとタグ変換を行う', () {
      expect(
        NovelExporter.export(sample, format: ExportFormat.html),
        '<p><ruby>魔法少女<rp>（</rp><rt>まじかるがーる</rt><rp>）</rp></ruby>は'
        '<ruby>夜空<rp>（</rp><rt>よぞら</rt><rp>）</rp></ruby>で'
        '<em class="bouten">決意</em>した。</p>\n'
        '<p><br></p>\n'
        '<p>次の行&lt;test&gt;&amp;&quot;</p>',
      );
    });

    test('プレーンテキスト形式でルビ削除と括弧展開を切り替えられる', () {
      expect(
        NovelExporter.export(
          sample,
          format: ExportFormat.plainText,
          plainTextRubyMode: PlainTextRubyMode.strip,
        ),
        '魔法少女は夜空で決意した。\n\n次の行<test>&"',
      );
      expect(
        NovelExporter.export(
          sample,
          format: ExportFormat.plainText,
          plainTextRubyMode: PlainTextRubyMode.parentheses,
        ),
        '魔法少女（まじかるがーる）は夜空（よぞら）で決意した。\n\n次の行<test>&"',
      );
    });

    test('複数章のエクスポートに対応する', () {
      const chapters = [
        ExportChapter(title: '第一章 <序>', content: '夜空《よぞら》'),
        ExportChapter(title: '第二章', content: '《《覚醒》》'),
      ];
      expect(
        NovelExporter.exportChapters(chapters, format: ExportFormat.narou),
        '第一章 <序>\n｜夜空《よぞら》\n\n第二章\n｜覚《・》｜醒《・》',
      );
      expect(
        NovelExporter.exportChapters(chapters, format: ExportFormat.html),
        '<h2>第一章 &lt;序&gt;</h2>\n'
        '<p><ruby>夜空<rp>（</rp><rt>よぞら</rt><rp>）</rp></ruby></p>\n'
        '<h2>第二章</h2>\n'
        '<p><em class="bouten">覚醒</em></p>',
      );
    });
  });

  group('NovelMarkupToolbar', () {
    testWidgets('空選択時に記法を挿入し、適切なカーソル位置に配置する', (tester) async {
      final controller = TextEditingController(text: '朝');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection.collapsed(offset: 1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NovelMarkupToolbar(controller: controller)),
        ),
      );

      await tester.tap(find.text('ルビ'));
      await tester.pump();
      expect(controller.text, '朝｜《》');
      expect(controller.selection, const TextSelection.collapsed(offset: 2));

      controller.value = const TextEditingValue(
        text: '朝',
        selection: TextSelection.collapsed(offset: 1),
      );
      await tester.tap(find.text('傍点'));
      await tester.pump();
      expect(controller.text, '朝《《》》');
      expect(controller.selection, const TextSelection.collapsed(offset: 3));

      controller.value = const TextEditingValue(
        text: '朝',
        selection: TextSelection.collapsed(offset: 1),
      );
      await tester.tap(find.text('「」'));
      await tester.pump();
      expect(controller.text, '朝「」');
      expect(controller.selection, const TextSelection.collapsed(offset: 2));

      await tester.tap(find.text('……'));
      await tester.pump();
      expect(controller.text, '朝「……」');
      expect(controller.selection, const TextSelection.collapsed(offset: 4));

      await tester.tap(find.text('──'));
      await tester.pump();
      expect(controller.text, '朝「……──」');
      expect(controller.selection, const TextSelection.collapsed(offset: 6));
    });

    testWidgets('選択範囲がある場合は選択文字列を囲む', (tester) async {
      final controller = TextEditingController(text: '星を見る');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 1,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NovelMarkupToolbar(controller: controller)),
        ),
      );

      await tester.tap(find.text('ルビ'));
      await tester.pump();
      expect(controller.text, '｜星《》を見る');
      expect(controller.selection, const TextSelection.collapsed(offset: 3));

      controller.value = const TextEditingValue(
        text: '星を見る',
        selection: TextSelection(baseOffset: 0, extentOffset: 1),
      );
      await tester.tap(find.text('傍点'));
      await tester.pump();
      expect(controller.text, '《《星》》を見る');
      expect(controller.selection, const TextSelection.collapsed(offset: 5));

      controller.value = const TextEditingValue(
        text: '星を見る',
        selection: TextSelection(baseOffset: 0, extentOffset: 4),
      );
      await tester.tap(find.text('「」'));
      await tester.pump();
      expect(controller.text, '「星を見る」');
      expect(controller.selection, const TextSelection.collapsed(offset: 6));
    });

    testWidgets('IME 変換中は挿入をスキップし、折りたたみ切り替えができる', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      const composing = TextEditingValue(
        text: 'かんじ',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      controller.value = composing;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NovelMarkupToolbar(controller: controller)),
        ),
      );

      await tester.tap(find.text('ルビ'));
      await tester.pump();
      expect(controller.value, composing);

      await tester.tap(find.byTooltip('記号ツールバーを折りたたむ'));
      await tester.pump();
      expect(find.text('ルビ'), findsNothing);

      await tester.tap(find.byTooltip('記号ツールバーを展開'));
      await tester.pump();
      expect(find.text('ルビ'), findsOneWidget);
    });
  });

  group('プレビューウィジェットと PreviewPage', () {
    testWidgets('HorizontalNovelPreview がルビと傍点を描画する', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: HorizontalNovelPreview(text: '銀河《ぎんが》の《《光》》')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ぎんが'), findsOneWidget);
      expect(find.text('銀河'), findsOneWidget);
      expect(find.text('・'), findsOneWidget);
      expect(find.text('光'), findsOneWidget);
    });

    testWidgets('VerticalNovelPreview が横逆スクロールと CustomPaint で描画する', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 180,
              child: VerticalNovelPreview(
                text: '「あいうえおかきくけこさしすせそ」\n銀河鉄道《ぎんがてつどう》の《《星々》》、輝く。',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      expect(scrollView.scrollDirection, Axis.horizontal);
      expect(scrollView.reverse, isTrue);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('PreviewPage で横書き・縦書きと文字サイズ・行間を切り替えられる', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PreviewPage(title: '第一章', text: '夜空《よぞら》に《《星》》が降る。'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(HorizontalNovelPreview), findsOneWidget);
      expect(find.byType(VerticalNovelPreview), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, '大'));
      await tester.tap(find.widgetWithText(ChoiceChip, '広い'));
      await tester.tap(find.widgetWithText(ChoiceChip, '縦書き'));
      await tester.pumpAndSettle();

      expect(find.byType(VerticalNovelPreview), findsOneWidget);
      expect(find.byType(HorizontalNovelPreview), findsNothing);
      final vertical = tester.widget<VerticalNovelPreview>(
        find.byType(VerticalNovelPreview),
      );
      expect(vertical.fontSize, PreviewFontSize.large.size);
      expect(vertical.lineHeight, PreviewLineHeight.relaxed.height);
    });
  });

  group('ExportPage', () {
    testWidgets('形式切り替えとクリップボードへのコピーができる', (tester) async {
      String? copiedText;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: ExportPage(title: '夜明け', text: '｜光《ひかり》と《《影》》'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('｜光《ひかり》と｜影《・》'), findsOneWidget);
      expect(find.text('ファイルに保存'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'プレーンテキスト'));
      await tester.pumpAndSettle();
      expect(find.text('光と影'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, '括弧で展開'));
      await tester.pumpAndSettle();
      expect(find.text('光（ひかり）と影'), findsOneWidget);

      await tester.tap(find.text('クリップボードにコピー'));
      await tester.pumpAndSettle();
      expect(copiedText, '光（ひかり）と影');
      expect(find.text('クリップボードにコピーしました。'), findsOneWidget);
    });

    testWidgets('章一覧出力とファイル保存（パス逸脱拒否・上書き確認含む）を行える', (tester) async {
      final dir = Directory.systemTemp.createTempSync('novellog-export-');
      addTearDown(() => dir.deleteSync(recursive: true));

      final existingFile = File(p.join(dir.path, 'existing.txt'))
        ..writeAsStringSync('元の内容');

      await tester.pumpWidget(
        MaterialApp(
          home: ExportPage(
            title: '星物語',
            chapters: const [ExportChapter(title: '序章', content: '星《ほし》の記録')],
            targetDirectory: dir,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('対象: 1 章'), findsOneWidget);
      expect(find.text('序章\n｜星《ほし》の記録'), findsOneWidget);

      // パス逸脱するファイル名は拒否されます。
      await tester.tap(find.text('ファイルに保存'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '../escape.txt');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('ファイル名に使えない記号が含まれています。'), findsOneWidget);

      // 既存ファイル名を指定すると上書き確認ダイアログが出ます。
      await tester.enterText(find.byType(TextFormField), 'existing.txt');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.text('同名のファイルが既に存在します'), findsOneWidget);

      // キャンセルすると元の内容は保持されます。
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(existingFile.readAsStringSync(), '元の内容');

      // もう一度実行して「上書き保存」を選ぶとファイルが更新されます。
      await tester.tap(find.text('ファイルに保存'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'existing.txt');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('上書き保存'));
      await tester.pumpAndSettle();

      expect(existingFile.readAsStringSync(), '序章\n｜星《ほし》の記録');
      expect(find.text('「existing.txt」に保存しました。'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 新規ファイル保存および書き込み失敗時の安全処理を確認します。
      Directory(p.join(dir.path, 'locked_dir.txt')).createSync();
      await tester.tap(find.text('ファイルに保存'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'locked_dir.txt');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ファイルへの保存に失敗しました'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ファイルに保存'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'new_export.txt');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      final savedFile = File(p.join(dir.path, 'new_export.txt'));
      expect(savedFile.existsSync(), isTrue);
      expect(savedFile.readAsStringSync(), '序章\n｜星《ほし》の記録');
    });
  });
}
