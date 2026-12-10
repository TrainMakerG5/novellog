import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/analytics/character_graph.dart';
import 'package:novellog/graph/graph_editor_controller.dart';
import 'package:novellog/graph/graph_layout_engine.dart';
import 'package:novellog/graph/graph_repository.dart';
import 'package:novellog/graph/relationship_graph_models.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory project;
  const repository = GraphRepository();

  setUp(() {
    temp = Directory.systemTemp.createTempSync('novellog-graph-test-');
    project = Directory(p.join(temp.path, '星読みの庭'))..createSync();
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  File graphFile(String graphId) =>
      File(p.join(project.path, '.novellog', 'graphs', '$graphId.graph.json'));

  File layoutFile(String graphId) =>
      File(p.join(project.path, '.novellog', 'graphs', '$graphId.layout.json'));

  test('未使用作品で一覧・レイアウト読込を行っても .novellog フォルダを生成しません', () {
    expect(repository.listGraphs(project), isEmpty);
    final emptyLayout = repository.loadLayout(project, 'g_missing1');
    expect(emptyLayout.graphId, 'g_missing1');
    expect(emptyLayout.positions, isEmpty);
    expect(
      repository.updateLinkedPathsOnMove(
        project,
        '登場人物/朝霧蓮.md',
        '登場人物/朝霧_蓮.md',
      ),
      0,
    );
    expect(
      () => repository.loadGraph(project, 'g_missing1'),
      throwsA(isA<GraphRepositoryException>()),
    );
    expect(Directory(p.join(project.path, '.novellog')).existsSync(), isFalse);
  });

  test('Base36 ID 生成と正規化 JSON（ID 昇順・2 スペース・末尾改行・0.5 座標丸め）を検証します', () {
    final nodeId = GraphIds.generateNodeId();
    final edgeId = GraphIds.generateEdgeId();
    final graphId = GraphIds.generateGraphId();
    final typeId = GraphIds.generateCustomTypeId();

    expect(nodeId, matches(RegExp(r'^n_[0-9a-z]{8}$')));
    expect(edgeId, matches(RegExp(r'^e_[0-9a-z]{8}$')));
    expect(graphId, matches(RegExp(r'^g_[0-9a-z]{8}$')));
    expect(typeId, matches(RegExp(r'^t_[0-9a-z]{8}$')));

    final graph = RelationshipGraph(
      id: 'g_main0001',
      title: 'メイン相関図',
      customTypes: const [
        CustomNodeTypeDefinition(id: 't_zzzz0001', label: '契約'),
        CustomNodeTypeDefinition(id: 't_aaaa0002', label: '家系'),
      ],
      nodes: const [
        GraphNode(
          id: 'n_zzzz0001',
          type: GraphNodeType.organization,
          label: '古書組合',
          shape: GraphNodeShape.hexagon,
          color: 'forest',
        ),
        GraphNode(
          id: 'n_aaaa0002',
          type: GraphNodeType.character,
          label: '朝霧 蓮',
          linkedPath: '登場人物/朝霧蓮.md',
          shape: GraphNodeShape.circle,
          color: 'indigo',
        ),
      ],
      edges: const [
        GraphEdge(
          id: 'e_zzzz0001',
          source: 'n_aaaa0002',
          target: 'n_zzzz0001',
          direction: GraphEdgeDirection.forward,
          label: '所属',
          lineStyle: GraphEdgeLineStyle.dashed,
        ),
        GraphEdge(
          id: 'e_aaaa0002',
          source: 'n_zzzz0001',
          target: 'n_aaaa0002',
          direction: GraphEdgeDirection.bidirectional,
          label: '依頼',
          reverseLabel: '受諾',
        ),
      ],
    );

    final layout = GraphLayout(
      graphId: 'g_main0001',
      positions: const {
        'n_zzzz0001': GraphNodePosition(x: 10.26, y: -0.1, pinned: true),
        'n_aaaa0002': GraphNodePosition(x: -12.74, y: 10.24, pinned: false),
      },
    );

    repository.saveGraph(project, graph);
    repository.saveLayout(project, layout);

    final graphRaw = graphFile('g_main0001').readAsStringSync();
    final layoutRaw = layoutFile('g_main0001').readAsStringSync();

    expect(graphRaw.endsWith('\n'), isTrue);
    expect(graphRaw.contains('\r\n'), isFalse);
    expect(graphRaw.contains('\n  "id": "g_main0001"'), isTrue);
    expect(
      graphRaw.indexOf('"t_aaaa0002"') < graphRaw.indexOf('"t_zzzz0001"'),
      isTrue,
    );
    expect(
      graphRaw.indexOf('"n_aaaa0002"') < graphRaw.indexOf('"n_zzzz0001"'),
      isTrue,
    );
    expect(
      graphRaw.indexOf('"e_aaaa0002"') < graphRaw.indexOf('"e_zzzz0001"'),
      isTrue,
    );

    expect(layoutRaw.endsWith('\n'), isTrue);
    expect(
      layoutRaw.indexOf('"n_aaaa0002"') < layoutRaw.indexOf('"n_zzzz0001"'),
      isTrue,
    );
    expect(layoutRaw.contains('-0.0'), isFalse);

    final decodedLayout = jsonDecode(layoutRaw) as Map<String, dynamic>;
    final posMap = decodedLayout['positions'] as Map<String, dynamic>;
    expect(posMap['n_aaaa0002'], {'x': -12.5, 'y': 10.0, 'pinned': false});
    expect(posMap['n_zzzz0001'], {'x': 10.5, 'y': 0.0, 'pinned': true});
  });

  test('将来の states などの未知 JSON キーを保存・再読込で非破壊に保持します', () {
    final rawGraph = {
      'schemaVersion': 1,
      'id': 'g_future01',
      'title': '時系列対応テスト',
      'timelineMode': 'chapter',
      'customTypes': [
        {
          'id': 't_custom01',
          'label': '星霊',
          'shape': 'diamond',
          'defaultColor': 'teal',
          'badgeStyle': 'outline',
        },
      ],
      'nodes': [
        {
          'id': 'n_alpha001',
          'type': 'character',
          'label': '朝霧 蓮',
          'shape': 'circle',
          'color': 'indigo',
          'states': [
            {'chapter': '序章', 'subtitle': '見習い'},
            {'chapter': '終章', 'subtitle': '星読み'},
          ],
        },
      ],
      'edges': [
        {
          'id': 'e_rel00001',
          'source': 'n_alpha001',
          'target': 'n_alpha001',
          'direction': 'forward',
          'label': '自己対話',
          'states': [
            {'chapter': '第2章', 'label': '葛藤'},
          ],
        },
      ],
    };
    final rawLayout = {
      'schemaVersion': 1,
      'graphId': 'g_future01',
      'viewportHint': {'zoom': 1.25},
      'positions': {
        'n_alpha001': {'x': 24.0, 'y': -18.5, 'pinned': true},
      },
    };

    Directory(
      p.join(project.path, '.novellog', 'graphs'),
    ).createSync(recursive: true);
    graphFile('g_future01').writeAsStringSync('${jsonEncode(rawGraph)}\n');
    layoutFile('g_future01').writeAsStringSync('${jsonEncode(rawLayout)}\n');

    final loadedGraph = repository.loadGraph(project, 'g_future01');
    final loadedLayout = repository.loadLayout(project, 'g_future01');

    expect(loadedGraph.extra['timelineMode'], 'chapter');
    expect(loadedGraph.customTypes.single.extra['badgeStyle'], 'outline');
    expect(loadedGraph.nodes.single.extra['states'], hasLength(2));
    expect(loadedGraph.edges.single.extra['states'], hasLength(1));
    expect(loadedLayout.extra['viewportHint'], {'zoom': 1.25});

    repository.saveGraph(project, loadedGraph.copyWith(title: '更新後タイトル'));
    repository.saveLayout(project, loadedLayout);

    final reloadedJson =
        jsonDecode(graphFile('g_future01').readAsStringSync())
            as Map<String, dynamic>;
    expect(reloadedJson['title'], '更新後タイトル');
    expect(reloadedJson['timelineMode'], 'chapter');
    expect((reloadedJson['nodes'] as List).single['states'], [
      {'chapter': '序章', 'subtitle': '見習い'},
      {'chapter': '終章', 'subtitle': '星読み'},
    ]);
    expect((reloadedJson['edges'] as List).single['states'], [
      {'chapter': '第2章', 'label': '葛藤'},
    ]);
    final reloadedLayoutJson =
        jsonDecode(layoutFile('g_future01').readAsStringSync())
            as Map<String, dynamic>;
    expect(reloadedLayoutJson['viewportHint'], {'zoom': 1.25});
  });

  test('破損した JSON ファイルを読み込んでも例外を投げ、ファイルを上書きしません', () {
    final dir = Directory(p.join(project.path, '.novellog', 'graphs'))
      ..createSync(recursive: true);
    expect(dir.existsSync(), isTrue);

    final brokenGraph = graphFile('g_broken01')
      ..writeAsStringSync('{ broken json !!!');
    final brokenLayout = layoutFile('g_broken01')
      ..writeAsStringSync('{"schemaVersion": 99, "graphId": "g_broken01"}');

    final graphBytesBefore = brokenGraph.readAsBytesSync();
    final layoutBytesBefore = brokenLayout.readAsBytesSync();

    expect(
      () => repository.loadGraph(project, 'g_broken01'),
      throwsA(isA<GraphRepositoryException>()),
    );
    expect(
      () => repository.listGraphs(project),
      throwsA(isA<GraphRepositoryException>()),
    );
    expect(
      () => repository.loadLayout(project, 'g_broken01'),
      throwsA(isA<GraphRepositoryException>()),
    );
    expect(
      () => repository.updateLinkedPathsOnMove(project, 'a.md', 'b.md'),
      throwsA(isA<GraphRepositoryException>()),
    );

    expect(brokenGraph.readAsBytesSync(), graphBytesBefore);
    expect(brokenLayout.readAsBytesSync(), layoutBytesBefore);
  });

  test('パス逸脱や不正な ID・シンボリックリンクを拒否します', () {
    for (final invalidId in [
      '',
      '.',
      '..',
      '../evil',
      'a/b',
      'bad.id',
      'a b',
    ]) {
      expect(
        () => repository.loadGraph(project, invalidId),
        throwsA(isA<GraphRepositoryException>()),
        reason: invalidId,
      );
      expect(
        () => repository.loadLayout(project, invalidId),
        throwsA(isA<GraphRepositoryException>()),
        reason: invalidId,
      );
      expect(
        () => repository.saveGraph(
          project,
          RelationshipGraph(id: invalidId, title: 'テスト'),
        ),
        throwsA(isA<GraphRepositoryException>()),
        reason: invalidId,
      );
    }

    final escapedProject = Directory(p.join(project.path, '..', 'escape'));
    expect(
      () => repository.listGraphs(escapedProject),
      throwsA(isA<GraphRepositoryException>()),
    );

    for (final invalidPath in ['', '../secret.md', '/abs.md', r'a\b.md']) {
      expect(
        () => repository.updateLinkedPathsOnMove(project, invalidPath, 'ok.md'),
        throwsA(isA<GraphRepositoryException>()),
        reason: invalidPath,
      );
    }

    final outsideFile = File(p.join(temp.path, 'outside.graph.json'))
      ..writeAsStringSync(
        const RelationshipGraph(
          id: 'g_symlink1',
          title: '外部ファイル',
        ).toCanonicalJsonString(),
      );
    Directory(
      p.join(project.path, '.novellog', 'graphs'),
    ).createSync(recursive: true);
    final link = Link(graphFile('g_symlink1').path);
    if (!_createLink(link, outsideFile.path)) return;

    expect(
      () => repository.loadGraph(project, 'g_symlink1'),
      throwsA(isA<GraphRepositoryException>()),
    );
    expect(
      () => repository.saveGraph(
        project,
        const RelationshipGraph(id: 'g_symlink1', title: '上書き試行'),
      ),
      throwsA(isA<GraphRepositoryException>()),
    );
    expect(outsideFile.readAsStringSync().contains('外部ファイル'), isTrue);
  });

  test('資料ファイル・フォルダの改名移動時に全相関図の linkedPath を自動追従させます', () {
    final g1 = repository.createGraph(project, '相関図A');
    final g2 = repository.createGraph(project, '相関図B');

    repository.saveGraph(
      project,
      g1.copyWith(
        nodes: const [
          GraphNode(id: 'n_char0001', label: '朝霧 蓮', linkedPath: '登場人物/朝霧蓮.md'),
          GraphNode(
            id: 'n_org00001',
            type: GraphNodeType.organization,
            label: '古書組合',
            linkedPath: '設定資料/組織/古書組合.md',
          ),
          GraphNode(
            id: 'n_org00002',
            type: GraphNodeType.organization,
            label: '組織外資料',
            linkedPath: '設定資料/組織外/メモ.md',
          ),
        ],
      ),
    );
    repository.saveGraph(
      project,
      g2.copyWith(
        nodes: const [
          GraphNode(
            id: 'n_char0002',
            label: '朝霧 蓮（別図）',
            linkedPath: '登場人物/朝霧蓮.md',
          ),
          GraphNode(id: 'n_free0001', label: '独立ノード'),
        ],
      ),
    );

    final fileUpdates = repository.updateLinkedPathsOnMove(
      project,
      '登場人物/朝霧蓮.md',
      '登場人物/朝霧_蓮.md',
    );
    expect(fileUpdates, 2);

    final dirUpdates = repository.updateLinkedPathsOnMove(
      project,
      '設定資料/組織',
      '設定資料/派閥',
      isDirectory: true,
    );
    expect(dirUpdates, 1);

    final reloaded1 = repository.loadGraph(project, g1.id);
    final reloaded2 = repository.loadGraph(project, g2.id);

    expect(reloaded1.findNode('n_char0001')?.linkedPath, '登場人物/朝霧_蓮.md');
    expect(reloaded1.findNode('n_org00001')?.linkedPath, '設定資料/派閥/古書組合.md');
    expect(reloaded1.findNode('n_org00002')?.linkedPath, '設定資料/組織外/メモ.md');
    expect(reloaded2.findNode('n_char0002')?.linkedPath, '登場人物/朝霧_蓮.md');
    expect(reloaded2.findNode('n_free0001')?.linkedPath, isNull);
  });

  test('作成・複製・削除および旧 CharacterGraphData からの取り込みが動作します', () {
    final created = repository.createGraph(project, '第1部相関図');
    repository.saveGraph(
      project,
      created.copyWith(
        nodes: const [GraphNode(id: 'n_one00001', label: '水無瀬 葵')],
      ),
    );
    repository.saveLayout(
      project,
      GraphLayout(
        graphId: created.id,
        positions: const {'n_one00001': GraphNodePosition(x: 40, y: -20)},
      ),
    );

    final duplicated = repository.duplicateGraph(project, created.id, '第2部相関図');
    expect(duplicated.id, isNot(created.id));
    expect(duplicated.title, '第2部相関図');
    expect(duplicated.nodes.single.label, '水無瀬 葵');
    expect(
      repository.loadLayout(project, duplicated.id).positions['n_one00001'],
      const GraphNodePosition(x: 40, y: -20),
    );

    repository.deleteGraph(project, created.id);
    expect(graphFile(created.id).existsSync(), isFalse);
    expect(layoutFile(created.id).existsSync(), isFalse);
    expect(repository.listGraphs(project).map((g) => g.id), [duplicated.id]);

    final legacy = CharacterGraphData(
      hasCharactersDirectory: true,
      charactersDirectoryPath: '登場人物',
      nodes: [
        PositionedCharacterNode(
          character: CharacterProfile(
            id: 'ren.md',
            file: File(p.join(project.path, '登場人物', 'ren.md')),
            relativePath: '登場人物/ren.md',
            name: '朝霧 蓮',
            aliases: const ['蓮'],
            summary: '古書店主',
          ),
          mentionCount: 5,
          appearingFiles: const [],
          x: 0.25,
          y: 0.75,
        ),
        PositionedCharacterNode(
          character: CharacterProfile(
            id: 'aoi.md',
            file: File(p.join(project.path, '登場人物', 'aoi.md')),
            relativePath: '登場人物/aoi.md',
            name: '水無瀬 葵',
          ),
          mentionCount: 3,
          appearingFiles: const [],
          x: 0.75,
          y: 0.25,
        ),
      ],
      edges: const [
        CharacterGraphEdge(
          source: 'ren.md',
          target: 'aoi.md',
          label: '共同開発',
          directed: true,
          strength: 0.8,
          customRelationId: 'rel-1',
        ),
      ],
      customRelations: const [],
      scannedManuscriptCount: 1,
      skippedFileCount: 0,
    );

    final imported = repository.createFromLegacyCharacterGraph(
      project,
      legacy,
      title: '取り込み相関図',
    );
    expect(imported.title, '取り込み相関図');
    expect(imported.nodes.length, 2);
    expect(imported.edges.single.label, '共同開発');
    expect(imported.edges.single.direction, GraphEdgeDirection.forward);
    final importedLayout = repository.loadLayout(project, imported.id);
    expect(importedLayout.positions.length, 2);
  });

  test('自動レイアウトは決定的で、pinned ノードを移動せず重なりを解消します', () {
    const nodeIds = ['n_c', 'n_a', 'n_b', 'n_d'];
    const edges = [
      (source: 'n_a', target: 'n_b'),
      (source: 'n_a', target: 'n_c'),
      (source: 'n_b', target: 'n_d'),
    ];
    const existing = {
      'n_a': GraphNodePosition(x: -120.0, y: 80.0, pinned: true),
    };

    final force1 = GraphLayoutEngine.computeForceDirected(
      nodeIds: nodeIds,
      edges: edges,
      existing: existing,
    );
    final force2 = GraphLayoutEngine.computeForceDirected(
      nodeIds: nodeIds.reversed.toList(),
      edges: edges.reversed.toList(),
      existing: existing,
    );

    expect(force1, force2);
    expect(
      force1['n_a'],
      const GraphNodePosition(x: -120.0, y: 80.0, pinned: true),
    );
    for (var i = 0; i < nodeIds.length; i++) {
      for (var j = i + 1; j < nodeIds.length; j++) {
        final p1 = force1[nodeIds[i]]!;
        final p2 = force1[nodeIds[j]]!;
        final dx = p1.x - p2.x;
        final dy = p1.y - p2.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        expect(dist, greaterThanOrEqualTo(108.0));
      }
    }

    final radial1 = GraphLayoutEngine.computeRadial(
      nodeIds: ['n_center', 'n_hop1a', 'n_hop1b', 'n_hop2', 'n_pinned'],
      edges: const [
        (source: 'n_center', target: 'n_hop1a'),
        (source: 'n_center', target: 'n_hop1b'),
        (source: 'n_hop1a', target: 'n_hop2'),
        (source: 'n_center', target: 'n_pinned'),
      ],
      centerNodeId: 'n_center',
      existing: const {
        'n_pinned': GraphNodePosition(x: 420.0, y: -30.0, pinned: true),
      },
      radiusStep: 170,
    );
    final radial2 = GraphLayoutEngine.computeRadial(
      nodeIds: ['n_pinned', 'n_hop2', 'n_hop1b', 'n_hop1a', 'n_center'],
      edges: const [
        (source: 'n_center', target: 'n_hop1a'),
        (source: 'n_center', target: 'n_hop1b'),
        (source: 'n_hop1a', target: 'n_hop2'),
        (source: 'n_center', target: 'n_pinned'),
      ],
      centerNodeId: 'n_center',
      existing: const {
        'n_pinned': GraphNodePosition(x: 420.0, y: -30.0, pinned: true),
      },
      radiusStep: 170,
    );

    expect(radial1, radial2);
    expect(radial1['n_center'], const GraphNodePosition(x: 0.0, y: 0.0));
    expect(
      radial1['n_pinned'],
      const GraphNodePosition(x: 420.0, y: -30.0, pinned: true),
    );
    expect(
      math.sqrt(
        radial1['n_hop1a']!.x * radial1['n_hop1a']!.x +
            radial1['n_hop1a']!.y * radial1['n_hop1a']!.y,
      ),
      closeTo(170.0, 1.0),
    );
    expect(
      math.sqrt(
        radial1['n_hop2']!.x * radial1['n_hop2']!.x +
            radial1['n_hop2']!.y * radial1['n_hop2']!.y,
      ),
      closeTo(340.0, 1.0),
    );
  });

  test(
    'GraphEditorController は Undo/Redo・2 タップ接続・1 ホップ絞込・自動保存・エラー保護を正しく扱います',
    () {
      final initial = repository.createGraph(project, '制御テスト');
      final controller = GraphEditorController(
        project: project,
        repository: repository,
        initialGraph: initial,
        initialLayout: repository.loadLayout(project, initial.id),
        autoSaveDelay: const Duration(milliseconds: 50),
      );
      addTearDown(controller.dispose);

      expect(controller.isEditMode, isFalse);
      controller.setEditMode(true);
      expect(controller.isEditMode, isTrue);

      final ren = controller.addNode(
        label: '朝霧 蓮',
        type: GraphNodeType.character,
        color: 'indigo',
        x: 0,
        y: 0,
      );
      final aoi = controller.addNode(
        label: '水無瀬 葵',
        type: GraphNodeType.character,
        color: 'teal',
        x: 150,
        y: 0,
      );
      final guild = controller.addNode(
        label: '古書組合',
        type: GraphNodeType.organization,
        color: 'forest',
        x: 300,
        y: 0,
      );

      // 2 タップ接続（自己接続は拒否）
      controller.startConnection(ren.id);
      expect(controller.connectingFromNodeId, ren.id);
      expect(controller.completeConnection(ren.id), isNull);
      controller.startConnection(ren.id);
      final edge1 = controller.completeConnection(
        aoi.id,
        direction: GraphEdgeDirection.bidirectional,
        label: '共同開発',
      );
      expect(edge1, isNotNull);
      expect(controller.connectingFromNodeId, isNull);

      final edge2 = controller.addEdge(
        source: aoi.id,
        target: guild.id,
        direction: GraphEdgeDirection.forward,
        label: '所属',
      );
      expect(edge2, isNotNull);

      // 1 ホップ絞り込み
      controller.setEgoFocusNode(ren.id);
      expect(controller.visibleNodes.map((n) => n.id).toSet(), {
        ren.id,
        aoi.id,
      });
      expect(controller.visibleEdges.map((e) => e.id).toSet(), {edge1!.id});

      // 種別・カラーフィルタ・検索
      controller.setEgoFocusNode(null);
      controller.toggleTypeFilter(GraphNodeType.organization);
      expect(controller.visibleNodes.map((n) => n.id), [guild.id]);
      controller.clearFilters();
      controller.setSearchQuery('朝霧');
      expect(controller.searchMatchedNodes.map((n) => n.id), [ren.id]);
      controller.clearFilters();

      // ドラッグは 1 つの Undo ステップにまとまります。
      final undoBeforeDrag = controller.undoCount;
      controller.beginNodeDrag(ren.id);
      controller.updateNodeDrag(ren.id, 10, 10);
      controller.updateNodeDrag(ren.id, 25, 30);
      controller.endNodeDrag();
      expect(controller.undoCount, undoBeforeDrag + 1);
      expect(
        controller.layout.positions[ren.id],
        const GraphNodePosition(x: 25, y: 30),
      );

      expect(controller.undo(), isTrue);
      expect(
        controller.layout.positions[ren.id],
        const GraphNodePosition(x: 0, y: 0),
      );
      expect(controller.redo(), isTrue);
      expect(
        controller.layout.positions[ren.id],
        const GraphNodePosition(x: 25, y: 30),
      );

      // 50 段上限の確認
      for (var i = 0; i < 60; i++) {
        controller.moveNode(ren.id, i.toDouble(), 0);
      }
      expect(controller.undoCount, GraphEditorController.maxHistoryEntries);

      // 閲覧モードへ戻すと 2 タップ接続が解除されます。
      controller.startConnection(ren.id);
      controller.setEditMode(false);
      expect(controller.connectingFromNodeId, isNull);

      // 即時保存
      expect(controller.flush(), isTrue);
      expect(controller.hasUnsavedChanges, isFalse);
      expect(controller.hasSaveError, isFalse);
      expect(repository.loadGraph(project, initial.id).nodes.length, 3);

      // 保存先を破損させて保存失敗が安全に記録されることを確認します。
      project.deleteSync(recursive: true);
      controller.moveNode(ren.id, 99, 99);
      expect(controller.flush(), isFalse);
      expect(controller.hasSaveError, isTrue);
      expect(controller.saveErrorMessage, isNotEmpty);
    },
  );

  test(
    'GraphEditorController は addNode / completeConnection で単一通知し、派生ビューキャッシュとフラッシュ契約を守る',
    () {
      final initial = repository.createGraph(project, '最適化テスト');
      final controller = GraphEditorController(
        project: project,
        repository: repository,
        initialGraph: initial,
        initialLayout: repository.loadLayout(project, initial.id),
        autoSaveDelay: const Duration(seconds: 30),
      );
      addTearDown(() {
        controller.discardPendingChanges();
        controller.dispose();
      });

      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      final n1 = controller.addNode(label: '朝霧 蓮', x: 0, y: 0);
      expect(notifyCount, 1);
      expect(controller.selectedNodeId, n1.id);

      final n2 = controller.addNode(label: '水無瀬 葵', x: 100, y: 0);
      expect(notifyCount, 2);

      controller.startConnection(n1.id);
      notifyCount = 0;
      final edge = controller.completeConnection(n2.id, label: '友人');
      expect(edge, isNotNull);
      expect(notifyCount, 1);
      expect(controller.selectedEdgeId, edge!.id);
      expect(controller.connectingFromNodeId, isNull);

      // 同一状態では visibleNodes / visibleEdges / searchMatchedNodes がキャッシュ参照を返します。
      controller.setSearchQuery('朝霧');
      final vNodes1 = controller.visibleNodes;
      final vNodes2 = controller.visibleNodes;
      final vEdges1 = controller.visibleEdges;
      final vEdges2 = controller.visibleEdges;
      final matched1 = controller.searchMatchedNodes;
      final matched2 = controller.searchMatchedNodes;
      expect(identical(vNodes1, vNodes2), isTrue);
      expect(identical(vEdges1, vEdges2), isTrue);
      expect(identical(matched1, matched2), isTrue);
      expect(matched1.map((n) => n.id), [n1.id]);

      // 検索語のみ変更した場合は visibleNodes キャッシュを保ちつつ searchMatchedNodes を更新します。
      controller.setSearchQuery('水無瀬');
      expect(identical(vNodes1, controller.visibleNodes), isTrue);
      expect(controller.searchMatchedNodes.map((n) => n.id), [n2.id]);

      // 未フラッシュタイマーが残ったままの replaceActiveGraph はアサーションで検出されます。
      expect(controller.hasPendingAutoSave, isTrue);
      final second = repository.createGraph(project, '別図');
      expect(
        () => controller.replaceActiveGraph(
          second,
          repository.loadLayout(project, second.id),
        ),
        throwsAssertionError,
      );

      // flush() 後は安全に差し替えできます。
      expect(controller.flush(), isTrue);
      expect(controller.hasPendingAutoSave, isFalse);
      controller.replaceActiveGraph(
        second,
        repository.loadLayout(project, second.id),
      );
      expect(controller.graph.id, second.id);
    },
  );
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
