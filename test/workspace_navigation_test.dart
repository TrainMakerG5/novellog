import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novellog/design/app_preferences.dart';
import 'package:novellog/editor.dart';
import 'package:novellog/graph/graph_repository.dart';
import 'package:novellog/graph/relationship_graph_models.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/main.dart';
import 'package:novellog/ui/git_history_page.dart';
import 'package:novellog/ui/graph/relationship_graph_view.dart';
import 'package:novellog/ui/project_workspace_page.dart';
import 'package:novellog/ui/reference_sheet.dart';
import 'package:novellog/ui/workspace_session.dart';
import 'package:path/path.dart' as p;

LocalLibrary _library() {
  final root = Directory.systemTemp.createTempSync('novellog-workspace-');
  addTearDown(() => root.deleteSync(recursive: true));
  return LocalLibrary(root);
}

void _viewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

LastOpenedDraft _position(
  Directory project,
  String path, {
  int cursor = 0,
  double scroll = 0,
}) => LastOpenedDraft(
  projectFolderName: p.basename(project.path),
  relativeFilePath: path,
  cursorOffset: cursor,
  scrollOffset: scroll,
  updatedAtIso: '2026-01-01T00:00:00Z',
);

Future<void> _tab(WidgetTester tester, String label) async {
  final nav = find.byWidgetPredicate(
    (widget) => widget is NavigationBar || widget is NavigationRail,
  );
  await tester.tap(find.descendant(of: nav, matching: find.text(label)));
  await tester.pumpAndSettle();
}

EditableText _editable(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText));

void main() {
  for (final confirm in [true, false]) {
    testWidgets(
      confirm ? '初回は Paper を選択し、変更したテーマを確定する' : 'Paper のまま初回テーマ選択をスキップできる',
      (tester) async {
        final library = _library();
        await tester.pumpWidget(
          NovellogApp(library: library, enableFirstLaunchThemePicker: true),
        );
        await tester.pumpAndSettle();
        expect(find.text('Novellog へようこそ'), findsOneWidget);
        expect(find.text('テーマ: Paper'), findsOneWidget);
        if (confirm) {
          await tester.ensureVisible(find.text('Graphite'));
          await tester.tap(find.text('Graphite'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(confirm ? 'この外観で始める' : 'あとで選ぶ'));
        await tester.pumpAndSettle();
        expect(find.text('本棚'), findsOneWidget);
        final saved = AppPreferencesController(library);
        addTearDown(saved.dispose);
        expect(saved.preferences.themeInitialized, isTrue);
        expect(
          saved.preferences.colorTheme,
          confirm ? NovellogColorTheme.graphite : NovellogColorTheme.paper,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          NovellogApp(library: library, enableFirstLaunchThemePicker: true),
        );
        await tester.pumpAndSettle();
        expect(find.text('Novellog へようこそ'), findsNothing);
      },
    );
  }

  testWidgets('本棚から前回のカーソルとスクロール位置を再開し、削除済み原稿は表示しない', (tester) async {
    final library = _library();
    final project = library.createProject('霧の記録');
    final file = library.createDraft(project, '序章.md')
      ..writeAsStringSync(List.filled(100, '夜明けの庭。').join('\n'));
    final preferences = AppPreferencesController(library);
    addTearDown(preferences.dispose);
    preferences.setLastOpenedDraft(
      _position(project, '序章.md', cursor: 3, scroll: 90),
    );
    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前回の続きを書く'));
    await tester.pumpAndSettle();
    expect(_editable(tester).controller.selection.extentOffset, 3);
    expect(_editable(tester).scrollController!.offset, closeTo(90, 1));
    file.deleteSync();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    expect(find.text('前回の続きを書く'), findsNothing);
    expect(find.text('霧の記録'), findsOneWidget);
  });

  testWidgets('起動時に前回の原稿を直接開き、戻ると本棚を表示する', (tester) async {
    final library = _library();
    final project = library.createProject('朝の記録');
    library.createDraft(project, '朝.md').writeAsStringSync('新しい朝。');
    final prefs = AppPreferencesController(library);
    addTearDown(prefs.dispose);
    prefs.setLastOpenedDraft(_position(project, '朝.md', cursor: 2));
    prefs.setOpenLastDraftOnLaunch(true);
    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    expect(find.byType(DraftEditor), findsOneWidget);
    expect(_editable(tester).controller.selection.extentOffset, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('本棚'), findsOneWidget);
  });

  testWidgets('4 タブ間で本文とカーソルを保持し、移動前に原稿を保存する', (tester) async {
    _viewport(tester, const Size(390, 844));
    final library = _library();
    final project = library.createProject('庭の話');
    final file = library.createDraft(project, '序章.md');
    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('庭の話'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('序章'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '夜明けの庭。');
    final controller = _editable(tester).controller;
    final undoController = _editable(tester).undoController;
    controller.selection = const TextSelection.collapsed(offset: 3);
    expect(file.readAsStringSync(), isEmpty);
    await _tab(tester, '人物');
    expect(file.readAsStringSync(), '夜明けの庭。');
    expect(find.text('人物一覧'), findsOneWidget);
    await _tab(tester, '資料');
    await _tab(tester, '原稿');
    expect(find.text('作品ビュー'), findsOneWidget);
    await _tab(tester, '執筆');
    expect(_editable(tester).controller, same(controller));
    expect(_editable(tester).undoController, same(undoController));
    expect(controller.text, '夜明けの庭。');
    expect(controller.selection.extentOffset, 3);
    await tester.showKeyboard(find.byType(TextField));
    undoController!.undo();
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    undoController.redo();
    await tester.pumpAndSettle();
    expect(controller.text, '夜明けの庭。');
  });

  testWidgets('ソフトウェアキーボードが表示される間だけ下部ナビを隠す', (tester) async {
    _viewport(tester, const Size(390, 844));
    final library = _library();
    final project = library.createProject('キーボード検証');
    final file = library.createDraft(project, '序章.md');
    final prefs = AppPreferencesController(library);
    addTearDown(prefs.dispose);
    prefs.setNavLabelVisibility(NavLabelVisibility.iconOnly);
    await tester.pumpWidget(
      MaterialApp(
        home: ProjectWorkspacePage(
          library: library,
          project: project,
          preferencesController: prefs,
          initialDraft: file,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).labelBehavior,
      NavigationDestinationLabelBehavior.alwaysHide,
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('集中モードを切り替えても日本語 IME の変換範囲とカーソルを保持する', (tester) async {
    _viewport(tester, const Size(390, 844));
    final library = _library();
    final project = library.createProject('変換検証');
    final file = library.createDraft(project, '序章.md');
    final prefs = AppPreferencesController(library);
    addTearDown(prefs.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ProjectWorkspacePage(
          library: library,
          project: project,
          preferencesController: prefs,
          initialDraft: file,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    const composing = TextEditingValue(
      text: 'あさぎり',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 4),
    );
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump();
    await _tab(tester, '人物');
    expect(find.text('入力を確定してから切り替えてください。'), findsOneWidget);
    expect(_editable(tester).controller.value, composing);

    final handle = tester.widget<DraftEditor>(find.byType(DraftEditor)).handle!;
    handle.setFocusMode(true);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(_editable(tester).controller.value, composing);
    expect(file.readAsStringSync(), isEmpty);
    await tester.tap(find.byTooltip('集中モードを解除'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(_editable(tester).controller.value, composing);
  });

  testWidgets('改名と移動にグラフのリンクが追従し、同期と削除を原稿バッファに反映する', (tester) async {
    final library = _library();
    final project = library.createProject('同期検証');
    final folder = library.createFolder(project, '原稿');
    final file = library.createDraft(folder, '序章.md')
      ..writeAsStringSync('同期前の本文');
    const repository = GraphRepository();
    final graphs = [
      repository.createGraph(project, '第一部'),
      repository.createGraph(project, '第二部'),
    ];
    for (final graph in graphs) {
      repository.saveGraph(
        project,
        graph.copyWith(
          nodes: const [
            GraphNode(id: 'n_resume01', label: '序章', linkedPath: '原稿/序章.md'),
          ],
        ),
      );
    }
    final prefs = AppPreferencesController(library);
    final session = WorkspaceSession(
      library: library,
      project: project,
      preferences: prefs,
    );
    addTearDown(prefs.dispose);
    addTearDown(session.dispose);
    expect(session.openDraft(file, initialCursorOffset: 3), isTrue);
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '序章.md',
          draft: session.activeDraft!,
          save: session.saveActiveDraft,
          initialCursorOffset: session.cursorOffset,
          handle: session.editorHandle,
          onSessionPositionChanged: session.updatePosition,
        ),
      ),
    );
    final renamed = library.rename(folder, '初稿') as Directory;
    session.handleEntityRenamedOrMoved(folder, renamed, isDirectory: true);
    final movedFile =
        library.move(File(p.join(renamed.path, '序章.md')), project) as File;
    session.handleEntityRenamedOrMoved(
      File(p.join(renamed.path, '序章.md')),
      movedFile,
      isDirectory: false,
    );
    expect(session.activeFile!.path, movedFile.path);
    expect(prefs.preferences.lastOpenedDraft!.relativeFilePath, '序章.md');
    for (final graph in graphs) {
      expect(
        repository.loadGraph(project, graph.id).nodes.single.linkedPath,
        '序章.md',
      );
    }
    movedFile.writeAsStringSync('同期後の本文');
    session.reloadAfterFastForward();
    await tester.pump();
    expect(_editable(tester).controller.text, '同期後の本文');
    expect(_editable(tester).controller.selection.extentOffset, 3);
    library.trash(movedFile);
    session.handleEntityTrashed(movedFile, isDirectory: false);
    expect(session.activeFile, isNull);
    expect(prefs.preferences.lastOpenedDraft, isNull);
    final removedBySync = library.createDraft(project, '外部削除.md');
    expect(session.openDraft(removedBySync), isTrue);
    removedBySync.deleteSync();
    session.reloadAfterFastForward();
    expect(session.activeFile, isNull);
    expect(prefs.preferences.lastOpenedDraft, isNull);
  });

  testWidgets('履歴と同期に実際の更新ファイル容量を表示する', (tester) async {
    final library = _library();
    final project = library.createProject('容量検証');
    library
        .createDraft(project, '序章.md')
        .writeAsBytesSync(List.filled(1024, 65));
    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'branch': 'refs/heads/master',
        'head': 'base',
        'tree': 'reviewed-tree',
        'changes': [
          {'kind': 'modified', 'path': '序章.md'},
        ],
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: GitHistoryPage(library: library, project: project),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('更新ファイル容量: 1.0 KB'), findsOneWidget);
  });

  for (final width in [390.0, 844.0]) {
    testWidgets('幅 $width の執筆画面から閲覧用の相関図を開ける', (tester) async {
      _viewport(tester, Size(width, width < 600 ? 844 : 390));
      final library = _library();
      final project = library.createProject('参照用作品');
      final file = library.createDraft(project, '序章.md');
      const GraphRepository().createGraph(project, '参照用相関図');
      final prefs = AppPreferencesController(library);
      addTearDown(prefs.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ProjectWorkspacePage(
            library: library,
            project: project,
            preferencesController: prefs,
            initialDraft: file,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(DraftEditor),
          matching: find.byTooltip('資料'),
        ),
      );
      await tester.pumpAndSettle();
      final browser = find.byType(ReferenceBrowser);
      expect(
        tester.widget<ReferenceBrowser>(browser).isSidePanel,
        width >= 600,
      );
      await tester.tap(
        find.descendant(of: browser, matching: find.text('相関図')),
      );
      await tester.pumpAndSettle();
      final graph = tester.widget<RelationshipGraphView>(
        find.descendant(
          of: browser,
          matching: find.byType(RelationshipGraphView),
        ),
      );
      expect(graph.readOnly, isTrue);
      expect(graph.compact, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, scale) in [
    (const Size(320, 568), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(844, 390), 1.0),
    (const Size(1024, 768), 1.0),
    (const Size(320, 568), 1.8),
  ]) {
    testWidgets('${size.width}×${size.height}、文字倍率 $scale の全タブが収まる', (
      tester,
    ) async {
      _viewport(tester, size);
      final library = _library();
      final project = library.createProject('レスポンシブ確認用の長い作品タイトル');
      final file = library.createDraft(project, '作品タイトルと同様に長い原稿のタイトル.md');
      final prefs = AppPreferencesController(library);
      addTearDown(prefs.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ProjectWorkspacePage(
            library: library,
            project: project,
            preferencesController: prefs,
            initialDraft: file,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byType(size.width < 600 ? NavigationBar : NavigationRail),
        findsOneWidget,
      );
      for (final tab in ['人物', '資料', '原稿', '執筆']) {
        await _tab(tester, tab);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
