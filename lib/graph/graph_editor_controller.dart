import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'graph_layout_engine.dart';
import 'graph_repository.dart';
import 'relationship_graph_models.dart';

class _GraphSnapshot {
  const _GraphSnapshot(this.graph, this.layout);

  final RelationshipGraph graph;
  final GraphLayout layout;
}

/// 相関図の閲覧・編集状態、Undo/Redo、絞り込み、自動保存を管理するコントローラーです。
class GraphEditorController extends ChangeNotifier {
  /// 対象プロジェクト、リポジトリ、初期データおよび自動保存待機時間を指定して生成します。
  GraphEditorController({
    required this.project,
    required this.repository,
    required RelationshipGraph initialGraph,
    required GraphLayout initialLayout,
    this.autoSaveDelay = const Duration(milliseconds: 400),
  }) : _graph = initialGraph,
       _layout = initialLayout.graphId == initialGraph.id
           ? initialLayout
           : initialLayout.copyWith(graphId: initialGraph.id),
       _savedGraph = initialGraph,
       _savedLayout = initialLayout.graphId == initialGraph.id
           ? initialLayout
           : initialLayout.copyWith(graphId: initialGraph.id);

  /// 保持可能な Undo / Redo 履歴の最大段数です。
  static const int maxHistoryEntries = 50;

  /// 相関図を保持する作品ディレクトリです。
  final Directory project;

  /// 相関図の永続化に使用するリポジトリです。
  final GraphRepository repository;

  /// 編集後に自動保存を実行するまでのデバウンス時間です。
  final Duration autoSaveDelay;

  final List<_GraphSnapshot> _undoStack = [];
  final List<_GraphSnapshot> _redoStack = [];

  RelationshipGraph _graph;
  GraphLayout _layout;
  RelationshipGraph _savedGraph;
  GraphLayout _savedLayout;

  bool _isEditMode = false;
  String? _selectedNodeId;
  String? _selectedEdgeId;
  String? _connectingFromNodeId;
  String? _egoFocusNodeId;
  String _searchQuery = '';
  String _normalizedSearchQuery = '';
  Set<GraphNodeType> _typeFilters = const {};
  Set<String> _colorFilters = const {};

  List<GraphNode>? _cachedVisibleNodes;
  Set<String>? _cachedVisibleNodeIds;
  List<GraphEdge>? _cachedVisibleEdges;
  List<GraphNode>? _cachedSearchMatchedNodes;

  _GraphSnapshot? _dragStartSnapshot;
  Timer? _saveTimer;
  bool _hasSaveError = false;
  String? _saveErrorMessage;
  bool _disposed = false;

  /// 現在表示・編集中の相関図データです。
  RelationshipGraph get graph => _graph;

  /// 現在表示・編集中のノード座標データです。
  GraphLayout get layout => _layout;

  /// 編集モードが有効かどうかを返します（既定は `false` の閲覧モードです）。
  bool get isEditMode => _isEditMode;

  /// 現在選択中のノード ID です。未選択時は `null` です。
  String? get selectedNodeId => _selectedNodeId;

  /// 現在選択中のエッジ ID です。未選択時は `null` です。
  String? get selectedEdgeId => _selectedEdgeId;

  /// 2 タップ接続モードの起点ノード ID です。未開始時は `null` です。
  String? get connectingFromNodeId => _connectingFromNodeId;

  /// 1 ホップ（直接関係のみ）絞り込みの中心ノード ID です。解除時は `null` です。
  String? get egoFocusNodeId => _egoFocusNodeId;

  /// 検索クエリ文字列です。
  String get searchQuery => _searchQuery;

  /// 選択中のノード種別フィルタです。空集合の場合は全種別を表示します。
  Set<GraphNodeType> get typeFilters => Set.unmodifiable(_typeFilters);

  /// 選択中のカラーフィルタです。空集合の場合は全色を表示します。
  Set<String> get colorFilters => Set.unmodifiable(_colorFilters);

  /// Undo を実行できるかどうかを返します。
  bool get canUndo => _undoStack.isNotEmpty;

  /// Redo を実行できるかどうかを返します。
  bool get canRedo => _redoStack.isNotEmpty;

  /// 現在の Undo 履歴数を返します。
  int get undoCount => _undoStack.length;

  /// 現在の Redo 履歴数を返します。
  int get redoCount => _redoStack.length;

  /// 未保存の変更があるかどうかを返します。
  bool get hasUnsavedChanges =>
      _graph != _savedGraph || _layout != _savedLayout;

  /// 自動保存タイマーが待機中かどうかを返します。
  bool get hasPendingAutoSave => _saveTimer?.isActive ?? false;

  /// 直前の保存処理が失敗しているかどうかを返します。
  bool get hasSaveError => _hasSaveError;

  /// 保存失敗時のエラーメッセージを返します。
  String? get saveErrorMessage => _saveErrorMessage;

  void _invalidateViewCache({bool searchOnly = false}) {
    _cachedSearchMatchedNodes = null;
    if (!searchOnly) {
      _cachedVisibleNodes = null;
      _cachedVisibleNodeIds = null;
      _cachedVisibleEdges = null;
    }
  }

  /// 1 ホップ絞り込みや種別・カラーフィルタを適用した表示対象ノード一覧を返します。
  List<GraphNode> get visibleNodes {
    final cached = _cachedVisibleNodes;
    if (cached != null) return cached;

    Set<String>? egoIds;
    final focusId = _egoFocusNodeId;
    if (focusId != null && _graph.findNode(focusId) != null) {
      egoIds = <String>{
        focusId,
        for (final edge in _graph.edges)
          if (edge.connects(focusId)) edge.otherOf(focusId),
      };
    }

    final nodes = List<GraphNode>.unmodifiable([
      for (final node in _graph.nodes)
        if ((egoIds == null || egoIds.contains(node.id)) &&
            (_typeFilters.isEmpty || _typeFilters.contains(node.type)) &&
            (_colorFilters.isEmpty || _colorFilters.contains(node.color)))
          node,
    ]);
    _cachedVisibleNodes = nodes;
    _cachedVisibleNodeIds = {for (final node in nodes) node.id};
    return nodes;
  }

  /// 表示対象ノードおよび 1 ホップ条件に合致するエッジ一覧を返します。
  List<GraphEdge> get visibleEdges {
    final cached = _cachedVisibleEdges;
    if (cached != null) return cached;

    visibleNodes;
    final visibleIds = _cachedVisibleNodeIds!;
    final focusId = _egoFocusNodeId;
    final hasValidFocus = focusId != null && _graph.findNode(focusId) != null;

    final edges = List<GraphEdge>.unmodifiable([
      for (final edge in _graph.edges)
        if (visibleIds.contains(edge.source) &&
            visibleIds.contains(edge.target) &&
            (!hasValidFocus || edge.connects(focusId)))
          edge,
    ]);
    _cachedVisibleEdges = edges;
    return edges;
  }

  /// 現在の検索クエリに一致する表示中ノード一覧を返します。
  List<GraphNode> get searchMatchedNodes {
    final cached = _cachedSearchMatchedNodes;
    if (cached != null) return cached;

    final query = _normalizedSearchQuery;
    if (query.isEmpty) {
      _cachedSearchMatchedNodes = const [];
      return const [];
    }
    final matched = List<GraphNode>.unmodifiable([
      for (final node in visibleNodes)
        if (_matchesNormalizedQuery(node, query)) node,
    ]);
    _cachedSearchMatchedNodes = matched;
    return matched;
  }

  /// 指定ノードが現在の検索クエリに一致するかどうかを判定します。
  bool matchesSearch(GraphNode node) {
    final query = _normalizedSearchQuery;
    if (query.isEmpty) return false;
    return _matchesNormalizedQuery(node, query);
  }

  static bool _matchesNormalizedQuery(GraphNode node, String query) {
    return node.label.toLowerCase().contains(query) ||
        node.subtitle.toLowerCase().contains(query) ||
        node.note.toLowerCase().contains(query) ||
        (node.linkedPath?.toLowerCase().contains(query) ?? false);
  }

  /// 閲覧モードと編集モードを切り替えます。閲覧モードへ戻すと接続操作は解除されます。
  void setEditMode(bool enabled) {
    if (_disposed || _isEditMode == enabled) return;
    _isEditMode = enabled;
    if (!enabled) {
      _connectingFromNodeId = null;
      _dragStartSnapshot = null;
    }
    notifyListeners();
  }

  /// ノードを選択します。エッジ選択状態は解除されます。
  void selectNode(String? nodeId) {
    if (_disposed) return;
    final validId = nodeId != null && _graph.findNode(nodeId) != null
        ? nodeId
        : null;
    if (_selectedNodeId == validId && _selectedEdgeId == null) return;
    _selectedNodeId = validId;
    _selectedEdgeId = null;
    notifyListeners();
  }

  /// エッジを選択します。ノード選択状態は解除されます。
  void selectEdge(String? edgeId) {
    if (_disposed) return;
    final validId = edgeId != null && _graph.findEdge(edgeId) != null
        ? edgeId
        : null;
    if (_selectedEdgeId == validId && _selectedNodeId == null) return;
    _selectedEdgeId = validId;
    _selectedNodeId = null;
    notifyListeners();
  }

  /// ノード・エッジの選択状態をすべて解除します。
  void clearSelection() {
    if (_disposed) return;
    if (_selectedNodeId == null && _selectedEdgeId == null) return;
    _selectedNodeId = null;
    _selectedEdgeId = null;
    notifyListeners();
  }

  /// 2 タップ接続モードを開始します。起点ノードが存在しない場合は何もしません。
  void startConnection(String fromNodeId) {
    if (_disposed || _graph.findNode(fromNodeId) == null) return;
    _connectingFromNodeId = fromNodeId;
    _selectedNodeId = fromNodeId;
    _selectedEdgeId = null;
    notifyListeners();
  }

  /// 2 タップ接続モードを中止します。
  void cancelConnection() {
    if (_disposed || _connectingFromNodeId == null) return;
    _connectingFromNodeId = null;
    notifyListeners();
  }

  /// 2 タップ接続モードを完了してエッジを作成します。無効な接続先の場合は `null` を返します。
  GraphEdge? completeConnection(
    String targetNodeId, {
    GraphEdgeDirection direction = GraphEdgeDirection.forward,
    String label = '',
    String? reverseLabel,
    String color = 'slate',
    GraphEdgeLineStyle lineStyle = GraphEdgeLineStyle.solid,
    String note = '',
  }) {
    final fromId = _connectingFromNodeId;
    if (_disposed ||
        fromId == null ||
        fromId == targetNodeId ||
        _graph.findNode(fromId) == null ||
        _graph.findNode(targetNodeId) == null) {
      if (_connectingFromNodeId != null) {
        _connectingFromNodeId = null;
        notifyListeners();
      }
      return null;
    }

    return _addEdgeInternal(
      source: fromId,
      target: targetNodeId,
      direction: direction,
      label: label,
      reverseLabel: reverseLabel,
      color: color,
      lineStyle: lineStyle,
      note: note,
      onCommitted: (created) {
        _connectingFromNodeId = null;
        _selectedEdgeId = created.id;
        _selectedNodeId = null;
      },
    );
  }

  /// 1 ホップ絞り込みの対象ノードを設定します。`null` を渡すと解除します。
  void setEgoFocusNode(String? nodeId) {
    if (_disposed) return;
    final validId = nodeId != null && _graph.findNode(nodeId) != null
        ? nodeId
        : null;
    if (_egoFocusNodeId == validId) return;
    _egoFocusNodeId = validId;
    _invalidateViewCache();
    notifyListeners();
  }

  /// 指定ノードの 1 ホップ絞り込みをトグルします。
  void toggleEgoFocus(String nodeId) {
    if (_egoFocusNodeId == nodeId) {
      setEgoFocusNode(null);
    } else {
      setEgoFocusNode(nodeId);
    }
  }

  /// 検索クエリを更新します。
  void setSearchQuery(String query) {
    if (_disposed || _searchQuery == query) return;
    _searchQuery = query;
    _normalizedSearchQuery = query.trim().toLowerCase();
    _invalidateViewCache(searchOnly: true);
    notifyListeners();
  }

  /// ノード種別フィルタを設定します。
  void setTypeFilters(Set<GraphNodeType> types) {
    if (_disposed) return;
    final next = Set<GraphNodeType>.from(types);
    if (setEquals(_typeFilters, next)) return;
    _typeFilters = next;
    _invalidateViewCache();
    notifyListeners();
  }

  /// 指定したノード種別フィルタの選択状態を切り替えます。
  void toggleTypeFilter(GraphNodeType type) {
    final next = Set<GraphNodeType>.from(_typeFilters);
    if (!next.add(type)) {
      next.remove(type);
    }
    setTypeFilters(next);
  }

  /// カラーフィルタを設定します。
  void setColorFilters(Set<String> colors) {
    if (_disposed) return;
    final next = Set<String>.from(colors);
    if (setEquals(_colorFilters, next)) return;
    _colorFilters = next;
    _invalidateViewCache();
    notifyListeners();
  }

  /// 指定したカラーフィルタの選択状態を切り替えます。
  void toggleColorFilter(String color) {
    final next = Set<String>.from(_colorFilters);
    if (!next.add(color)) {
      next.remove(color);
    }
    setColorFilters(next);
  }

  /// 検索クエリ・種別フィルタ・カラーフィルタ・1 ホップ絞り込みをすべて解除します。
  void clearFilters() {
    if (_disposed) return;
    if (_searchQuery.isEmpty &&
        _typeFilters.isEmpty &&
        _colorFilters.isEmpty &&
        _egoFocusNodeId == null) {
      return;
    }
    _searchQuery = '';
    _normalizedSearchQuery = '';
    _typeFilters = const {};
    _colorFilters = const {};
    _egoFocusNodeId = null;
    _invalidateViewCache();
    notifyListeners();
  }

  /// 新しいノードを追加し、生成されたノードを返します。
  GraphNode addNode({
    required String label,
    GraphNodeType type = GraphNodeType.character,
    String? customTypeId,
    String subtitle = '',
    String note = '',
    String? linkedPath,
    GraphNodeShape? shape,
    String? color,
    String? icon,
    double? x,
    double? y,
    bool pinned = false,
  }) {
    final existingIds = {for (final node in _graph.nodes) node.id};
    var nodeId = GraphIds.generateNodeId();
    while (existingIds.contains(nodeId)) {
      nodeId = GraphIds.generateNodeId();
    }

    final customDef = customTypeId != null
        ? _graph.findCustomType(customTypeId)
        : null;
    final resolvedShape =
        shape ?? customDef?.shape ?? defaultShapeForNodeType(type);
    final resolvedColor =
        color ?? customDef?.defaultColor ?? defaultColorForNodeType(type);
    final resolvedIcon = icon ?? customDef?.icon;

    final node = GraphNode(
      id: nodeId,
      type: type,
      customTypeId: customTypeId,
      label: label,
      subtitle: subtitle,
      note: note,
      linkedPath: linkedPath,
      shape: resolvedShape,
      color: resolvedColor,
      icon: resolvedIcon,
    );

    final double resolvedX;
    final double resolvedY;
    if (x != null && y != null) {
      resolvedX = x;
      resolvedY = y;
    } else {
      final index = _graph.nodes.length;
      final angle = index * 0.61803398875 * math.pi * 2;
      final radius = index == 0 ? 0.0 : 120.0 + (index % 4) * 35.0;
      resolvedX = x ?? math.cos(angle) * radius;
      resolvedY = y ?? math.sin(angle) * radius;
    }

    final nextGraph = _graph.copyWith(
      nodes: List.unmodifiable([..._graph.nodes, node]),
    );
    final nextPositions = Map<String, GraphNodePosition>.from(_layout.positions)
      ..[nodeId] = GraphNodePosition(
        x: GraphNodePosition.roundCoordinate(resolvedX),
        y: GraphNodePosition.roundCoordinate(resolvedY),
        pinned: pinned,
      );
    final nextLayout = _layout.copyWith(
      positions: Map.unmodifiable(nextPositions),
    );

    _commitEdit(
      nextGraph,
      nextLayout,
      onCommitted: () {
        _selectedNodeId = node.id;
        _selectedEdgeId = null;
      },
    );
    return node;
  }

  /// 既存ノードの情報を更新します。
  void updateNode(GraphNode updated) {
    if (_disposed) return;
    final index = _graph.nodes.indexWhere((node) => node.id == updated.id);
    if (index < 0) return;
    final nextNodes = List<GraphNode>.from(_graph.nodes);
    nextNodes[index] = updated;
    _commitEdit(_graph.copyWith(nodes: List.unmodifiable(nextNodes)), _layout);
  }

  /// 指定 ID のノードと、それに接続するすべてのエッジおよび座標を削除します。
  void deleteNode(String nodeId) {
    if (_disposed || _graph.findNode(nodeId) == null) return;
    final nextNodes = _graph.nodes
        .where((node) => node.id != nodeId)
        .toList(growable: false);
    final nextEdges = _graph.edges
        .where((edge) => !edge.connects(nodeId))
        .toList(growable: false);
    final nextPositions = Map<String, GraphNodePosition>.from(_layout.positions)
      ..remove(nodeId);

    _commitEdit(
      _graph.copyWith(
        nodes: List.unmodifiable(nextNodes),
        edges: List.unmodifiable(nextEdges),
      ),
      _layout.copyWith(positions: Map.unmodifiable(nextPositions)),
    );
  }

  /// ノードの座標を移動します。連続ドラッグ中は `recordHistory: false` を指定できます。
  void moveNode(
    String nodeId,
    double x,
    double y, {
    bool recordHistory = true,
  }) {
    if (_disposed || _graph.findNode(nodeId) == null) return;
    final existing = _layout.positions[nodeId];
    final nextPosition = GraphNodePosition(
      x: GraphNodePosition.roundCoordinate(x),
      y: GraphNodePosition.roundCoordinate(y),
      pinned: existing?.pinned ?? false,
    );
    final nextPositions = Map<String, GraphNodePosition>.from(_layout.positions)
      ..[nodeId] = nextPosition;
    _commitEdit(
      _graph,
      _layout.copyWith(positions: Map.unmodifiable(nextPositions)),
      recordHistory: recordHistory,
    );
  }

  /// ドラッグ操作の開始を記録します。終了時に `endNodeDrag` で 1 件の履歴にまとめます。
  void beginNodeDrag(String nodeId) {
    if (_disposed || _graph.findNode(nodeId) == null) return;
    _dragStartSnapshot ??= _GraphSnapshot(_graph, _layout);
  }

  /// ドラッグ中のノード座標を更新します。
  void updateNodeDrag(String nodeId, double x, double y) {
    if (_disposed || _graph.findNode(nodeId) == null) return;
    _dragStartSnapshot ??= _GraphSnapshot(_graph, _layout);
    moveNode(nodeId, x, y, recordHistory: false);
  }

  /// ドラッグ操作を終了し、移動があった場合のみ Undo 履歴へ 1 段追加します。
  void endNodeDrag() {
    if (_disposed) return;
    final start = _dragStartSnapshot;
    _dragStartSnapshot = null;
    if (start == null) return;
    if (start.graph == _graph && start.layout == _layout) return;
    _pushUndoSnapshot(start);
    _redoStack.clear();
    _scheduleSave();
    notifyListeners();
  }

  /// ノードのピン留め（位置固定）状態を変更します。
  void setNodePinned(String nodeId, bool pinned) {
    if (_disposed || _graph.findNode(nodeId) == null) return;
    final current =
        _layout.positions[nodeId] ?? const GraphNodePosition(x: 0.0, y: 0.0);
    if (current.pinned == pinned) return;
    final nextPositions = Map<String, GraphNodePosition>.from(_layout.positions)
      ..[nodeId] = current.copyWith(pinned: pinned);
    _commitEdit(
      _graph,
      _layout.copyWith(positions: Map.unmodifiable(nextPositions)),
    );
  }

  /// 2 つのノードを結ぶ新しいエッジを追加します。無効な端点の場合は `null` を返します。
  GraphEdge? addEdge({
    required String source,
    required String target,
    GraphEdgeDirection direction = GraphEdgeDirection.none,
    String label = '',
    String? reverseLabel,
    String color = 'slate',
    GraphEdgeLineStyle lineStyle = GraphEdgeLineStyle.solid,
    String note = '',
  }) {
    return _addEdgeInternal(
      source: source,
      target: target,
      direction: direction,
      label: label,
      reverseLabel: reverseLabel,
      color: color,
      lineStyle: lineStyle,
      note: note,
    );
  }

  GraphEdge? _addEdgeInternal({
    required String source,
    required String target,
    required GraphEdgeDirection direction,
    required String label,
    required String? reverseLabel,
    required String color,
    required GraphEdgeLineStyle lineStyle,
    required String note,
    void Function(GraphEdge created)? onCommitted,
  }) {
    if (_disposed ||
        source == target ||
        _graph.findNode(source) == null ||
        _graph.findNode(target) == null) {
      return null;
    }
    final existingIds = {for (final edge in _graph.edges) edge.id};
    var edgeId = GraphIds.generateEdgeId();
    while (existingIds.contains(edgeId)) {
      edgeId = GraphIds.generateEdgeId();
    }
    final edge = GraphEdge(
      id: edgeId,
      source: source,
      target: target,
      direction: direction,
      label: label,
      reverseLabel: reverseLabel,
      color: color,
      lineStyle: lineStyle,
      note: note,
    );
    _commitEdit(
      _graph.copyWith(edges: List.unmodifiable([..._graph.edges, edge])),
      _layout,
      onCommitted: onCommitted == null ? null : () => onCommitted(edge),
    );
    return edge;
  }

  /// 既存エッジの情報を更新します。
  void updateEdge(GraphEdge updated) {
    if (_disposed) return;
    final index = _graph.edges.indexWhere((edge) => edge.id == updated.id);
    if (index < 0) return;
    if (updated.source == updated.target ||
        _graph.findNode(updated.source) == null ||
        _graph.findNode(updated.target) == null) {
      return;
    }
    final nextEdges = List<GraphEdge>.from(_graph.edges);
    nextEdges[index] = updated;
    _commitEdit(_graph.copyWith(edges: List.unmodifiable(nextEdges)), _layout);
  }

  /// 指定 ID のエッジを削除します。
  void deleteEdge(String edgeId) {
    if (_disposed || _graph.findEdge(edgeId) == null) return;
    final nextEdges = _graph.edges
        .where((edge) => edge.id != edgeId)
        .toList(growable: false);
    _commitEdit(_graph.copyWith(edges: List.unmodifiable(nextEdges)), _layout);
  }

  /// カスタムノード種別を追加または更新します。
  void upsertCustomNodeType(CustomNodeTypeDefinition definition) {
    if (_disposed) return;
    final nextTypes = List<CustomNodeTypeDefinition>.from(_graph.customTypes);
    final index = nextTypes.indexWhere((item) => item.id == definition.id);
    if (index >= 0) {
      nextTypes[index] = definition;
    } else {
      nextTypes.add(definition);
    }
    _commitEdit(
      _graph.copyWith(customTypes: List.unmodifiable(nextTypes)),
      _layout,
    );
  }

  /// カスタムノード種別を削除します。
  void deleteCustomNodeType(String customTypeId) {
    if (_disposed) return;
    final nextTypes = _graph.customTypes
        .where((item) => item.id != customTypeId)
        .toList(growable: false);
    if (nextTypes.length == _graph.customTypes.length) return;
    _commitEdit(
      _graph.copyWith(customTypes: List.unmodifiable(nextTypes)),
      _layout,
    );
  }

  /// 相関図のタイトルを変更します。
  void renameGraph(String newTitle) {
    if (_disposed) return;
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty || trimmed == _graph.title) return;
    _commitEdit(_graph.copyWith(title: trimmed), _layout);
  }

  /// ピン留めを尊重しつつ力学モデルによる自動レイアウトを適用します。
  void applyForceDirectedLayout({double width = 800, double height = 600}) {
    if (_disposed || _graph.nodes.isEmpty) return;
    final nextPositions = GraphLayoutEngine.computeForceDirected(
      nodeIds: [for (final node in _graph.nodes) node.id],
      edges: [
        for (final edge in _graph.edges)
          (source: edge.source, target: edge.target),
      ],
      existing: _layout.positions,
      width: width,
      height: height,
    );
    _commitEdit(
      _graph,
      _layout.copyWith(positions: Map.unmodifiable(nextPositions)),
    );
  }

  /// ピン留めを尊重しつつ指定ノード（既定は選択中または中心焦点ノード）基準の同心円レイアウトを適用します。
  void applyRadialLayout({String? centerNodeId, double radiusStep = 170}) {
    if (_disposed || _graph.nodes.isEmpty) return;
    final resolvedCenter = centerNodeId ?? _selectedNodeId ?? _egoFocusNodeId;
    final nextPositions = GraphLayoutEngine.computeRadial(
      nodeIds: [for (final node in _graph.nodes) node.id],
      edges: [
        for (final edge in _graph.edges)
          (source: edge.source, target: edge.target),
      ],
      centerNodeId: resolvedCenter,
      existing: _layout.positions,
      radiusStep: radiusStep,
    );
    _commitEdit(
      _graph,
      _layout.copyWith(positions: Map.unmodifiable(nextPositions)),
    );
  }

  /// 直前の編集操作を 1 段階元に戻します。実行できた場合は `true` を返します。
  bool undo() {
    if (_disposed || _undoStack.isEmpty) return false;
    _dragStartSnapshot = null;
    final previous = _undoStack.removeLast();
    _redoStack.add(_GraphSnapshot(_graph, _layout));
    if (_redoStack.length > maxHistoryEntries) {
      _redoStack.removeAt(0);
    }
    _graph = previous.graph;
    _layout = previous.layout;
    _sanitizeTransientIds();
    _invalidateViewCache();
    _scheduleSave();
    notifyListeners();
    return true;
  }

  /// 取り消した編集操作を 1 段階やり直します。実行できた場合は `true` を返します。
  bool redo() {
    if (_disposed || _redoStack.isEmpty) return false;
    _dragStartSnapshot = null;
    final next = _redoStack.removeLast();
    _pushUndoSnapshot(_GraphSnapshot(_graph, _layout));
    _graph = next.graph;
    _layout = next.layout;
    _sanitizeTransientIds();
    _invalidateViewCache();
    _scheduleSave();
    notifyListeners();
    return true;
  }

  /// 待機中の自動保存タイマーと未保存フラグを意図的に破棄します。
  ///
  /// 相関図の削除直後など、ディスクへ再書き込みしてはならない場面で `dispose()` 前に呼び出します。
  void discardPendingChanges() {
    _saveTimer?.cancel();
    _savedGraph = _graph;
    _savedLayout = _layout;
    _hasSaveError = false;
    _saveErrorMessage = null;
  }

  /// 別の相関図を読み込んで現在の編集対象を差し替えます。
  ///
  /// 呼び出し側は事前に `flush()` または `discardPendingChanges()` を実行する責務を持ちます。
  void replaceActiveGraph(
    RelationshipGraph nextGraph,
    GraphLayout nextLayout, {
    bool markAsSaved = true,
    bool allowDiscardUnsaved = false,
  }) {
    if (_disposed) return;
    assert(
      allowDiscardUnsaved || !hasPendingAutoSave,
      '未フラッシュの自動保存タイマーが残っています。replaceActiveGraph() の前に flush() または discardPendingChanges() を呼び出してください。',
    );
    _saveTimer?.cancel();
    _dragStartSnapshot = null;
    _undoStack.clear();
    _redoStack.clear();
    _graph = nextGraph;
    _layout = nextLayout.graphId == nextGraph.id
        ? nextLayout
        : nextLayout.copyWith(graphId: nextGraph.id);
    if (markAsSaved) {
      _savedGraph = _graph;
      _savedLayout = _layout;
    }
    _selectedNodeId = null;
    _selectedEdgeId = null;
    _connectingFromNodeId = null;
    _egoFocusNodeId = null;
    _hasSaveError = false;
    _saveErrorMessage = null;
    _invalidateViewCache();
    notifyListeners();
  }

  /// 待機中の変更を直ちに保存します。成功した場合は `true` を返します。
  bool flush() {
    if (_disposed) return false;
    _saveTimer?.cancel();

    final graphDirty = _graph != _savedGraph;
    final layoutDirty = _layout != _savedLayout;
    if (!graphDirty && !layoutDirty) {
      if (_hasSaveError || _saveErrorMessage != null) {
        _hasSaveError = false;
        _saveErrorMessage = null;
        notifyListeners();
      }
      return true;
    }

    try {
      if (graphDirty) {
        repository.saveGraph(project, _graph);
        _savedGraph = _graph;
      }
      if (layoutDirty) {
        repository.saveLayout(project, _layout);
        _savedLayout = _layout;
      }
      _hasSaveError = false;
      _saveErrorMessage = null;
      notifyListeners();
      return true;
    } on GraphRepositoryException catch (error) {
      _hasSaveError = true;
      _saveErrorMessage = error.message;
      notifyListeners();
      return false;
    } on FileSystemException {
      _hasSaveError = true;
      _saveErrorMessage = '相関図の保存に失敗しました。端末の空き容量などを確認してください。';
      notifyListeners();
      return false;
    }
  }

  void _commitEdit(
    RelationshipGraph nextGraph,
    GraphLayout nextLayout, {
    bool recordHistory = true,
    VoidCallback? onCommitted,
  }) {
    if (_disposed) return;
    if (nextGraph == _graph && nextLayout == _layout) return;

    if (recordHistory) {
      _pushUndoSnapshot(_GraphSnapshot(_graph, _layout));
      _redoStack.clear();
    }
    _graph = nextGraph;
    _layout = nextLayout;
    _sanitizeTransientIds();
    onCommitted?.call();
    _invalidateViewCache();
    _scheduleSave();
    notifyListeners();
  }

  void _pushUndoSnapshot(_GraphSnapshot snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > maxHistoryEntries) {
      _undoStack.removeAt(0);
    }
  }

  void _sanitizeTransientIds() {
    if (_selectedNodeId != null && _graph.findNode(_selectedNodeId!) == null) {
      _selectedNodeId = null;
    }
    if (_selectedEdgeId != null && _graph.findEdge(_selectedEdgeId!) == null) {
      _selectedEdgeId = null;
    }
    if (_connectingFromNodeId != null &&
        _graph.findNode(_connectingFromNodeId!) == null) {
      _connectingFromNodeId = null;
    }
    if (_egoFocusNodeId != null && _graph.findNode(_egoFocusNodeId!) == null) {
      _egoFocusNodeId = null;
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(autoSaveDelay, flush);
  }

  /// タイマーとリスナーを解放します。
  ///
  /// 破棄処理内で暗黙のディスク書き込みは行いません（保存エラーの握りつぶしや削除済み相関図の
  /// 再作成を防ぐためです）。所有者は破棄前に `flush()` または `discardPendingChanges()` を
  /// 呼び出す責務を持ちます。
  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    super.dispose();
  }
}
