import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novellog/graph/graph_editor_controller.dart';
import 'package:novellog/graph/graph_repository.dart';
import 'package:novellog/graph/relationship_graph_models.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/ui/characters_tab_page.dart';
import 'package:novellog/ui/graph/relationship_graph_view.dart';

({LocalLibrary library, Directory project}) _fixture() {
  final root = Directory.systemTemp.createTempSync('novellog-graph-widget-');
  addTearDown(() => root.deleteSync(recursive: true));
  final library = LocalLibrary(root);
  return (library: library, project: library.createProject('架空の物語'));
}

Finder _graphCanvas() => find.byWidgetPredicate(
  (widget) =>
      widget is CustomPaint && widget.painter is RelationshipGraphPainter,
);

Future<void> _tapNode(
  WidgetTester tester,
  GraphEditorController controller,
  String id,
) async {
  final canvas = _graphCanvas();
  final widget = tester.widget<CustomPaint>(canvas);
  final painter = widget.painter! as RelationshipGraphPainter;
  final position = controller.layout.positions[id]!;
  final box = tester.renderObject<RenderBox>(canvas);
  await tester.tapAt(
    box.localToGlobal(painter.canvasOrigin + Offset(position.x, position.y)),
  );
  await tester.pumpAndSettle();
}

void main() {
  const repository = GraphRepository();

  testWidgets('空状態から白紙の相関図を作成し、閲覧と編集を切り替える', (tester) async {
    final (:library, :project) = _fixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelationshipGraphView(library: library, project: project),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.listGraphs(project), isEmpty);
    expect(find.text('関係性・世界観相関図を作成'), findsOneWidget);
    await tester.tap(find.text('白紙の相関図を作成'));
    await tester.pumpAndSettle();
    expect(repository.listGraphs(project).single.nodes, isEmpty);
    final toggle = find.widgetWithText(FilterChip, '✎ 編集');
    expect(tester.widget<FilterChip>(toggle).selected, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(toggle).selected, isFalse);
    expect(find.text('＋ノード追加'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('＋ノード追加'), findsOneWidget);
  });

  testWidgets('既存の登場人物を資料リンク付きで取り込み、人物一覧と相関図を切り替える', (tester) async {
    final (:library, :project) = _fixture();
    final folder = library.createFolder(project, '登場人物');
    library.createDraft(folder, '朝霧 蓮.md').writeAsStringSync('# 朝霧 蓮\n架空の旅人。');
    await tester.pumpWidget(
      MaterialApp(
        home: CharactersTabPage(library: library, project: project),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('既存の登場人物から作成'));
    await tester.pumpAndSettle();
    final node = repository.listGraphs(project).single.nodes.single;
    expect(node.label, '朝霧 蓮');
    expect(node.linkedPath, '登場人物/朝霧 蓮.md');
    expect(_graphCanvas(), findsOneWidget);

    await tester.tap(find.text('人物一覧'));
    await tester.pumpAndSettle();
    expect(find.text('朝霧 蓮'), findsOneWidget);
    expect(_graphCanvas().hitTestable(), findsNothing);
    await tester.tap(find.text('相関図'));
    await tester.pumpAndSettle();
    expect(_graphCanvas(), findsOneWidget);
  });

  testWidgets('ノード追加、2 タップ接続、Undo/Redo と 1 ホップ絞り込みが動く', (tester) async {
    final (:library, :project) = _fixture();
    const first = GraphNode(id: 'n_first001', label: '旅人');
    const second = GraphNode(id: 'n_second01', label: '案内人');
    final graph = repository
        .createGraph(project, '世界観')
        .copyWith(nodes: [first, second]);
    final layout = GraphLayout(
      graphId: graph.id,
      positions: const {
        'n_first001': GraphNodePosition(x: -160, y: -80),
        'n_second01': GraphNodePosition(x: 160, y: -80),
      },
    );
    repository.saveGraph(project, graph);
    repository.saveLayout(project, layout);
    final controller = GraphEditorController(
      project: project,
      repository: repository,
      initialGraph: graph,
      initialLayout: layout,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelationshipGraphView(
            library: library,
            project: project,
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('✎ 編集'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('＋ノード追加'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '名前・見出し'), '時計塔');
    final add = find.text('追加する');
    final sheetScroll = find
        .descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(add, 200, scrollable: sheetScroll);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(controller.graph.nodes.map((node) => node.label), contains('時計塔'));
    controller.clearSelection();
    await tester.pumpAndSettle();

    await tester.tap(find.text('🔗相手と接続'));
    await tester.pumpAndSettle();
    await _tapNode(tester, controller, first.id);
    expect(controller.connectingFromNodeId, first.id);
    await _tapNode(tester, controller, second.id);
    expect(controller.graph.edges, hasLength(1));
    final cancel = find.text('キャンセル');
    await tester.scrollUntilVisible(cancel, 200, scrollable: sheetScroll);
    expect(find.text('更新する'), findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('元に戻す'));
    await tester.pumpAndSettle();
    expect(controller.graph.edges, isEmpty);
    await tester.tap(find.byTooltip('やり直す'));
    await tester.pumpAndSettle();
    expect(controller.graph.edges, hasLength(1));
    await _tapNode(tester, controller, first.id);
    await tester.tap(find.text('1ホップ絞込'));
    await tester.pumpAndSettle();
    expect(
      controller.visibleNodes.map((node) => node.id),
      unorderedEquals([first.id, second.id]),
    );
    expect(find.text('1ホップ絞込 ON'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });
}
