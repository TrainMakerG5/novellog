import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../analytics/character_graph.dart';
import 'relationship_graph_models.dart';

/// 相関図リポジトリの読み書き・パス検証で発生する例外を表します。
class GraphRepositoryException implements Exception {
  /// エラー内容を示すメッセージを指定して生成します。
  const GraphRepositoryException(this.message);

  /// ユーザーへ表示可能な日本語エラーメッセージです。
  final String message;

  @override
  String toString() => 'GraphRepositoryException: $message';
}

/// 作品リポジトリ内の `.novellog/graphs/` へ相関図データを原子的に永続化します。
class GraphRepository {
  /// 相関図リポジトリを生成します。
  const GraphRepository();

  static const String _novellogDirName = '.novellog';
  static const String _graphsDirName = 'graphs';
  static const String _graphExtension = '.graph.json';
  static const String _layoutExtension = '.layout.json';
  static const String _stagingPrefix = '.novellog-save-';

  /// 作品内の相関図一覧を読み込んで返します。未使用作品ではディレクトリを作成しません。
  List<RelationshipGraph> listGraphs(Directory project) {
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: false);
    if (graphsDir == null) return const [];

    final List<FileSystemEntity> entries;
    try {
      entries = graphsDir.listSync(followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      throw const GraphRepositoryException('相関図フォルダの一覧を読み込めませんでした。');
    }

    final graphs = <RelationshipGraph>[];
    for (final entity in entries) {
      final name = p.basename(entity.path);
      if (name.startsWith(_stagingPrefix) || !name.endsWith(_graphExtension)) {
        continue;
      }
      final graphId = name.substring(0, name.length - _graphExtension.length);
      _validateGraphId(graphId);
      final file = _resolveSafeGraphFile(graphsDir, '$graphId$_graphExtension');
      graphs.add(_readGraphFile(file, expectedGraphId: graphId));
    }

    graphs.sort((a, b) {
      final titleCmp = a.title.compareTo(b.title);
      return titleCmp != 0 ? titleCmp : a.id.compareTo(b.id);
    });
    return List.unmodifiable(graphs);
  }

  /// 指定 ID の相関図意味データを読み込みます。破損 JSON は上書きせず例外を投げます。
  RelationshipGraph loadGraph(Directory project, String graphId) {
    _validateGraphId(graphId);
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: false);
    if (graphsDir == null) {
      throw const GraphRepositoryException('指定された相関図が見つかりませんでした。');
    }
    final file = _resolveSafeGraphFile(graphsDir, '$graphId$_graphExtension');
    if (FileSystemEntity.typeSync(file.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      throw const GraphRepositoryException('指定された相関図が見つかりませんでした。');
    }
    return _readGraphFile(file, expectedGraphId: graphId);
  }

  /// 指定 ID の相関図レイアウトを読み込みます。未作成時は空レイアウトを返します。
  GraphLayout loadLayout(Directory project, String graphId) {
    _validateGraphId(graphId);
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: false);
    if (graphsDir == null) {
      return GraphLayout(graphId: graphId);
    }
    final file = _resolveSafeGraphFile(graphsDir, '$graphId$_layoutExtension');
    final entityType = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (entityType == FileSystemEntityType.notFound) {
      return GraphLayout(graphId: graphId);
    }
    if (entityType != FileSystemEntityType.file) {
      throw const GraphRepositoryException('レイアウトファイルは通常のファイルである必要があります。');
    }
    return _readLayoutFile(file, expectedGraphId: graphId);
  }

  /// 相関図の意味データを `.novellog/graphs/<id>.graph.json` へ原子的に保存します。
  void saveGraph(Directory project, RelationshipGraph graph) {
    _validateGraphId(graph.id);
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: true)!;
    final target = _resolveSafeGraphFile(
      graphsDir,
      '${graph.id}$_graphExtension',
    );
    _ensureRegularFileOrMissing(target, '相関図ファイル');
    final bytes = utf8.encode(graph.toCanonicalJsonString());
    _atomicWrite(graphsDir, target, bytes, stagingFileName: 'graph.json');
  }

  /// 相関図の座標データを `.novellog/graphs/<id>.layout.json` へ原子的に保存します。
  void saveLayout(Directory project, GraphLayout layout) {
    _validateGraphId(layout.graphId);
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: true)!;
    final target = _resolveSafeGraphFile(
      graphsDir,
      '${layout.graphId}$_layoutExtension',
    );
    _ensureRegularFileOrMissing(target, 'レイアウトファイル');
    final bytes = utf8.encode(layout.toCanonicalJsonString());
    _atomicWrite(graphsDir, target, bytes, stagingFileName: 'layout.json');
  }

  /// 新しい相関図を作成して保存し、生成された相関図モデルを返します。
  RelationshipGraph createGraph(Directory project, String title) {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const GraphRepositoryException('相関図のタイトルを入力してください。');
    }
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: true)!;
    final graphId = _allocateGraphId(graphsDir);
    final graph = RelationshipGraph(id: graphId, title: trimmedTitle);
    final layout = GraphLayout(graphId: graphId);
    saveGraph(project, graph);
    saveLayout(project, layout);
    return graph;
  }

  /// 既存の相関図とレイアウトを新しいタイトルで複製して保存します。
  RelationshipGraph duplicateGraph(
    Directory project,
    String graphId,
    String newTitle,
  ) {
    final trimmedTitle = newTitle.trim();
    if (trimmedTitle.isEmpty) {
      throw const GraphRepositoryException('複製先の相関図タイトルを入力してください。');
    }
    final sourceGraph = loadGraph(project, graphId);
    final sourceLayout = loadLayout(project, graphId);
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: true)!;
    final newGraphId = _allocateGraphId(graphsDir);

    final duplicatedGraph = sourceGraph.copyWith(
      id: newGraphId,
      title: trimmedTitle,
    );
    final duplicatedLayout = sourceLayout.copyWith(graphId: newGraphId);
    saveGraph(project, duplicatedGraph);
    saveLayout(project, duplicatedLayout);
    return duplicatedGraph;
  }

  /// 指定 ID の相関図および関連レイアウトファイルを削除します。
  void deleteGraph(Directory project, String graphId) {
    _validateGraphId(graphId);
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: false);
    if (graphsDir == null) {
      throw const GraphRepositoryException('削除対象の相関図が見つかりませんでした。');
    }

    final graphFile = _resolveSafeGraphFile(
      graphsDir,
      '$graphId$_graphExtension',
    );
    final graphType = FileSystemEntity.typeSync(
      graphFile.path,
      followLinks: false,
    );
    if (graphType == FileSystemEntityType.notFound) {
      throw const GraphRepositoryException('削除対象の相関図が見つかりませんでした。');
    }
    if (graphType != FileSystemEntityType.file) {
      throw const GraphRepositoryException('相関図ファイルは通常のファイルである必要があります。');
    }

    final layoutFile = _resolveSafeGraphFile(
      graphsDir,
      '$graphId$_layoutExtension',
    );
    final layoutType = FileSystemEntity.typeSync(
      layoutFile.path,
      followLinks: false,
    );
    if (layoutType != FileSystemEntityType.notFound &&
        layoutType != FileSystemEntityType.file) {
      throw const GraphRepositoryException('レイアウトファイルは通常のファイルである必要があります。');
    }

    try {
      graphFile.deleteSync();
      if (layoutType == FileSystemEntityType.file) {
        layoutFile.deleteSync();
      }
    } on FileSystemException {
      throw const GraphRepositoryException('相関図ファイルの削除に失敗しました。');
    }
  }

  /// 資料ファイルやフォルダの改名・移動時に、全相関図の `linkedPath` を追従更新します。
  ///
  /// 更新されたノード数を返します。相関図が存在しない場合は何も作成せず `0` を返します。
  int updateLinkedPathsOnMove(
    Directory project,
    String oldRelativePath,
    String newRelativePath, {
    bool isDirectory = false,
  }) {
    final oldPath = _normalizeAndValidateRelativePath(oldRelativePath);
    final newPath = _normalizeAndValidateRelativePath(newRelativePath);
    if (oldPath == newPath) return 0;

    final graphs = listGraphs(project);
    if (graphs.isEmpty) return 0;

    var updatedNodeCount = 0;
    for (final graph in graphs) {
      var graphChanged = false;
      final updatedNodes = <GraphNode>[];
      for (final node in graph.nodes) {
        final linked = node.linkedPath;
        if (linked == null) {
          updatedNodes.add(node);
          continue;
        }
        String? nextLinked;
        if (!isDirectory) {
          if (linked == oldPath) {
            nextLinked = newPath;
          }
        } else {
          if (linked == oldPath) {
            nextLinked = newPath;
          } else if (linked.startsWith('$oldPath/')) {
            nextLinked = '$newPath${linked.substring(oldPath.length)}';
          }
        }
        if (nextLinked != null && nextLinked != linked) {
          updatedNodes.add(node.copyWith(linkedPath: nextLinked));
          graphChanged = true;
          updatedNodeCount++;
        } else {
          updatedNodes.add(node);
        }
      }

      if (graphChanged) {
        saveGraph(
          project,
          graph.copyWith(nodes: List.unmodifiable(updatedNodes)),
        );
      }
    }
    return updatedNodeCount;
  }

  /// 既存の自動抽出相関図データ（`CharacterGraphData`）から新しい相関図を生成して保存します。
  RelationshipGraph createFromLegacyCharacterGraph(
    Directory project,
    CharacterGraphData legacyData, {
    String title = 'メイン相関図',
  }) {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const GraphRepositoryException('相関図のタイトルを入力してください。');
    }
    final graphsDir = _resolveGraphsDirectory(project, ensureExists: true)!;
    final graphId = _allocateGraphId(graphsDir);

    final nodeIdByLegacyId = <String, String>{};
    final usedNodeIds = <String>{};
    final nodes = <GraphNode>[];
    final positions = <String, GraphNodePosition>{};

    for (final legacyNode in legacyData.nodes) {
      var nodeId = GraphIds.generateNodeId();
      while (!usedNodeIds.add(nodeId)) {
        nodeId = GraphIds.generateNodeId();
      }
      nodeIdByLegacyId[legacyNode.character.id] = nodeId;

      nodes.add(
        GraphNode(
          id: nodeId,
          type: GraphNodeType.character,
          label: legacyNode.character.name,
          subtitle: legacyNode.character.aliases.join(' / '),
          note: legacyNode.character.summary,
          linkedPath: legacyNode.character.relativePath,
          shape: GraphNodeShape.circle,
          color: defaultColorForNodeType(GraphNodeType.character),
        ),
      );
      positions[nodeId] = GraphNodePosition(
        x: GraphNodePosition.roundCoordinate((legacyNode.x - 0.5) * 640.0),
        y: GraphNodePosition.roundCoordinate((legacyNode.y - 0.5) * 480.0),
        pinned: false,
      );
    }

    final usedEdgeIds = <String>{};
    final edges = <GraphEdge>[];
    for (final legacyEdge in legacyData.edges) {
      final sourceId = nodeIdByLegacyId[legacyEdge.source];
      final targetId = nodeIdByLegacyId[legacyEdge.target];
      if (sourceId == null || targetId == null || sourceId == targetId) {
        continue;
      }
      var edgeId = GraphIds.generateEdgeId();
      while (!usedEdgeIds.add(edgeId)) {
        edgeId = GraphIds.generateEdgeId();
      }

      final hasCustomLabel =
          legacyEdge.label != null && legacyEdge.label!.trim().isNotEmpty;
      final label = hasCustomLabel
          ? legacyEdge.label!.trim()
          : (legacyEdge.coOccurrenceCount > 0
                ? '共起 (${legacyEdge.coOccurrenceCount})'
                : '');
      final direction = legacyEdge.directed
          ? GraphEdgeDirection.forward
          : GraphEdgeDirection.none;
      final lineStyle = legacyEdge.isCustom
          ? GraphEdgeLineStyle.solid
          : GraphEdgeLineStyle.dashed;

      edges.add(
        GraphEdge(
          id: edgeId,
          source: sourceId,
          target: targetId,
          direction: direction,
          label: label,
          color: legacyEdge.isCustom ? 'indigo' : 'slate',
          lineStyle: lineStyle,
        ),
      );
    }

    final graph = RelationshipGraph(
      id: graphId,
      title: trimmedTitle,
      nodes: List.unmodifiable(nodes),
      edges: List.unmodifiable(edges),
    );
    final layout = GraphLayout(
      graphId: graphId,
      positions: Map.unmodifiable(positions),
    );

    saveGraph(project, graph);
    saveLayout(project, layout);
    return graph;
  }

  Directory? _resolveGraphsDirectory(
    Directory project, {
    required bool ensureExists,
  }) {
    final root = _checkProjectDirectory(project);
    final novellogDir = Directory(p.join(root.path, _novellogDirName));
    final novellogType = FileSystemEntity.typeSync(
      novellogDir.path,
      followLinks: false,
    );

    if (novellogType == FileSystemEntityType.notFound) {
      if (!ensureExists) return null;
      try {
        novellogDir.createSync();
      } on FileSystemException {
        throw const GraphRepositoryException('相関図の設定フォルダを作成できませんでした。');
      }
    } else if (novellogType != FileSystemEntityType.directory) {
      throw const GraphRepositoryException('`.novellog` は通常のフォルダである必要があります。');
    }

    final graphsDir = Directory(p.join(novellogDir.path, _graphsDirName));
    final graphsType = FileSystemEntity.typeSync(
      graphsDir.path,
      followLinks: false,
    );

    if (graphsType == FileSystemEntityType.notFound) {
      if (!ensureExists) return null;
      try {
        graphsDir.createSync();
      } on FileSystemException {
        throw const GraphRepositoryException('相関図の保存フォルダを作成できませんでした。');
      }
    } else if (graphsType != FileSystemEntityType.directory) {
      throw const GraphRepositoryException(
        '`.novellog/graphs` は通常のフォルダである必要があります。',
      );
    }

    return graphsDir;
  }

  Directory _checkProjectDirectory(Directory project) {
    final rawAbsolute = project.absolute.path;
    final normalized = p.normalize(rawAbsolute);
    if (p.split(rawAbsolute).contains('..')) {
      throw const GraphRepositoryException('不正なプロジェクトパスが指定されました。');
    }
    if (FileSystemEntity.typeSync(normalized, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const GraphRepositoryException('プロジェクトのフォルダを開けませんでした。');
    }
    return Directory(normalized);
  }

  void _validateGraphId(String graphId) {
    if (!GraphIds.isValidGraphId(graphId)) {
      throw const GraphRepositoryException('不正な相関図 ID が指定されました。');
    }
  }

  File _resolveSafeGraphFile(Directory graphsDir, String fileName) {
    final normalizedDir = p.normalize(graphsDir.path);
    final filePath = p.normalize(p.join(normalizedDir, fileName));
    if (!p.isWithin(normalizedDir, filePath) ||
        p.basename(filePath) != fileName) {
      throw const GraphRepositoryException('相関図ファイルのパスが許可範囲外です。');
    }
    return File(filePath);
  }

  void _ensureRegularFileOrMissing(File file, String label) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw GraphRepositoryException('$labelは通常のファイルである必要があります。');
    }
  }

  RelationshipGraph _readGraphFile(
    File file, {
    required String expectedGraphId,
  }) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file) {
      throw const GraphRepositoryException('相関図ファイルは通常のファイルである必要があります。');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(file.readAsBytesSync()));
      final graph = RelationshipGraph.fromJson(decoded);
      if (graph.id != expectedGraphId) {
        throw const FormatException('相関図 ID がファイル名と一致しません。');
      }
      return graph;
    } on FormatException catch (error) {
      throw GraphRepositoryException('相関図ファイルの形式が破損しています: ${error.message}');
    } on FileSystemException {
      throw const GraphRepositoryException('相関図ファイルを読み込めませんでした。');
    }
  }

  GraphLayout _readLayoutFile(File file, {required String expectedGraphId}) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file) {
      throw const GraphRepositoryException('レイアウトファイルは通常のファイルである必要があります。');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(file.readAsBytesSync()));
      final layout = GraphLayout.fromJson(decoded);
      if (layout.graphId != expectedGraphId) {
        throw const FormatException('レイアウトの相関図 ID が一致しません。');
      }
      return layout;
    } on FormatException catch (error) {
      throw GraphRepositoryException('レイアウトファイルの形式が破損しています: ${error.message}');
    } on FileSystemException {
      throw const GraphRepositoryException('レイアウトファイルを読み込めませんでした。');
    }
  }

  String _allocateGraphId(Directory graphsDir) {
    for (var attempt = 0; attempt < 32; attempt++) {
      final candidate = GraphIds.generateGraphId();
      final graphPath = p.join(graphsDir.path, '$candidate$_graphExtension');
      final layoutPath = p.join(graphsDir.path, '$candidate$_layoutExtension');
      if (FileSystemEntity.typeSync(graphPath, followLinks: false) ==
              FileSystemEntityType.notFound &&
          FileSystemEntity.typeSync(layoutPath, followLinks: false) ==
              FileSystemEntityType.notFound) {
        return candidate;
      }
    }
    throw const GraphRepositoryException('一意な相関図 ID を生成できませんでした。');
  }

  String _normalizeAndValidateRelativePath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('/') ||
        trimmed.contains(r'\') ||
        trimmed.contains('\x00')) {
      throw const GraphRepositoryException('不正な相対パスが指定されました。');
    }
    final normalized = trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    if (normalized.isEmpty) {
      throw const GraphRepositoryException('不正な相対パスが指定されました。');
    }
    for (final segment in normalized.split('/')) {
      if (segment.isEmpty || segment == '.' || segment == '..') {
        throw const GraphRepositoryException('パス逸脱を含む相対パスは指定できません。');
      }
    }
    return normalized;
  }

  void _atomicWrite(
    Directory graphsDir,
    File target,
    List<int> bytes, {
    required String stagingFileName,
  }) {
    final Directory staging;
    try {
      staging = graphsDir.createTempSync(_stagingPrefix);
    } on FileSystemException {
      throw const GraphRepositoryException('保存用の一時フォルダを作成できませんでした。');
    }
    final temporary = File(p.join(staging.path, stagingFileName));
    try {
      temporary.writeAsBytesSync(bytes, flush: true);
      temporary.renameSync(target.path);
    } on FileSystemException {
      throw const GraphRepositoryException('相関図データの保存に失敗しました。');
    } finally {
      try {
        if (FileSystemEntity.typeSync(staging.path, followLinks: false) ==
            FileSystemEntityType.directory) {
          staging.deleteSync(recursive: true);
        }
      } on FileSystemException {
        // 一時領域の掃除に失敗しても、保存処理自体の結果を優先します。
      }
    }
  }
}
