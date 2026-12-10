import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../analytics/character_graph.dart';
import '../../design/novellog_components.dart';
import '../../design/novellog_tokens.dart';
import '../../graph/graph_editor_controller.dart';
import '../../graph/graph_repository.dart';
import '../../graph/relationship_graph_models.dart';
import '../../local_library.dart';
import '../dialogs.dart';
import 'graph_sheets.dart';

enum _GraphManageAction {
  createBlank,
  createFromCharacters,
  duplicate,
  rename,
  delete,
}

enum _AutoLayoutKind { forceDirected, radial }

/// 全画面モーダルで相関図を閲覧・編集するための画面ラッパーです。
class RelationshipGraphFullScreenPage extends StatefulWidget {
  /// ローカルライブラリと対象作品を指定して全画面相関図ページを生成します。
  const RelationshipGraphFullScreenPage({
    super.key,
    required this.library,
    required this.project,
    this.repository = const GraphRepository(),
    this.initialGraphId,
    this.initialEditMode = false,
    this.readOnly = false,
    this.onOpenFileForEdit,
  });

  /// 資料の安全な読み取りに使用するローカルライブラリです。
  final LocalLibrary library;

  /// 相関図を保持する作品ディレクトリです。
  final Directory project;

  /// 相関図の読み書きを行うリポジトリです。
  final GraphRepository repository;

  /// 初期選択する相関図 ID です。
  final String? initialGraphId;

  /// 開いた直後に編集モードを有効にするかどうかです。
  final bool initialEditMode;

  /// 閲覧専用モードにするかどうかです。
  final bool readOnly;

  /// 資料ファイルを執筆タブで開くコールバックです。
  final void Function(File file)? onOpenFileForEdit;

  @override
  State<RelationshipGraphFullScreenPage> createState() =>
      _RelationshipGraphFullScreenPageState();
}

class _RelationshipGraphFullScreenPageState
    extends State<RelationshipGraphFullScreenPage> {
  final GlobalKey<RelationshipGraphViewState> _viewKey =
      GlobalKey<RelationshipGraphViewState>();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _viewKey.currentState?.flush();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: RelationshipGraphView(
            key: _viewKey,
            library: widget.library,
            project: widget.project,
            repository: widget.repository,
            initialGraphId: widget.initialGraphId,
            initialEditMode: widget.initialEditMode,
            readOnly: widget.readOnly,
            isFullScreen: true,
            onOpenFileForEdit: widget.onOpenFileForEdit == null
                ? null
                : (file) {
                    _viewKey.currentState?.flush();
                    Navigator.of(context).pop();
                    widget.onOpenFileForEdit!(file);
                  },
          ),
        ),
      ),
    );
  }
}

/// 人物タブ・全画面表示・執筆中参照パネルで共用できるインタラクティブ相関図ビューです。
class RelationshipGraphView extends StatefulWidget {
  /// 対象作品と表示モードオプションを指定して相関図ビューを生成します。
  const RelationshipGraphView({
    super.key,
    required this.library,
    required this.project,
    this.repository = const GraphRepository(),
    this.controller,
    this.initialGraphId,
    this.initialEditMode = false,
    this.compact = false,
    this.readOnly = false,
    this.isFullScreen = false,
    this.onOpenFileForEdit,
    this.onGraphChanged,
  });

  /// 資料の安全な読み込みを行うローカルライブラリです。
  final LocalLibrary library;

  /// 対象となる作品のディレクトリです。
  final Directory project;

  /// 相関図データの永続化を行うリポジトリです。
  final GraphRepository repository;

  /// 外部から注入する編集コントローラーです。省略時は内部で生成・管理します。
  final GraphEditorController? controller;

  /// 初期表示する相関図の ID です。
  final String? initialGraphId;

  /// 初期状態で編集モードにするかどうかです（`readOnly` 時は無視されます）。
  final bool initialEditMode;

  /// 参照シートやサイドパネル向けの省スペース表示にするかどうかです。
  final bool compact;

  /// 閲覧専用モード（ノード移動や追加・削除を無効化）にするかどうかです。
  final bool readOnly;

  /// 現在全画面ルートとして表示中かどうかです。
  final bool isFullScreen;

  /// ノードに紐づく資料を執筆タブで開くコールバックです。
  final void Function(File file)? onOpenFileForEdit;

  /// 相関図の作成・削除・更新が行われた際の通知コールバックです。
  final VoidCallback? onGraphChanged;

  @override
  State<RelationshipGraphView> createState() => RelationshipGraphViewState();
}

/// `RelationshipGraphView` の状態を管理し、外部からの `flush()` や `reload()` に対応します。
class RelationshipGraphViewState extends State<RelationshipGraphView> {
  static const Size _virtualCanvasSize = Size(4800, 4800);
  static const Offset _canvasOrigin = Offset(2400, 2400);
  static const double _dragTouchSlop = 6.0;
  static const double _tapMaxMovement = 8.0;

  final TransformationController _transformController =
      TransformationController();
  final TextEditingController _searchTextController = TextEditingController();

  late final AppLifecycleListener _lifecycleListener;

  List<RelationshipGraph> _graphs = const [];
  GraphEditorController? _ownedController;
  String? _loadError;

  bool _showSearchBar = false;
  bool _awaitingConnectionSource = false;
  bool _needsInitialFit = true;
  bool _suppressTransformSetState = false;
  Size _lastViewportSize = const Size(600, 480);
  double _currentScale = 1.0;

  // ジェスチャー競合を防止するためのポインタ・ドラッグ追跡状態です。
  bool _isDraggingNode = false;
  String? _draggingNodeId;
  int? _activePointerId;
  int _simultaneousPointers = 0;
  int _maxPointersInGesture = 0;
  Offset? _pointerDownViewportPos;
  Offset? _pointerDownScenePos;
  Offset _dragGrabDelta = Offset.zero;
  bool _hasMovedBeyondSlop = false;
  Matrix4? _lockedTransformMatrix;

  GraphEditorController? get _activeController =>
      widget.controller ?? _ownedController;

  /// 現在アクティブな相関図の ID を返します。未作成時は `null` です。
  String? get activeGraphId => _activeController?.graph.id;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
    _lifecycleListener = AppLifecycleListener(
      onInactive: () => flush(),
      onHide: () => flush(),
      onPause: () => flush(),
      onDetach: () => flush(),
    );
    _initializeGraphs(preferredGraphId: widget.initialGraphId);
    if (widget.initialEditMode && !widget.readOnly) {
      _activeController?.setEditMode(true);
    }
  }

  @override
  void didUpdateWidget(covariant RelationshipGraphView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final projectChanged = oldWidget.project.path != widget.project.path;
    final controllerChanged = oldWidget.controller != widget.controller;
    if (projectChanged || controllerChanged) {
      final previousController = oldWidget.controller ?? _ownedController;
      previousController?.flush();
      if (projectChanged || widget.controller != null) {
        _ownedController?.dispose();
        _ownedController = null;
      }
      _initializeGraphs(preferredGraphId: widget.initialGraphId);
    }
    if (widget.readOnly && (_activeController?.isEditMode ?? false)) {
      _activeController?.setEditMode(false);
    }
  }

  @override
  void dispose() {
    flush();
    _lifecycleListener.dispose();
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _searchTextController.dispose();
    _ownedController?.dispose();
    super.dispose();
  }

  /// 未保存の相関図・レイアウト変更をただちにディスクへ書き出します。
  bool flush() {
    final controller = _activeController;
    if (controller == null) return true;
    return controller.flush();
  }

  /// ディスク上の相関図一覧および現在選択中の相関図を再読み込みします。
  void reload({String? preferredGraphId}) {
    flush();
    setState(() {
      _initializeGraphs(
        preferredGraphId: preferredGraphId ?? _activeController?.graph.id,
      );
    });
  }

  void _initializeGraphs({String? preferredGraphId}) {
    if (widget.controller != null) {
      _loadError = null;
      try {
        _graphs = widget.repository.listGraphs(widget.project);
      } on GraphRepositoryException {
        _graphs = [widget.controller!.graph];
      }
      _needsInitialFit = true;
      return;
    }

    try {
      final loadedList = widget.repository.listGraphs(widget.project);
      _graphs = loadedList;
      _loadError = null;

      if (loadedList.isEmpty) {
        _ownedController?.dispose();
        _ownedController = null;
        _needsInitialFit = true;
        return;
      }

      RelationshipGraph selected = loadedList.first;
      if (preferredGraphId != null) {
        for (final g in loadedList) {
          if (g.id == preferredGraphId) {
            selected = g;
            break;
          }
        }
      } else {
        for (final g in loadedList) {
          if (g.title == 'メイン相関図') {
            selected = g;
            break;
          }
        }
      }

      final graph = widget.repository.loadGraph(widget.project, selected.id);
      final layout = widget.repository.loadLayout(widget.project, selected.id);
      if (_ownedController == null) {
        _ownedController = GraphEditorController(
          project: widget.project,
          repository: widget.repository,
          initialGraph: graph,
          initialLayout: layout,
        );
      } else {
        _ownedController!.replaceActiveGraph(graph, layout);
      }
      _searchTextController.text = _ownedController!.searchQuery;
      _awaitingConnectionSource = false;
      _needsInitialFit = true;
    } on GraphRepositoryException catch (error) {
      _loadError = error.message;
    } on FileSystemException {
      _loadError = '相関図データの読み込みに失敗しました。';
    }
  }

  void _onTransformChanged() {
    if (_isDraggingNode && _lockedTransformMatrix != null) {
      if (_transformController.value != _lockedTransformMatrix) {
        _transformController.value = _lockedTransformMatrix!;
      }
      return;
    }
    final nextScale = _transformController.value.getMaxScaleOnAxis();
    if (_suppressTransformSetState) {
      _currentScale = nextScale;
      return;
    }
    if ((nextScale - _currentScale).abs() > 0.01 && mounted) {
      setState(() => _currentScale = nextScale);
    }
  }

  void _applyTransformMatrix(Matrix4 matrix, {bool fromBuild = false}) {
    _currentScale = matrix.getMaxScaleOnAxis();
    _suppressTransformSetState = fromBuild;
    try {
      _transformController.value = matrix;
    } finally {
      _suppressTransformSetState = false;
    }
  }

  Matrix4 _computeFitMatrix(Size viewportSize) {
    final controller = _activeController;
    final visibleNodes = controller?.visibleNodes ?? const <GraphNode>[];
    final positions =
        controller?.layout.positions ?? const <String, GraphNodePosition>{};

    if (viewportSize.width <= 0 || viewportSize.height <= 0) {
      return Matrix4.identity();
    }

    if (visibleNodes.isEmpty) {
      final tx = viewportSize.width / 2 - _canvasOrigin.dx;
      final ty = viewportSize.height / 2 - _canvasOrigin.dy;
      return Matrix4.identity()
        ..setEntry(0, 3, tx)
        ..setEntry(1, 3, ty);
    }

    var minX = double.infinity;
    var maxX = -double.infinity;
    var minY = double.infinity;
    var maxY = -double.infinity;

    for (final node in visibleNodes) {
      final pos = positions[node.id];
      final cx = _canvasOrigin.dx + (pos?.x ?? 0.0);
      final cy = _canvasOrigin.dy + (pos?.y ?? 0.0);
      if (cx < minX) minX = cx;
      if (cx > maxX) maxX = cx;
      if (cy < minY) minY = cy;
      if (cy > maxY) maxY = cy;
    }

    const margin = 120.0;
    final boxWidth = math.max(240.0, (maxX - minX) + margin * 2);
    final boxHeight = math.max(220.0, (maxY - minY) + margin * 2);
    final scale = visibleNodes.length == 1
        ? 1.0
        : math
              .min(
                viewportSize.width / boxWidth,
                viewportSize.height / boxHeight,
              )
              .clamp(0.35, 1.15)
              .toDouble();

    final midX = (minX + maxX) / 2;
    final midY = (minY + maxY) / 2;
    final tx = viewportSize.width / 2 - midX * scale;
    final ty = viewportSize.height / 2 - midY * scale;

    return Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  /// 表示中の全ノードが画面内に気持ちよく収まるよう表示倍率・位置を調整します。
  void fitToScreen() {
    setState(() {
      _needsInitialFit = false;
      _applyTransformMatrix(_computeFitMatrix(_lastViewportSize));
    });
  }

  void _focusOnNode(String nodeId) {
    final controller = _activeController;
    if (controller == null) return;
    final pos = controller.layout.positions[nodeId];
    final cx = _canvasOrigin.dx + (pos?.x ?? 0.0);
    final cy = _canvasOrigin.dy + (pos?.y ?? 0.0);
    final scale = _currentScale.clamp(0.85, 1.5).toDouble();
    final tx = _lastViewportSize.width / 2 - cx * scale;
    final ty = _lastViewportSize.height / 2 - cy * scale;
    final matrix = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);

    controller.selectNode(nodeId);
    setState(() {
      _applyTransformMatrix(matrix);
    });
  }

  Offset _currentViewportCenterInGraphCoords() {
    final centerViewport = Offset(
      _lastViewportSize.width / 2,
      _lastViewportSize.height / 2,
    );
    final scene = _transformController.toScene(centerViewport);
    return scene - _canvasOrigin;
  }

  void _createFromLegacyCharacters({String title = 'メイン相関図'}) {
    if (!_ensureFlushedOrNotify()) return;
    try {
      final analyzer = CharacterGraphAnalyzer(
        relationStore: CustomRelationStore(widget.library.root),
      );
      final legacy = analyzer.analyze(widget.project);
      final created = widget.repository.createFromLegacyCharacterGraph(
        widget.project,
        legacy,
        title: title,
      );
      reload(preferredGraphId: created.id);
      if (created.nodes.isEmpty && !widget.readOnly) {
        _activeController?.setEditMode(true);
      }
      widget.onGraphChanged?.call();
      if (mounted) {
        final message = created.nodes.isEmpty
            ? '登場人物ファイルがまだないため、空の「${created.title}」を作成しました。'
            : '登場人物 ${created.nodes.length} 件から「${created.title}」を作成しました。';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } on GraphRepositoryException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  bool _ensureFlushedOrNotify() {
    if (flush()) return true;
    if (mounted) {
      final message =
          _activeController?.saveErrorMessage ?? '相関図を保存してから操作してください。';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
    return false;
  }

  void _createBlankGraph({String title = 'メイン相関図'}) {
    if (!_ensureFlushedOrNotify()) return;
    try {
      final created = widget.repository.createGraph(widget.project, title);
      reload(preferredGraphId: created.id);
      if (!widget.readOnly) {
        _activeController?.setEditMode(true);
      }
      widget.onGraphChanged?.call();
    } on GraphRepositoryException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  void _switchGraph(String graphId) {
    final controller = _activeController;
    if (controller != null && controller.graph.id == graphId) return;
    if (!_ensureFlushedOrNotify()) return;
    reload(preferredGraphId: graphId);
  }

  Future<void> _handleManageAction(_GraphManageAction action) async {
    final controller = _activeController;
    switch (action) {
      case _GraphManageAction.createBlank:
        final title = await askName(
          context,
          '新しい相関図を作成',
          '相関図タイトル',
          initial: 'サブ相関図',
          validator: (v) => v.isEmpty ? 'タイトルを入力してください。' : null,
        );
        if (!mounted || title == null) return;
        _createBlankGraph(title: title);
      case _GraphManageAction.createFromCharacters:
        final title = await askName(
          context,
          '既存の登場人物から作成',
          '相関図タイトル',
          initial: _graphs.isEmpty ? 'メイン相関図' : '人物相関図',
          validator: (v) => v.isEmpty ? 'タイトルを入力してください。' : null,
        );
        if (!mounted || title == null) return;
        _createFromLegacyCharacters(title: title);
      case _GraphManageAction.duplicate:
        if (controller == null) return;
        final title = await askName(
          context,
          '相関図を複製',
          '複製先のタイトル',
          initial: '${controller.graph.title} のコピー',
          validator: (v) => v.isEmpty ? 'タイトルを入力してください。' : null,
        );
        if (!mounted || title == null) return;
        if (!_ensureFlushedOrNotify()) return;
        try {
          final duplicated = widget.repository.duplicateGraph(
            widget.project,
            controller.graph.id,
            title,
          );
          reload(preferredGraphId: duplicated.id);
          widget.onGraphChanged?.call();
        } on GraphRepositoryException catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error.message)));
          }
        }
      case _GraphManageAction.rename:
        if (controller == null) return;
        final title = await askName(
          context,
          '相関図の名前を変更',
          '新しいタイトル',
          initial: controller.graph.title,
          validator: (v) => v.isEmpty ? 'タイトルを入力してください。' : null,
        );
        if (!mounted || title == null) return;
        controller.renameGraph(title);
        controller.flush();
        setState(() {
          _graphs = widget.repository.listGraphs(widget.project);
        });
        widget.onGraphChanged?.call();
      case _GraphManageAction.delete:
        if (controller == null) return;
        final targetGraph = controller.graph;
        final confirmed = await confirmAction(
          context,
          title: '相関図を削除',
          message:
              '「${targetGraph.title}」を削除しますか？（作品内の登場人物・設定資料ファイル自体は削除されません）',
          confirmLabel: '削除',
        );
        if (!confirmed || !mounted) return;
        try {
          _ownedController?.discardPendingChanges();
          widget.repository.deleteGraph(widget.project, targetGraph.id);
          _ownedController?.dispose();
          _ownedController = null;
          setState(() {
            _initializeGraphs();
          });
          widget.onGraphChanged?.call();
        } on GraphRepositoryException catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error.message)));
          }
        }
    }
  }

  Future<void> _toggleFullScreen() async {
    if (!_ensureFlushedOrNotify()) return;
    if (widget.isFullScreen) {
      Navigator.of(context).pop();
      return;
    }
    final controller = _activeController;
    final currentGraphId = controller?.graph.id;
    final wasEditMode = controller?.isEditMode ?? false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RelationshipGraphFullScreenPage(
          library: widget.library,
          project: widget.project,
          repository: widget.repository,
          initialGraphId: currentGraphId,
          initialEditMode: wasEditMode,
          readOnly: widget.readOnly,
          onOpenFileForEdit: widget.onOpenFileForEdit,
        ),
      ),
    );
    if (mounted) {
      reload(preferredGraphId: currentGraphId);
    }
  }

  // --- ポインタ・ジェスチャー調停（InteractiveViewer との競合ゼロ制御） ---

  GraphNode? _hitTestNode(Offset scenePoint) {
    final controller = _activeController;
    if (controller == null) return null;
    final visible = controller.visibleNodes;
    final positions = controller.layout.positions;
    // 縮小表示時も指で押しやすい最小ヒット半径を確保します。
    final minFingerRadius = (24.0 / _currentScale.clamp(0.4, 2.0)).clamp(
      24.0,
      44.0,
    );

    for (var i = visible.length - 1; i >= 0; i--) {
      final node = visible[i];
      final pos = positions[node.id];
      final center = Offset(
        _canvasOrigin.dx + (pos?.x ?? 0.0),
        _canvasOrigin.dy + (pos?.y ?? 0.0),
      );
      final baseRadius = RelationshipGraphPainter.hitRadiusForShape(node.shape);
      final effectiveRadius = math.max(baseRadius + 8.0, minFingerRadius);
      if ((scenePoint - center).distance <= effectiveRadius) {
        return node;
      }
    }
    return null;
  }

  GraphEdge? _hitTestEdge(Offset scenePoint) {
    final controller = _activeController;
    if (controller == null) return null;
    final geometries = RelationshipGraphPainter.computeEdgeGeometries(
      nodes: controller.visibleNodes,
      edges: controller.visibleEdges,
      positions: controller.layout.positions,
      canvasOrigin: _canvasOrigin,
    );
    final threshold = (16.0 / _currentScale.clamp(0.5, 2.0)).clamp(14.0, 26.0);
    GraphEdge? bestEdge;
    var bestDist = threshold;

    for (final geom in geometries) {
      final dist = geom.distanceTo(scenePoint);
      if (dist <= bestDist) {
        bestDist = dist;
        bestEdge = geom.edge;
      }
    }
    return bestEdge;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _simultaneousPointers++;
    if (_simultaneousPointers > _maxPointersInGesture) {
      _maxPointersInGesture = _simultaneousPointers;
    }

    if (_activePointerId != null) {
      return;
    }

    _activePointerId = event.pointer;
    _pointerDownViewportPos = event.localPosition;
    final scenePoint = _transformController.toScene(event.localPosition);
    _pointerDownScenePos = scenePoint;
    _hasMovedBeyondSlop = false;

    final controller = _activeController;
    if (controller == null) return;

    final canDragInEditMode =
        !widget.readOnly &&
        controller.isEditMode &&
        !_awaitingConnectionSource &&
        controller.connectingFromNodeId == null;

    if (canDragInEditMode) {
      final hitNode = _hitTestNode(scenePoint);
      if (hitNode != null) {
        final pos = controller.layout.positions[hitNode.id];
        final nodeGraphOffset = Offset(pos?.x ?? 0.0, pos?.y ?? 0.0);
        final pointerGraphOffset = scenePoint - _canvasOrigin;
        _lockedTransformMatrix = _transformController.value.clone();
        setState(() {
          _isDraggingNode = true;
          _draggingNodeId = hitNode.id;
          _dragGrabDelta = nodeGraphOffset - pointerGraphOffset;
        });
      }
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || _pointerDownViewportPos == null) {
      return;
    }
    final movedDistance =
        (event.localPosition - _pointerDownViewportPos!).distance;

    if (_isDraggingNode && _draggingNodeId != null) {
      if (!_hasMovedBeyondSlop && movedDistance <= _dragTouchSlop) {
        return;
      }
      _hasMovedBeyondSlop = true;
      final controller = _activeController;
      if (controller == null) return;
      final scenePoint = _transformController.toScene(event.localPosition);
      final nextGraphPos = (scenePoint - _canvasOrigin) + _dragGrabDelta;
      controller.beginNodeDrag(_draggingNodeId!);
      controller.updateNodeDrag(
        _draggingNodeId!,
        nextGraphPos.dx,
        nextGraphPos.dy,
      );
    } else if (movedDistance > _tapMaxMovement) {
      _hasMovedBeyondSlop = true;
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    _simultaneousPointers = math.max(0, _simultaneousPointers - 1);
    if (event.pointer != _activePointerId) {
      return;
    }

    final controller = _activeController;
    final wasDraggingNode = _isDraggingNode;
    final draggedId = _draggingNodeId;
    final moved = _hasMovedBeyondSlop;
    final tapScenePos =
        _pointerDownScenePos ??
        _transformController.toScene(event.localPosition);
    final singleFingerGesture = _maxPointersInGesture <= 1;

    _activePointerId = null;
    _pointerDownViewportPos = null;
    _pointerDownScenePos = null;
    _lockedTransformMatrix = null;
    if (_simultaneousPointers == 0) {
      _maxPointersInGesture = 0;
    }

    if (wasDraggingNode) {
      controller?.endNodeDrag();
      setState(() {
        _isDraggingNode = false;
        _draggingNodeId = null;
      });
      if (moved && draggedId != null) {
        controller?.selectNode(draggedId);
      } else if (singleFingerGesture) {
        _handleCanvasTap(tapScenePos);
      }
      return;
    }

    if (!moved && singleFingerGesture) {
      _handleCanvasTap(tapScenePos);
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    _simultaneousPointers = math.max(0, _simultaneousPointers - 1);
    if (event.pointer != _activePointerId) {
      return;
    }
    _activePointerId = null;
    _pointerDownViewportPos = null;
    _pointerDownScenePos = null;
    _lockedTransformMatrix = null;
    if (_simultaneousPointers == 0) {
      _maxPointersInGesture = 0;
    }
    if (_isDraggingNode) {
      _activeController?.endNodeDrag();
      setState(() {
        _isDraggingNode = false;
        _draggingNodeId = null;
      });
    }
  }

  void _handleCanvasTap(Offset scenePoint) {
    final controller = _activeController;
    if (controller == null) return;

    final hitNode = _hitTestNode(scenePoint);
    if (hitNode != null) {
      // 2 タップ接続フローの 1 タップ目（起点が未選択だった場合）です。
      if (_awaitingConnectionSource) {
        setState(() => _awaitingConnectionSource = false);
        controller.startConnection(hitNode.id);
        return;
      }

      // 2 タップ接続フローの 2 タップ目（接続先の確定）です。
      final connectingFrom = controller.connectingFromNodeId;
      if (connectingFrom != null) {
        if (connectingFrom == hitNode.id) {
          controller.cancelConnection();
          return;
        }
        final created = controller.completeConnection(hitNode.id);
        if (created != null && mounted) {
          widget.onGraphChanged?.call();
          _openEdgeEditSheet(initialEdge: created);
        }
        return;
      }

      // 編集モード時は 1 回タップで選択、選択済みノードの再タップで編集シートを開きます。
      if (controller.isEditMode && !widget.readOnly) {
        final alreadySelected = controller.selectedNodeId == hitNode.id;
        controller.selectNode(hitNode.id);
        if (alreadySelected) {
          _openNodeEditSheet(initialNode: hitNode);
        }
        return;
      }

      // 閲覧モード時はノード詳細・資料プレビューシートを開きます。
      controller.selectNode(hitNode.id);
      _openNodeDetailSheet(hitNode);
      return;
    }

    final hitEdge = _hitTestEdge(scenePoint);
    if (hitEdge != null) {
      if (_awaitingConnectionSource ||
          controller.connectingFromNodeId != null) {
        setState(() => _awaitingConnectionSource = false);
        controller.cancelConnection();
      }
      final alreadySelected = controller.selectedEdgeId == hitEdge.id;
      controller.selectEdge(hitEdge.id);
      if (controller.isEditMode && !widget.readOnly && alreadySelected) {
        _openEdgeEditSheet(initialEdge: hitEdge);
      }
      return;
    }

    // 空白領域タップで接続待ちや選択状態を解除します。
    if (_awaitingConnectionSource) {
      setState(() => _awaitingConnectionSource = false);
    }
    if (controller.connectingFromNodeId != null) {
      controller.cancelConnection();
    } else {
      controller.clearSelection();
    }
  }

  Future<void> _openNodeDetailSheet(GraphNode node) async {
    final controller = _activeController;
    if (controller == null) return;
    await showGraphNodeDetailSheet(
      context,
      controller: controller,
      library: widget.library,
      project: widget.project,
      nodeId: node.id,
      readOnly: widget.readOnly,
      onOpenFileForEdit: widget.onOpenFileForEdit,
      onRequestEditNode: widget.readOnly
          ? null
          : () {
              final latest = controller.graph.findNode(node.id);
              if (latest != null) {
                _openNodeEditSheet(initialNode: latest);
              }
            },
      onRequestStartConnection: widget.readOnly
          ? null
          : () {
              controller.setEditMode(true);
              controller.startConnection(node.id);
            },
      onRequestEditEdge: widget.readOnly
          ? null
          : (edge) => _openEdgeEditSheet(initialEdge: edge),
    );
  }

  Future<void> _openNodeEditSheet({GraphNode? initialNode}) async {
    final controller = _activeController;
    if (controller == null || widget.readOnly) return;
    final result = await showGraphNodeEditSheet(
      context,
      controller: controller,
      library: widget.library,
      project: widget.project,
      initialNode: initialNode,
      initialCanvasPosition: initialNode == null
          ? _currentViewportCenterInGraphCoords()
          : null,
    );
    if (result != null) {
      widget.onGraphChanged?.call();
    }
  }

  Future<void> _openEdgeEditSheet({
    GraphEdge? initialEdge,
    String? initialSourceId,
    String? initialTargetId,
  }) async {
    final controller = _activeController;
    if (controller == null || widget.readOnly) return;
    if (controller.graph.nodes.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('関係を追加するにはノードを 2 つ以上作成してください。')),
      );
      return;
    }
    final result = await showGraphEdgeEditSheet(
      context,
      controller: controller,
      initialEdge: initialEdge,
      initialSourceId: initialSourceId,
      initialTargetId: initialTargetId,
    );
    if (result != null) {
      widget.onGraphChanged?.call();
    }
  }

  void _startTwoTapConnectionFlow() {
    final controller = _activeController;
    if (controller == null || widget.readOnly) return;
    if (controller.graph.nodes.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('接続するにはノードを 2 つ以上追加してください。')),
      );
      return;
    }
    if (controller.connectingFromNodeId != null || _awaitingConnectionSource) {
      setState(() => _awaitingConnectionSource = false);
      controller.cancelConnection();
      return;
    }
    final selectedNode = controller.selectedNodeId;
    if (selectedNode != null &&
        controller.graph.findNode(selectedNode) != null) {
      controller.startConnection(selectedNode);
    } else {
      setState(() => _awaitingConnectionSource = true);
    }
  }

  void _handleEditSelectedButton() {
    final controller = _activeController;
    if (controller == null || widget.readOnly) return;
    final nodeId = controller.selectedNodeId;
    if (nodeId != null) {
      final node = controller.graph.findNode(nodeId);
      if (node != null) {
        _openNodeEditSheet(initialNode: node);
        return;
      }
    }
    final edgeId = controller.selectedEdgeId;
    if (edgeId != null) {
      final edge = controller.graph.findEdge(edgeId);
      if (edge != null) {
        _openEdgeEditSheet(initialEdge: edge);
        return;
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('編集したいノードまたは関係線をタップして選択してください。')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NovellogTokens.of(context);

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(tokens.spacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: NovellogErrorBanner(
              title: '相関図を読み込めませんでした',
              message: _loadError!,
              actionLabel: '再読み込み',
              onAction: reload,
            ),
          ),
        ),
      );
    }

    final controller = _activeController;
    if (controller == null || _graphs.isEmpty) {
      return _buildEmptyGraphsState(context, tokens);
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final hasActiveFilters =
            controller.searchQuery.trim().isNotEmpty ||
            controller.typeFilters.isNotEmpty ||
            controller.colorFilters.isNotEmpty ||
            controller.egoFocusNodeId != null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTopHeader(
              context: context,
              controller: controller,
              tokens: tokens,
              hasActiveFilters: hasActiveFilters,
            ),
            if (controller.hasSaveError && controller.saveErrorMessage != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  tokens.spacing.md,
                  tokens.spacing.xs,
                  tokens.spacing.md,
                  0,
                ),
                child: NovellogErrorBanner(
                  message: controller.saveErrorMessage!,
                  actionLabel: '再試行',
                  onAction: controller.flush,
                ),
              ),
            if (_showSearchBar || hasActiveFilters)
              _buildSearchAndFilterPanel(
                context: context,
                controller: controller,
                tokens: tokens,
              ),
            if (controller.isEditMode && !widget.readOnly)
              _buildEditSubToolbar(
                context: context,
                controller: controller,
                tokens: tokens,
              ),
            Expanded(
              child: _buildCanvasArea(
                context: context,
                controller: controller,
                tokens: tokens,
              ),
            ),
            if (controller.isEditMode && !widget.readOnly)
              _buildBottomEditActionBar(
                context: context,
                controller: controller,
                tokens: tokens,
              ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyGraphsState(BuildContext context, NovellogTokens tokens) {
    if (widget.readOnly) {
      return const NovellogEmptyState(
        icon: Icons.hub_outlined,
        title: '相関図はまだ作成されていません',
        message: '「人物」タブから相関図を作成すると、執筆中もここから参照できます。',
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(tokens.spacing.lg),
        child: NovellogEmptyState(
          icon: Icons.hub_outlined,
          title: '関係性・世界観相関図を作成',
          message:
              '登場人物だけでなく、組織・場所・出来事・アイテムの関係を自由に整理できます。作成データは作品フォルダ内の .novellog/graphs/ に保存され、GitHub 同期にも対応します。',
          padding: EdgeInsets.zero,
          action: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                onPressed: () => _createFromLegacyCharacters(),
                icon: const Icon(Icons.auto_awesome_outlined),
                label: const Text('既存の登場人物から作成'),
              ),
              SizedBox(height: tokens.spacing.sm),
              OutlinedButton.icon(
                onPressed: () => _createBlankGraph(),
                icon: const Icon(Icons.note_add_outlined),
                label: const Text('白紙の相関図を作成'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader({
    required BuildContext context,
    required GraphEditorController controller,
    required NovellogTokens tokens,
    required bool hasActiveFilters,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final graphList = _graphs.any((g) => g.id == controller.graph.id)
        ? _graphs
        : [controller.graph, ..._graphs];

    final editToggle = !widget.readOnly
        ? FilterChip(
            visualDensity: VisualDensity.compact,
            label: const Text('✎ 編集'),
            selected: controller.isEditMode,
            onSelected: (enabled) {
              setState(() => _awaitingConnectionSource = false);
              controller.setEditMode(enabled);
              if (!enabled) {
                controller.flush();
              }
            },
          )
        : null;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.subtleSurface,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 400;
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact
                  ? tokens.spacing.sm
                  : tokens.spacing.md,
              vertical: tokens.spacing.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.hub_outlined, size: 18, color: scheme.primary),
                    SizedBox(width: tokens.spacing.xs),
                    Expanded(
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: controller.graph.id,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            for (final item in graphList)
                              DropdownMenuItem<String>(
                                value: item.id,
                                child: Text(
                                  item.id == controller.graph.id
                                      ? controller.graph.title
                                      : item.title,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                          onChanged: (nextId) {
                            if (nextId != null) {
                              _switchGraph(nextId);
                            }
                          },
                        ),
                      ),
                    ),
                    if (!widget.readOnly && widget.controller == null)
                      PopupMenuButton<_GraphManageAction>(
                        tooltip: '相関図を管理',
                        icon: const Icon(Icons.more_horiz, size: 20),
                        onSelected: _handleManageAction,
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: _GraphManageAction.createBlank,
                            child: Text('白紙の相関図を新規作成'),
                          ),
                          PopupMenuItem(
                            value: _GraphManageAction.createFromCharacters,
                            child: Text('既存の登場人物から新規作成'),
                          ),
                          PopupMenuItem(
                            value: _GraphManageAction.duplicate,
                            child: Text('この相関図を複製'),
                          ),
                          PopupMenuItem(
                            value: _GraphManageAction.rename,
                            child: Text('名前を変更'),
                          ),
                          PopupMenuDivider(),
                          PopupMenuItem(
                            value: _GraphManageAction.delete,
                            child: Text('この相関図を削除'),
                          ),
                        ],
                      ),
                    IconButton(
                      tooltip: '検索とフィルタ',
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _showSearchBar = !_showSearchBar),
                      icon: Icon(
                        _showSearchBar || hasActiveFilters
                            ? Icons.filter_alt
                            : Icons.search,
                        size: 20,
                        color: hasActiveFilters ? scheme.primary : null,
                      ),
                    ),
                    IconButton(
                      tooltip: widget.isFullScreen ? '全画面を閉じる' : '全画面表示',
                      visualDensity: VisualDensity.compact,
                      onPressed: _toggleFullScreen,
                      icon: Icon(
                        widget.isFullScreen
                            ? Icons.close_fullscreen
                            : Icons.open_in_full,
                        size: 19,
                      ),
                    ),
                    if (!isNarrow && editToggle != null) ...[
                      SizedBox(width: tokens.spacing.xs),
                      editToggle,
                    ],
                  ],
                ),
                if (isNarrow && editToggle != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: editToggle,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchAndFilterPanel({
    required BuildContext context,
    required GraphEditorController controller,
    required NovellogTokens tokens,
  }) {
    final theme = Theme.of(context);
    final matches = controller.searchMatchedNodes;
    final hasAnyFilter =
        controller.searchQuery.trim().isNotEmpty ||
        controller.typeFilters.isNotEmpty ||
        controller.colorFilters.isNotEmpty ||
        controller.egoFocusNodeId != null;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.md,
          vertical: tokens.spacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchTextController,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: '名前・肩書き・メモで検索',
                      suffixIcon: controller.searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: '検索をクリア',
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchTextController.clear();
                                controller.setSearchQuery('');
                              },
                            )
                          : null,
                    ),
                    onChanged: controller.setSearchQuery,
                  ),
                ),
                if (hasAnyFilter) ...[
                  SizedBox(width: tokens.spacing.xs),
                  TextButton(
                    onPressed: () {
                      _searchTextController.clear();
                      controller.clearFilters();
                    },
                    child: const Text('クリア'),
                  ),
                ],
              ],
            ),
            if (matches.isNotEmpty) ...[
              SizedBox(height: tokens.spacing.xs),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Text(
                      '一致 ${matches.length} 件: ',
                      style: theme.textTheme.labelSmall,
                    ),
                    for (final matched in matches)
                      Padding(
                        padding: EdgeInsets.only(right: tokens.spacing.xs),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(matched.label),
                          onPressed: () => _focusOnNode(matched.id),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            SizedBox(height: tokens.spacing.xs),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final type in GraphNodeType.values)
                    Padding(
                      padding: EdgeInsets.only(right: tokens.spacing.xs),
                      child: FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(type.label),
                        selected: controller.typeFilters.contains(type),
                        onSelected: (_) => controller.toggleTypeFilter(type),
                      ),
                    ),
                  for (final colorKey in NovellogGraphPaletteKey.values)
                    Padding(
                      padding: EdgeInsets.only(right: tokens.spacing.xs),
                      child: FilterChip(
                        visualDensity: VisualDensity.compact,
                        avatar: CircleAvatar(
                          radius: 6,
                          backgroundColor: tokens
                              .graphColor(colorKey)
                              .foreground,
                        ),
                        label: Text(colorKey.label),
                        selected: controller.colorFilters.contains(
                          colorKey.name,
                        ),
                        onSelected: (_) =>
                            controller.toggleColorFilter(colorKey.name),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditSubToolbar({
    required BuildContext context,
    required GraphEditorController controller,
    required NovellogTokens tokens,
  }) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.sm,
          vertical: 2,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: '元に戻す',
              visualDensity: VisualDensity.compact,
              onPressed: controller.canUndo ? controller.undo : null,
              icon: const Icon(Icons.undo, size: 20),
            ),
            IconButton(
              tooltip: 'やり直す',
              visualDensity: VisualDensity.compact,
              onPressed: controller.canRedo ? controller.redo : null,
              icon: const Icon(Icons.redo, size: 20),
            ),
            PopupMenuButton<_AutoLayoutKind>(
              tooltip: '自動レイアウト',
              onSelected: (kind) {
                switch (kind) {
                  case _AutoLayoutKind.forceDirected:
                    controller.applyForceDirectedLayout();
                  case _AutoLayoutKind.radial:
                    controller.applyRadialLayout();
                }
                fitToScreen();
                widget.onGraphChanged?.call();
              },
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.sm,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.auto_fix_high_outlined, size: 18),
                    const SizedBox(width: 4),
                    Text('自動整列', style: theme.textTheme.labelMedium),
                  ],
                ),
              ),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _AutoLayoutKind.forceDirected,
                  child: Text('力学レイアウト'),
                ),
                PopupMenuItem(
                  value: _AutoLayoutKind.radial,
                  child: Text('同心円レイアウト'),
                ),
              ],
            ),
            if (controller.selectedNodeId != null)
              TextButton.icon(
                onPressed: () {
                  final node = controller.graph.findNode(
                    controller.selectedNodeId!,
                  );
                  if (node != null) {
                    _openNodeDetailSheet(node);
                  }
                },
                icon: const Icon(Icons.info_outline, size: 17),
                label: const Text('詳細・資料'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvasArea({
    required BuildContext context,
    required GraphEditorController controller,
    required NovellogTokens tokens,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brokenLinkIds = detectBrokenLinkNodeIds(
      widget.project,
      controller.visibleNodes,
    );
    final connectingFromId = controller.connectingFromNodeId;
    final connectingFromNode = connectingFromId != null
        ? controller.graph.findNode(connectingFromId)
        : null;
    final egoFocusId = controller.egoFocusNodeId;
    final selectedNodeId = controller.selectedNodeId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.hasBoundedWidth
            ? math.max(120.0, constraints.maxWidth)
            : 600.0;
        final viewportHeight = constraints.hasBoundedHeight
            ? math.max(120.0, constraints.maxHeight)
            : 480.0;
        final viewportSize = Size(viewportWidth, viewportHeight);
        _lastViewportSize = viewportSize;

        if (_needsInitialFit &&
            viewportSize.width > 0 &&
            viewportSize.height > 0) {
          _needsInitialFit = false;
          _applyTransformMatrix(
            _computeFitMatrix(viewportSize),
            fromBuild: true,
          );
        }

        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: tokens.editorCanvas,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerUp,
                  onPointerCancel: _handlePointerCancel,
                  child: InteractiveViewer(
                    constrained: false,
                    transformationController: _transformController,
                    minScale: 0.25,
                    maxScale: 3.0,
                    boundaryMargin: const EdgeInsets.all(1200),
                    panEnabled: !_isDraggingNode,
                    scaleEnabled: !_isDraggingNode,
                    child: SizedBox(
                      width: _virtualCanvasSize.width,
                      height: _virtualCanvasSize.height,
                      child: CustomPaint(
                        size: _virtualCanvasSize,
                        painter: RelationshipGraphPainter(
                          graph: controller.graph,
                          visibleNodes: controller.visibleNodes,
                          visibleEdges: controller.visibleEdges,
                          positions: controller.layout.positions,
                          canvasOrigin: _canvasOrigin,
                          scale: _currentScale,
                          tokens: tokens,
                          colorScheme: scheme,
                          textTheme: theme.textTheme,
                          selectedNodeId: controller.selectedNodeId,
                          selectedEdgeId: controller.selectedEdgeId,
                          connectingFromNodeId: connectingFromId,
                          egoFocusNodeId: egoFocusId,
                          searchQuery: controller.searchQuery,
                          brokenLinkNodeIds: brokenLinkIds,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (controller.graph.nodes.isEmpty)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: NovellogSectionCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.touch_app_outlined,
                          size: 28,
                          color: scheme.primary,
                        ),
                        SizedBox(height: tokens.spacing.sm),
                        Text(
                          'まだノードがありません',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: tokens.spacing.xs),
                        Text(
                          widget.readOnly
                              ? '編集モードで登場人物や場所・アイテムを追加できます。'
                              : '「＋ノード追加」から登場人物・組織・場所・アイテムなどを配置しましょう。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (!widget.readOnly) ...[
                          SizedBox(height: tokens.spacing.md),
                          FilledButton.tonalIcon(
                            onPressed: () {
                              controller.setEditMode(true);
                              _openNodeEditSheet();
                            },
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('最初のノードを追加'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            if (_awaitingConnectionSource || connectingFromNode != null)
              Positioned(
                top: tokens.spacing.sm,
                left: tokens.spacing.sm,
                right: tokens.spacing.sm,
                child: Material(
                  color: tokens.cardSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: tokens.radius.mediumBorderRadius,
                    side: BorderSide(color: scheme.primary, width: 1.4),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.spacing.md,
                      vertical: tokens.spacing.xs,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: tokens.spacing.sm,
                      children: [
                        Text(
                          connectingFromNode != null
                              ? '「${connectingFromNode.label}」の接続先ノードをタップしてください'
                              : '起点にするノードをタップしてください',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () {
                                final sourceId = connectingFromNode?.id;
                                setState(
                                  () => _awaitingConnectionSource = false,
                                );
                                controller.cancelConnection();
                                _openEdgeEditSheet(initialSourceId: sourceId);
                              },
                              child: const Text('一覧から選ぶ'),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(
                                  () => _awaitingConnectionSource = false,
                                );
                                controller.cancelConnection();
                              },
                              child: const Text('キャンセル'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              left: tokens.spacing.sm,
              right: tokens.spacing.sm,
              bottom: tokens.spacing.sm,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: tokens.cardSurface,
                      avatar: const Icon(Icons.center_focus_strong, size: 17),
                      label: const Text('全体を表示'),
                      onPressed: fitToScreen,
                    ),
                    if (egoFocusId != null || selectedNodeId != null) ...[
                      SizedBox(width: tokens.spacing.xs),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: tokens.cardSurface,
                        avatar: Icon(
                          egoFocusId != null ? Icons.hub : Icons.hub_outlined,
                          size: 17,
                        ),
                        label: Text(
                          egoFocusId != null ? '1ホップ絞込 ON' : '1ホップ絞込',
                        ),
                        selected: egoFocusId != null,
                        onSelected: (_) {
                          if (egoFocusId != null) {
                            controller.setEgoFocusNode(null);
                          } else if (selectedNodeId != null) {
                            controller.setEgoFocusNode(selectedNodeId);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBottomEditActionBar({
    required BuildContext context,
    required GraphEditorController controller,
    required NovellogTokens tokens,
  }) {
    final isConnecting =
        _awaitingConnectionSource || controller.connectingFromNodeId != null;
    final hasSelection =
        controller.selectedNodeId != null || controller.selectedEdgeId != null;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.subtleSurface,
        border: Border(top: BorderSide(color: tokens.hairlineBorder, width: 1)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.md,
          vertical: tokens.spacing.sm,
        ),
        child: Row(
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _openNodeEditSheet(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('＋ノード追加'),
            ),
            SizedBox(width: tokens.spacing.sm),
            isConnecting
                ? FilledButton.icon(
                    onPressed: _startTwoTapConnectionFlow,
                    icon: const Icon(Icons.link_off, size: 18),
                    label: const Text('接続を中止'),
                  )
                : OutlinedButton.icon(
                    onPressed: _startTwoTapConnectionFlow,
                    icon: const Icon(Icons.add_link, size: 18),
                    label: const Text('🔗相手と接続'),
                  ),
            SizedBox(width: tokens.spacing.sm),
            OutlinedButton.icon(
              onPressed: hasSelection ? _handleEditSelectedButton : null,
              icon: const Icon(Icons.palette_outlined, size: 18),
              label: const Text('🎨編集'),
            ),
          ],
        ),
      ),
    );
  }
}

/// エッジの曲線ジオメトリとヒット判定を保持する内部計算モデルです。
class GraphEdgeGeometry {
  /// 起点・制御点・終点および曲率オフセットを指定して生成します。
  const GraphEdgeGeometry({
    required this.edge,
    required this.startPoint,
    required this.controlPoint,
    required this.endPoint,
    required this.isCurved,
  });

  /// 対応する相関図エッジです。
  final GraphEdge edge;

  /// 起点シェイプ外周上の開始座標です。
  final Offset startPoint;

  /// 二次ベジェ曲線の制御点座標です。
  final Offset controlPoint;

  /// 終点シェイプ外周上の終了座標です。
  final Offset endPoint;

  /// 複数エッジ分離のために湾曲描画するかどうかです。
  final bool isCurved;

  /// パラメータ `t` (`0.0`〜`1.0`) における曲線上の座標を返します。
  Offset pointAt(double t) {
    if (!isCurved) {
      return Offset(
        startPoint.dx + (endPoint.dx - startPoint.dx) * t,
        startPoint.dy + (endPoint.dy - startPoint.dy) * t,
      );
    }
    final inv = 1.0 - t;
    return Offset(
      inv * inv * startPoint.dx +
          2 * inv * t * controlPoint.dx +
          t * t * endPoint.dx,
      inv * inv * startPoint.dy +
          2 * inv * t * controlPoint.dy +
          t * t * endPoint.dy,
    );
  }

  /// 指定座標からこのエッジ曲線への最短距離（近似サンプリング）を返します。
  double distanceTo(Offset point) {
    if (!isCurved) {
      return _distanceToSegment(point, startPoint, endPoint);
    }
    var minDist = double.infinity;
    var prev = startPoint;
    const steps = 12;
    for (var i = 1; i <= steps; i++) {
      final curr = pointAt(i / steps);
      final d = _distanceToSegment(point, prev, curr);
      if (d < minDist) minDist = d;
      prev = curr;
    }
    return minDist;
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq).clamp(
      0.0,
      1.0,
    );
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }
}

/// 5 種のノード形状、3 種の矢印・線種、複数エッジ分離、LOD を描画する `CustomPainter` です。
class RelationshipGraphPainter extends CustomPainter {
  /// 相関図の描画データ・テーマトークン・表示スケールを指定して生成します。
  const RelationshipGraphPainter({
    required this.graph,
    required this.visibleNodes,
    required this.visibleEdges,
    required this.positions,
    required this.canvasOrigin,
    required this.scale,
    required this.tokens,
    required this.colorScheme,
    required this.textTheme,
    this.selectedNodeId,
    this.selectedEdgeId,
    this.connectingFromNodeId,
    this.egoFocusNodeId,
    this.searchQuery = '',
    this.brokenLinkNodeIds = const {},
  });

  /// 相関図モデル全体です。
  final RelationshipGraph graph;

  /// 現在のフィルタ通過後の表示ノード一覧です。
  final List<GraphNode> visibleNodes;

  /// 現在のフィルタ通過後の表示エッジ一覧です。
  final List<GraphEdge> visibleEdges;

  /// ノード ID ごとの配置座標マップです。
  final Map<String, GraphNodePosition> positions;

  /// 仮想キャンバスにおけるグラフ原点 `(0, 0)` のオフセットです。
  final Offset canvasOrigin;

  /// 現在の拡大縮小スケール（`< 0.65` で LOD 省略を有効化）です。
  final double scale;

  /// テーマ拡張トークンです。
  final NovellogTokens tokens;

  /// Material カラースキームです。
  final ColorScheme colorScheme;

  /// テキストスタイル定義です。
  final TextTheme textTheme;

  /// 選択中のノード ID です。
  final String? selectedNodeId;

  /// 選択中のエッジ ID です。
  final String? selectedEdgeId;

  /// 2 タップ接続中の起点ノード ID です。
  final String? connectingFromNodeId;

  /// 1 ホップ絞り込みの中心ノード ID です。
  final String? egoFocusNodeId;

  /// 現在の検索クエリ文字列です。
  final String searchQuery;

  /// リンク切れ資料を持つノード ID の集合です。
  final Set<String> brokenLinkNodeIds;

  /// LOD 閾値（この倍率未満ではエッジラベルおよびサブタイトルを省略します）。
  static const double lodHideThreshold = 0.65;

  /// 形状ごとの基本ヒット半径を返します。
  static double hitRadiusForShape(GraphNodeShape shape) => switch (shape) {
    GraphNodeShape.circle => 26.0,
    GraphNodeShape.roundedRect => 28.0,
    GraphNodeShape.diamond => 30.0,
    GraphNodeShape.hexagon => 28.0,
    GraphNodeShape.stadium => 34.0,
  };

  /// ノード中心から単位方向ベクトル `unitDir` に沿った形状外周までの距離を計算します。
  static double boundaryDistanceForShape(GraphNodeShape shape, Offset unitDir) {
    final ax = unitDir.dx.abs();
    final ay = unitDir.dy.abs();
    return switch (shape) {
      GraphNodeShape.circle => 26.0,
      GraphNodeShape.diamond => 30.0 / math.max(1e-4, ax + ay),
      GraphNodeShape.roundedRect => math.min(
        ax > 1e-4 ? 27.0 / ax : 1e6,
        ay > 1e-4 ? 23.0 / ay : 1e6,
      ),
      GraphNodeShape.stadium => math.min(
        ax > 1e-4 ? 34.0 / ax : 1e6,
        ay > 1e-4 ? 21.0 / ay : 1e6,
      ),
      GraphNodeShape.hexagon => _hexagonBoundaryDistance(unitDir, 28.0),
    };
  }

  static double _hexagonBoundaryDistance(Offset unitDir, double radius) {
    final vertices = <Offset>[
      for (var i = 0; i < 6; i++)
        Offset(
          radius * math.cos(-math.pi / 2 + i * math.pi / 3),
          radius * math.sin(-math.pi / 2 + i * math.pi / 3),
        ),
    ];
    var best = radius;
    for (var i = 0; i < 6; i++) {
      final a = vertices[i];
      final b = vertices[(i + 1) % 6];
      final seg = b - a;
      final denom = unitDir.dx * seg.dy - unitDir.dy * seg.dx;
      if (denom.abs() < 1e-6) continue;
      final t = (a.dx * seg.dy - a.dy * seg.dx) / denom;
      final u = (a.dx * unitDir.dy - a.dy * unitDir.dx) / denom;
      if (t > 0 && u >= -1e-4 && u <= 1.0001 && t < best) {
        best = t;
      }
    }
    return best;
  }

  /// 複数エッジの二次ベジェ分離を含むエッジ描画ジオメトリ一覧を算出します。
  static List<GraphEdgeGeometry> computeEdgeGeometries({
    required List<GraphNode> nodes,
    required List<GraphEdge> edges,
    required Map<String, GraphNodePosition> positions,
    required Offset canvasOrigin,
  }) {
    final nodeById = <String, GraphNode>{for (final n in nodes) n.id: n};
    final edgesByPair = <(String, String), List<GraphEdge>>{};
    for (final edge in edges) {
      if (!nodeById.containsKey(edge.source) ||
          !nodeById.containsKey(edge.target)) {
        continue;
      }
      final pair = edge.source.compareTo(edge.target) < 0
          ? (edge.source, edge.target)
          : (edge.target, edge.source);
      edgesByPair.putIfAbsent(pair, () => []).add(edge);
    }

    Offset centerOf(String id) {
      final pos = positions[id];
      return Offset(
        canvasOrigin.dx + (pos?.x ?? 0.0),
        canvasOrigin.dy + (pos?.y ?? 0.0),
      );
    }

    final results = <GraphEdgeGeometry>[];
    for (final entry in edgesByPair.entries) {
      final pair = entry.key;
      final group = entry.value;
      final firstCenter = centerOf(pair.$1);
      final secondCenter = centerOf(pair.$2);
      final pairDelta = secondCenter - firstCenter;
      final pairDist = pairDelta.distance;
      if (pairDist < 1e-3) continue;

      final canonicalNormal = Offset(
        -pairDelta.dy / pairDist,
        pairDelta.dx / pairDist,
      );

      for (var i = 0; i < group.length; i++) {
        final edge = group[i];
        final sourceNode = nodeById[edge.source]!;
        final targetNode = nodeById[edge.target]!;
        final startCenter = centerOf(edge.source);
        final endCenter = centerOf(edge.target);
        final delta = endCenter - startCenter;
        final dist = delta.distance;
        if (dist < 1e-3) continue;

        final curveOffset = group.length > 1
            ? (i - (group.length - 1) / 2.0) * 40.0
            : 0.0;
        final isCurved = curveOffset.abs() > 0.1;
        final rawMid = (startCenter + endCenter) / 2.0;
        final controlPoint = rawMid + canonicalNormal * curveOffset;

        final startDirRaw = isCurved ? (controlPoint - startCenter) : delta;
        final startDir = startDirRaw.distance > 1e-3
            ? startDirRaw / startDirRaw.distance
            : delta / dist;
        final endDirRaw = isCurved ? (endCenter - controlPoint) : delta;
        final endDir = endDirRaw.distance > 1e-3
            ? endDirRaw / endDirRaw.distance
            : delta / dist;

        final startPad =
            boundaryDistanceForShape(sourceNode.shape, startDir) +
            (edge.direction == GraphEdgeDirection.bidirectional ? 4.0 : 2.5);
        final endPad =
            boundaryDistanceForShape(targetNode.shape, -endDir) +
            (edge.direction != GraphEdgeDirection.none ? 4.0 : 2.5);

        final startPoint = startCenter + startDir * startPad;
        final endPoint = endCenter - endDir * endPad;
        if ((endPoint - startPoint).distance < 6.0) continue;

        results.add(
          GraphEdgeGeometry(
            edge: edge,
            startPoint: startPoint,
            controlPoint: controlPoint,
            endPoint: endPoint,
            isCurved: isCurved,
          ),
        );
      }
    }
    return results;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (visibleNodes.isEmpty) return;

    final detailOpacity = scale < lodHideThreshold
        ? 0.0
        : ((scale - lodHideThreshold) / 0.15).clamp(0.0, 1.0);
    final normalizedQuery = searchQuery.trim().toLowerCase();
    final hasSearch = normalizedQuery.isNotEmpty;

    final edgeGeometries = computeEdgeGeometries(
      nodes: visibleNodes,
      edges: visibleEdges,
      positions: positions,
      canvasOrigin: canvasOrigin,
    );

    for (final geom in edgeGeometries) {
      _paintEdge(canvas, geom, detailOpacity: detailOpacity);
    }

    for (final node in visibleNodes) {
      final pos = positions[node.id];
      final center = Offset(
        canvasOrigin.dx + (pos?.x ?? 0.0),
        canvasOrigin.dy + (pos?.y ?? 0.0),
      );
      final isSearchMatch =
          hasSearch &&
          (node.label.toLowerCase().contains(normalizedQuery) ||
              node.subtitle.toLowerCase().contains(normalizedQuery) ||
              node.note.toLowerCase().contains(normalizedQuery) ||
              (node.linkedPath?.toLowerCase().contains(normalizedQuery) ??
                  false));
      final isDimmed = hasSearch && !isSearchMatch;

      _paintNode(
        canvas: canvas,
        node: node,
        center: center,
        isSelected: node.id == selectedNodeId,
        isConnectingSource: node.id == connectingFromNodeId,
        isEgoCenter: node.id == egoFocusNodeId,
        isPinned: pos?.pinned ?? false,
        isBrokenLink: brokenLinkNodeIds.contains(node.id),
        isSearchMatch: isSearchMatch,
        isDimmed: isDimmed,
        detailOpacity: detailOpacity,
      );
    }
  }

  void _paintEdge(
    Canvas canvas,
    GraphEdgeGeometry geom, {
    required double detailOpacity,
  }) {
    final edge = geom.edge;
    final isSelected = edge.id == selectedEdgeId;
    final isConnectedToSelectedNode =
        selectedNodeId != null && edge.connects(selectedNodeId!);
    final palette = tokens.graphColorByName(edge.color);
    final alpha = isSelected ? 1.0 : (isConnectedToSelectedNode ? 0.92 : 0.72);
    final strokeColor = palette.foreground.withValues(alpha: alpha);
    final strokeWidth = isSelected
        ? 3.0
        : (isConnectedToSelectedNode ? 2.3 : 1.75);

    if (isSelected) {
      final highlightPaint = Paint()
        ..color = palette.border.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(_buildEdgePath(geom), highlightPaint);
    }

    final basePath = _buildEdgePath(geom);
    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    switch (edge.lineStyle) {
      case GraphEdgeLineStyle.solid:
        canvas.drawPath(basePath, strokePaint);
      case GraphEdgeLineStyle.dashed:
        _drawPatternedPath(
          canvas,
          basePath,
          strokePaint,
          dashLength: 8.5,
          gapLength: 5.5,
        );
      case GraphEdgeLineStyle.dotted:
        _drawPatternedPath(
          canvas,
          basePath,
          strokePaint,
          dashLength: 1.8,
          gapLength: 5.0,
        );
    }

    // 矢印（一方向または双方向）を描画します。
    if (edge.direction == GraphEdgeDirection.forward ||
        edge.direction == GraphEdgeDirection.bidirectional) {
      final forwardTangent = geom.isCurved
          ? (geom.endPoint - geom.controlPoint)
          : (geom.endPoint - geom.startPoint);
      if (forwardTangent.distance > 1e-3) {
        _paintArrowHead(
          canvas: canvas,
          tip: geom.endPoint,
          unitDir: forwardTangent / forwardTangent.distance,
          color: strokeColor,
          size: 9.0 + strokeWidth * 0.6,
        );
      }
    }
    if (edge.direction == GraphEdgeDirection.bidirectional) {
      final reverseTangent = geom.isCurved
          ? (geom.startPoint - geom.controlPoint)
          : (geom.startPoint - geom.endPoint);
      if (reverseTangent.distance > 1e-3) {
        _paintArrowHead(
          canvas: canvas,
          tip: geom.startPoint,
          unitDir: reverseTangent / reverseTangent.distance,
          color: strokeColor,
          size: 9.0 + strokeWidth * 0.6,
        );
      }
    }

    // LOD 条件（scale >= 0.65）を満たす場合のみエッジラベルを描画します。
    if (detailOpacity <= 0.01) return;

    final hasForwardLabel = edge.label.trim().isNotEmpty;
    final hasReverseLabel =
        edge.direction == GraphEdgeDirection.bidirectional &&
        edge.reverseLabel != null &&
        edge.reverseLabel!.trim().isNotEmpty;

    if (hasReverseLabel) {
      if (hasForwardLabel) {
        _paintEdgeLabelPill(
          canvas: canvas,
          center: geom.pointAt(0.68),
          text: edge.label.trim(),
          palette: palette,
          opacity: detailOpacity,
        );
      }
      _paintEdgeLabelPill(
        canvas: canvas,
        center: geom.pointAt(0.32),
        text: edge.reverseLabel!.trim(),
        palette: palette,
        opacity: detailOpacity,
      );
    } else if (hasForwardLabel) {
      _paintEdgeLabelPill(
        canvas: canvas,
        center: geom.pointAt(0.5),
        text: edge.label.trim(),
        palette: palette,
        opacity: detailOpacity,
      );
    }
  }

  Path _buildEdgePath(GraphEdgeGeometry geom) {
    final path = Path()..moveTo(geom.startPoint.dx, geom.startPoint.dy);
    if (geom.isCurved) {
      path.quadraticBezierTo(
        geom.controlPoint.dx,
        geom.controlPoint.dy,
        geom.endPoint.dx,
        geom.endPoint.dy,
      );
    } else {
      path.lineTo(geom.endPoint.dx, geom.endPoint.dy);
    }
    return path;
  }

  void _drawPatternedPath(
    Canvas canvas,
    Path sourcePath,
    Paint paint, {
    required double dashLength,
    required double gapLength,
  }) {
    final dashedPath = Path();
    for (final metric in sourcePath.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        dashedPath.addPath(metric.extractPath(distance, next), Offset.zero);
        distance = next + gapLength;
      }
    }
    canvas.drawPath(dashedPath, paint);
  }

  void _paintArrowHead({
    required Canvas canvas,
    required Offset tip,
    required Offset unitDir,
    required Color color,
    required double size,
  }) {
    final perp = Offset(-unitDir.dy, unitDir.dx);
    final back = tip - unitDir * size;
    final left = back + perp * (size * 0.46);
    final right = back - perp * (size * 0.46);

    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(right.dx, right.dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  void _paintEdgeLabelPill({
    required Canvas canvas,
    required Offset center,
    required String text,
    required NovellogGraphColorSet palette,
    required double opacity,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: (textTheme.labelSmall ?? const TextStyle(fontSize: 11)).copyWith(
          color: palette.foreground.withValues(alpha: opacity),
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 136);

    final rect = Rect.fromCenter(
      center: center,
      width: painter.width + 12,
      height: painter.height + 5,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));

    canvas.drawRRect(
      rrect,
      Paint()..color = tokens.cardSurface.withValues(alpha: 0.92 * opacity),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = palette.border.withValues(alpha: 0.55 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  Path _buildNodeShapePath(GraphNodeShape shape, Offset center) {
    switch (shape) {
      case GraphNodeShape.circle:
        return Path()..addOval(Rect.fromCircle(center: center, radius: 26.0));
      case GraphNodeShape.roundedRect:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: 54.0, height: 46.0),
            const Radius.circular(10.0),
          ),
        );
      case GraphNodeShape.diamond:
        return Path()
          ..moveTo(center.dx, center.dy - 30.0)
          ..lineTo(center.dx + 30.0, center.dy)
          ..lineTo(center.dx, center.dy + 30.0)
          ..lineTo(center.dx - 30.0, center.dy)
          ..close();
      case GraphNodeShape.hexagon:
        final path = Path();
        for (var i = 0; i < 6; i++) {
          final angle = -math.pi / 2 + i * math.pi / 3;
          final vx = center.dx + 28.0 * math.cos(angle);
          final vy = center.dy + 28.0 * math.sin(angle);
          if (i == 0) {
            path.moveTo(vx, vy);
          } else {
            path.lineTo(vx, vy);
          }
        }
        path.close();
        return path;
      case GraphNodeShape.stadium:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: 68.0, height: 42.0),
            const Radius.circular(21.0),
          ),
        );
    }
  }

  double _shapeBottomExtent(GraphNodeShape shape) => switch (shape) {
    GraphNodeShape.circle => 26.0,
    GraphNodeShape.roundedRect => 23.0,
    GraphNodeShape.diamond => 30.0,
    GraphNodeShape.hexagon => 28.0,
    GraphNodeShape.stadium => 21.0,
  };

  void _paintNode({
    required Canvas canvas,
    required GraphNode node,
    required Offset center,
    required bool isSelected,
    required bool isConnectingSource,
    required bool isEgoCenter,
    required bool isPinned,
    required bool isBrokenLink,
    required bool isSearchMatch,
    required bool isDimmed,
    required double detailOpacity,
  }) {
    final palette = tokens.graphColorByName(node.color);
    final nodeAlpha = isDimmed ? 0.34 : 1.0;
    final shapePath = _buildNodeShapePath(node.shape, center);

    if (isSelected || isConnectingSource || isSearchMatch || isEgoCenter) {
      final ringColor = isConnectingSource
          ? colorScheme.primary
          : (isSearchMatch ? tokens.status.unsynced : palette.border);
      canvas.drawPath(
        shapePath,
        Paint()
          ..color = ringColor.withValues(alpha: 0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8.0,
      );
    }

    canvas.drawPath(
      shapePath,
      Paint()
        ..color = palette.background.withValues(alpha: nodeAlpha)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      shapePath,
      Paint()
        ..color = (isConnectingSource ? colorScheme.primary : palette.border)
            .withValues(alpha: nodeAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (isSelected || isConnectingSource) ? 2.6 : 1.6,
    );

    // アイコンまたは頭文字を描画します。
    final iconData = resolveGraphNodeIcon(node.icon);
    if (iconData != null) {
      _paintIconGlyph(
        canvas: canvas,
        center: center,
        icon: iconData,
        size: 22.0,
        color: palette.foreground.withValues(alpha: nodeAlpha),
      );
    } else {
      final chars = node.label.characters;
      final initial = chars.isEmpty ? '?' : chars.first;
      final initialPainter = TextPainter(
        text: TextSpan(
          text: initial,
          style: (textTheme.titleMedium ?? const TextStyle(fontSize: 16))
              .copyWith(
                color: palette.foreground.withValues(alpha: nodeAlpha),
                fontWeight: FontWeight.w700,
              ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      initialPainter.paint(
        canvas,
        Offset(
          center.dx - initialPainter.width / 2,
          center.dy - initialPainter.height / 2,
        ),
      );
    }

    // ピン留めインジケータバッジ（右上）を描画します。
    if (isPinned) {
      final badgeCenter = center + const Offset(20, -20);
      canvas.drawCircle(
        badgeCenter,
        8.5,
        Paint()..color = tokens.cardSurface.withValues(alpha: nodeAlpha),
      );
      canvas.drawCircle(
        badgeCenter,
        8.5,
        Paint()
          ..color = palette.border.withValues(alpha: nodeAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
      _paintIconGlyph(
        canvas: canvas,
        center: badgeCenter,
        icon: Icons.push_pin,
        size: 10.5,
        color: palette.foreground.withValues(alpha: nodeAlpha),
      );
    }

    // リンク切れ警告バッジ（左上）を描画します。
    if (isBrokenLink) {
      final badgeCenter = center + const Offset(-20, -20);
      canvas.drawCircle(
        badgeCenter,
        8.5,
        Paint()..color = tokens.status.conflict.withValues(alpha: nodeAlpha),
      );
      _paintIconGlyph(
        canvas: canvas,
        center: badgeCenter,
        icon: Icons.link_off,
        size: 10.5,
        color: Colors.white.withValues(alpha: nodeAlpha),
      );
    }

    // ノード主ラベルと（LOD 条件を満たす場合の）サブタイトルを描画します。
    final labelPainter = TextPainter(
      text: TextSpan(
        text: node.label,
        style: (textTheme.labelMedium ?? const TextStyle(fontSize: 12))
            .copyWith(
              color: colorScheme.onSurface.withValues(alpha: nodeAlpha),
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: 120);

    final labelTop = center.dy + _shapeBottomExtent(node.shape) + 5.0;
    final showSubtitle = detailOpacity > 0.01 && node.subtitle.isNotEmpty;
    TextPainter? subtitlePainter;
    if (showSubtitle) {
      subtitlePainter = TextPainter(
        text: TextSpan(
          text: node.subtitle,
          style: (textTheme.labelSmall ?? const TextStyle(fontSize: 10))
              .copyWith(
                color: colorScheme.onSurfaceVariant.withValues(
                  alpha: nodeAlpha * detailOpacity,
                ),
              ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 120);
    }

    final pillWidth =
        math.max(labelPainter.width, subtitlePainter?.width ?? 0.0) + 10.0;
    final pillHeight =
        labelPainter.height +
        (subtitlePainter != null ? subtitlePainter.height + 2.0 : 0.0) +
        4.0;
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        center.dx - pillWidth / 2,
        labelTop - 2.0,
        pillWidth,
        pillHeight,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = tokens.cardSurface.withValues(alpha: 0.88 * nodeAlpha),
    );
    labelPainter.paint(
      canvas,
      Offset(center.dx - labelPainter.width / 2, labelTop),
    );
    if (subtitlePainter != null) {
      subtitlePainter.paint(
        canvas,
        Offset(
          center.dx - subtitlePainter.width / 2,
          labelTop + labelPainter.height + 1.0,
        ),
      );
    }
  }

  void _paintIconGlyph({
    required Canvas canvas,
    required Offset center,
    required IconData icon,
    required double size,
    required Color color,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant RelationshipGraphPainter oldDelegate) =>
      oldDelegate.graph != graph ||
      oldDelegate.visibleNodes != visibleNodes ||
      oldDelegate.visibleEdges != visibleEdges ||
      oldDelegate.positions != positions ||
      oldDelegate.scale != scale ||
      oldDelegate.tokens != tokens ||
      oldDelegate.colorScheme != colorScheme ||
      oldDelegate.selectedNodeId != selectedNodeId ||
      oldDelegate.selectedEdgeId != selectedEdgeId ||
      oldDelegate.connectingFromNodeId != connectingFromNodeId ||
      oldDelegate.egoFocusNodeId != egoFocusNodeId ||
      oldDelegate.searchQuery != searchQuery ||
      oldDelegate.brokenLinkNodeIds != brokenLinkNodeIds;
}
