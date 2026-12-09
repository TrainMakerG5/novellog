import 'dart:convert';
import 'dart:math' as math;

/// 相関図ノードの種別を表します。
enum GraphNodeType {
  character('登場人物'),
  organization('組織・団体'),
  location('場所'),
  event('出来事'),
  item('アイテム'),
  custom('カスタム');

  const GraphNodeType(this.label);

  /// 日本語の表示名です。
  final String label;

  /// JSON シリアライズ用のキー名を返します。
  String get key => name;

  /// キー名から対応するノード種別を返します。該当しない場合は `null` です。
  static GraphNodeType? fromKey(String key) {
    for (final value in values) {
      if (value.name == key) return value;
    }
    return null;
  }
}

/// 相関図ノードの描画形状を表します。
enum GraphNodeShape {
  circle('円形'),
  roundedRect('角丸四角'),
  diamond('ひし形'),
  hexagon('六角形'),
  stadium('カプセル');

  const GraphNodeShape(this.label);

  /// 日本語の表示名です。
  final String label;

  /// JSON シリアライズ用のキー名を返します。
  String get key => name;

  /// キー名から対応する形状を返します。該当しない場合は `null` です。
  static GraphNodeShape? fromKey(String key) {
    for (final value in values) {
      if (value.name == key) return value;
    }
    return null;
  }
}

/// 相関図エッジの方向性を表します。
enum GraphEdgeDirection {
  none('方向なし'),
  forward('一方向'),
  bidirectional('双方向');

  const GraphEdgeDirection(this.label);

  /// 日本語の表示名です。
  final String label;

  /// JSON シリアライズ用のキー名を返します。
  String get key => name;

  /// キー名から対応する方向性を返します。該当しない場合は `null` です。
  static GraphEdgeDirection? fromKey(String key) {
    for (final value in values) {
      if (value.name == key) return value;
    }
    return null;
  }
}

/// 相関図エッジの線種を表します。
enum GraphEdgeLineStyle {
  solid('実線'),
  dashed('破線'),
  dotted('点線');

  const GraphEdgeLineStyle(this.label);

  /// 日本語の表示名です。
  final String label;

  /// JSON シリアライズ用のキー名を返します。
  String get key => name;

  /// キー名から対応する線種を返します。該当しない場合は `null` です。
  static GraphEdgeLineStyle? fromKey(String key) {
    for (final value in values) {
      if (value.name == key) return value;
    }
    return null;
  }
}

/// 相関図全体で利用できるセマンティックカラーパレットのキー一覧です。
const List<String> graphSemanticColorKeys = [
  'forest',
  'indigo',
  'crimson',
  'amber',
  'violet',
  'teal',
  'rose',
  'slate',
];

/// ノード種別に応じた既定の形状を返します。
GraphNodeShape defaultShapeForNodeType(GraphNodeType type) => switch (type) {
  GraphNodeType.character => GraphNodeShape.circle,
  GraphNodeType.organization => GraphNodeShape.hexagon,
  GraphNodeType.location => GraphNodeShape.diamond,
  GraphNodeType.event => GraphNodeShape.stadium,
  GraphNodeType.item => GraphNodeShape.roundedRect,
  GraphNodeType.custom => GraphNodeShape.roundedRect,
};

/// ノード種別に応じた既定のセマンティックカラーキーを返します。
String defaultColorForNodeType(GraphNodeType type) => switch (type) {
  GraphNodeType.character => 'indigo',
  GraphNodeType.organization => 'forest',
  GraphNodeType.location => 'teal',
  GraphNodeType.event => 'amber',
  GraphNodeType.item => 'violet',
  GraphNodeType.custom => 'slate',
};

/// 暗号論的乱数を用いて衝突しにくい 8 文字 Base36 ID を生成します。
class GraphIds {
  GraphIds._();

  static const String _alphabet = '0123456789abcdefghijklmnopqrstuvwxyz';
  static const int _randomLength = 8;
  static final math.Random _secureRandom = math.Random.secure();
  static final RegExp _safeGraphIdPattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$',
  );

  /// ノード用の ID（`n_` + 8 文字 Base36）を生成します。
  static String generateNodeId({math.Random? random}) =>
      _generate('n_', random: random);

  /// エッジ用の ID（`e_` + 8 文字 Base36）を生成します。
  static String generateEdgeId({math.Random? random}) =>
      _generate('e_', random: random);

  /// 相関図用の ID（`g_` + 8 文字 Base36）を生成します。
  static String generateGraphId({math.Random? random}) =>
      _generate('g_', random: random);

  /// カスタムノード種別用の ID（`t_` + 8 文字 Base36）を生成します。
  static String generateCustomTypeId({math.Random? random}) =>
      _generate('t_', random: random);

  /// 相関図ファイル名として安全な ID かどうかを判定します。
  static bool isValidGraphId(String id) => _safeGraphIdPattern.hasMatch(id);

  static String _generate(String prefix, {math.Random? random}) {
    final rng = random ?? _secureRandom;
    final buffer = StringBuffer(prefix);
    for (var i = 0; i < _randomLength; i++) {
      buffer.write(_alphabet[rng.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }
}

/// 作品ごとに定義できるカスタムノード種別を表します。
class CustomNodeTypeDefinition {
  /// カスタム種別の各項目を指定して生成します。
  const CustomNodeTypeDefinition({
    required this.id,
    required this.label,
    this.shape = GraphNodeShape.roundedRect,
    this.icon,
    this.defaultColor = 'slate',
    this.extra = const {},
  });

  /// 種別を一意に識別する ID です。
  final String id;

  /// 表示用の種別名です。
  final String label;

  /// 既定の描画形状です。
  final GraphNodeShape shape;

  /// 任意のアイコン識別子です。
  final String? icon;

  /// 既定のセマンティックカラーキーです。
  final String defaultColor;

  /// 将来拡張用の未知 JSON 項目を非破壊で保持します。
  final Map<String, dynamic> extra;

  /// 一部の項目を更新した新しいインスタンスを返します。
  CustomNodeTypeDefinition copyWith({
    String? id,
    String? label,
    GraphNodeShape? shape,
    String? icon,
    bool clearIcon = false,
    String? defaultColor,
    Map<String, dynamic>? extra,
  }) => CustomNodeTypeDefinition(
    id: id ?? this.id,
    label: label ?? this.label,
    shape: shape ?? this.shape,
    icon: clearIcon ? null : (icon ?? this.icon),
    defaultColor: defaultColor ?? this.defaultColor,
    extra: extra != null ? _cloneJsonMap(extra) : this.extra,
  );

  /// JSON マップへ変換します。
  Map<String, dynamic> toJson() => {
    ..._sortedExtra(extra),
    'id': id,
    'label': label,
    'shape': shape.key,
    if (icon != null) 'icon': icon,
    'defaultColor': defaultColor,
  };

  /// JSON オブジェクトから復元します。不正な形式の場合は `FormatException` を投げます。
  static CustomNodeTypeDefinition fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('カスタムノード種別は JSON オブジェクトで指定してください。');
    }
    final id = _requireNonEmptyString(raw, 'id');
    final label = _requireString(raw, 'label');
    final shapeRaw = raw['shape'];
    final GraphNodeShape shape;
    if (shapeRaw == null) {
      shape = GraphNodeShape.roundedRect;
    } else if (shapeRaw is String) {
      final parsed = GraphNodeShape.fromKey(shapeRaw);
      if (parsed == null) {
        throw FormatException('未知のノード形状です: $shapeRaw');
      }
      shape = parsed;
    } else {
      throw const FormatException('ノード形状の形式が不正です。');
    }

    final iconRaw = raw['icon'];
    if (iconRaw != null && iconRaw is! String) {
      throw const FormatException('アイコン指定の形式が不正です。');
    }
    final colorRaw = raw['defaultColor'];
    if (colorRaw != null && colorRaw is! String) {
      throw const FormatException('既定色の形式が不正です。');
    }

    return CustomNodeTypeDefinition(
      id: id,
      label: label,
      shape: shape,
      icon: iconRaw as String?,
      defaultColor: (colorRaw as String?) ?? 'slate',
      extra: _extractExtra(raw, const {
        'id',
        'label',
        'shape',
        'icon',
        'defaultColor',
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomNodeTypeDefinition &&
          id == other.id &&
          label == other.label &&
          shape == other.shape &&
          icon == other.icon &&
          defaultColor == other.defaultColor &&
          _jsonEquals(extra, other.extra);

  @override
  int get hashCode =>
      Object.hash(id, label, shape, icon, defaultColor, _jsonHash(extra));
}

/// 相関図上の 1 つのノードを表します。
class GraphNode {
  /// ノードの各属性を指定して生成します。
  const GraphNode({
    required this.id,
    this.type = GraphNodeType.character,
    this.customTypeId,
    required this.label,
    this.subtitle = '',
    this.note = '',
    this.linkedPath,
    this.shape = GraphNodeShape.circle,
    this.color = 'indigo',
    this.icon,
    this.extra = const {},
  });

  /// ノードを一意に識別する ID です。
  final String id;

  /// ノードの種別です。
  final GraphNodeType type;

  /// `type == GraphNodeType.custom` の場合に参照するカスタム種別 ID です。
  final String? customTypeId;

  /// ノードの主ラベルです。
  final String label;

  /// 補足や肩書きなどを表すサブタイトルです。
  final String subtitle;

  /// メモや詳細説明テキストです。
  final String note;

  /// 紐づく作品内資料のプロジェクト相対パス（スラッシュ区切り）です。
  final String? linkedPath;

  /// ノードの描画形状です。
  final GraphNodeShape shape;

  /// セマンティックカラーキーです。
  final String color;

  /// 任意のアイコン識別子です。
  final String? icon;

  /// 将来の `states` などの未知 JSON キーを非破壊で保持します。
  final Map<String, dynamic> extra;

  /// 一部の項目を変更した新しいノードを返します。
  GraphNode copyWith({
    String? id,
    GraphNodeType? type,
    String? customTypeId,
    bool clearCustomTypeId = false,
    String? label,
    String? subtitle,
    String? note,
    String? linkedPath,
    bool clearLinkedPath = false,
    GraphNodeShape? shape,
    String? color,
    String? icon,
    bool clearIcon = false,
    Map<String, dynamic>? extra,
  }) => GraphNode(
    id: id ?? this.id,
    type: type ?? this.type,
    customTypeId: clearCustomTypeId
        ? null
        : (customTypeId ?? this.customTypeId),
    label: label ?? this.label,
    subtitle: subtitle ?? this.subtitle,
    note: note ?? this.note,
    linkedPath: clearLinkedPath ? null : (linkedPath ?? this.linkedPath),
    shape: shape ?? this.shape,
    color: color ?? this.color,
    icon: clearIcon ? null : (icon ?? this.icon),
    extra: extra != null ? _cloneJsonMap(extra) : this.extra,
  );

  /// JSON マップへ変換します。
  Map<String, dynamic> toJson() => {
    ..._sortedExtra(extra),
    'id': id,
    'type': type.key,
    if (customTypeId != null) 'customTypeId': customTypeId,
    'label': label,
    if (subtitle.isNotEmpty) 'subtitle': subtitle,
    if (note.isNotEmpty) 'note': note,
    if (linkedPath != null) 'linkedPath': linkedPath,
    'shape': shape.key,
    'color': color,
    if (icon != null) 'icon': icon,
  };

  /// JSON オブジェクトからノードを復元します。不正な形式の場合は `FormatException` を投げます。
  static GraphNode fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('ノードデータは JSON オブジェクトで指定してください。');
    }
    final id = _requireNonEmptyString(raw, 'id');
    final typeRaw = raw['type'];
    final GraphNodeType type;
    if (typeRaw == null) {
      type = GraphNodeType.character;
    } else if (typeRaw is String) {
      final parsed = GraphNodeType.fromKey(typeRaw);
      if (parsed == null) {
        throw FormatException('未知のノード種別です: $typeRaw');
      }
      type = parsed;
    } else {
      throw const FormatException('ノード種別の形式が不正です。');
    }

    final customTypeIdRaw = raw['customTypeId'];
    if (customTypeIdRaw != null && customTypeIdRaw is! String) {
      throw const FormatException('customTypeId の形式が不正です。');
    }
    final label = _requireString(raw, 'label');
    final subtitle = _optionalString(raw, 'subtitle') ?? '';
    final note = _optionalString(raw, 'note') ?? '';
    final linkedPath = _optionalString(raw, 'linkedPath');

    final shapeRaw = raw['shape'];
    final GraphNodeShape shape;
    if (shapeRaw == null) {
      shape = defaultShapeForNodeType(type);
    } else if (shapeRaw is String) {
      final parsed = GraphNodeShape.fromKey(shapeRaw);
      if (parsed == null) {
        throw FormatException('未知のノード形状です: $shapeRaw');
      }
      shape = parsed;
    } else {
      throw const FormatException('ノード形状の形式が不正です。');
    }

    final color =
        _optionalString(raw, 'color') ?? defaultColorForNodeType(type);
    final icon = _optionalString(raw, 'icon');

    return GraphNode(
      id: id,
      type: type,
      customTypeId: customTypeIdRaw as String?,
      label: label,
      subtitle: subtitle,
      note: note,
      linkedPath: linkedPath,
      shape: shape,
      color: color,
      icon: icon,
      extra: _extractExtra(raw, const {
        'id',
        'type',
        'customTypeId',
        'label',
        'subtitle',
        'note',
        'linkedPath',
        'shape',
        'color',
        'icon',
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphNode &&
          id == other.id &&
          type == other.type &&
          customTypeId == other.customTypeId &&
          label == other.label &&
          subtitle == other.subtitle &&
          note == other.note &&
          linkedPath == other.linkedPath &&
          shape == other.shape &&
          color == other.color &&
          icon == other.icon &&
          _jsonEquals(extra, other.extra);

  @override
  int get hashCode => Object.hash(
    id,
    type,
    customTypeId,
    label,
    subtitle,
    note,
    linkedPath,
    shape,
    color,
    icon,
    _jsonHash(extra),
  );
}

/// 相関図上のノード間を結ぶエッジを表します。
class GraphEdge {
  /// エッジの各属性を指定して生成します。
  const GraphEdge({
    required this.id,
    required this.source,
    required this.target,
    this.direction = GraphEdgeDirection.none,
    this.label = '',
    this.reverseLabel,
    this.color = 'slate',
    this.lineStyle = GraphEdgeLineStyle.solid,
    this.note = '',
    this.extra = const {},
  });

  /// エッジを一意に識別する ID です。
  final String id;

  /// 起点ノードの ID です。
  final String source;

  /// 終点ノードの ID です。
  final String target;

  /// エッジの方向性です。
  final GraphEdgeDirection direction;

  /// 順方向（または無向時）の関係ラベルです。
  final String label;

  /// 双方向エッジ時の逆方向ラベルです。
  final String? reverseLabel;

  /// セマンティックカラーキーです。
  final String color;

  /// エッジの線種です。
  final GraphEdgeLineStyle lineStyle;

  /// メモや詳細説明テキストです。
  final String note;

  /// 将来の `states` などの未知 JSON キーを非破壊で保持します。
  final Map<String, dynamic> extra;

  /// 指定したノード ID がこのエッジの端点に含まれるかを返します。
  bool connects(String nodeId) => source == nodeId || target == nodeId;

  /// 指定した端点ノードに対する相手側のノード ID を返します。
  String otherOf(String nodeId) => source == nodeId ? target : source;

  /// 一部の項目を変更した新しいエッジを返します。
  GraphEdge copyWith({
    String? id,
    String? source,
    String? target,
    GraphEdgeDirection? direction,
    String? label,
    String? reverseLabel,
    bool clearReverseLabel = false,
    String? color,
    GraphEdgeLineStyle? lineStyle,
    String? note,
    Map<String, dynamic>? extra,
  }) => GraphEdge(
    id: id ?? this.id,
    source: source ?? this.source,
    target: target ?? this.target,
    direction: direction ?? this.direction,
    label: label ?? this.label,
    reverseLabel: clearReverseLabel
        ? null
        : (reverseLabel ?? this.reverseLabel),
    color: color ?? this.color,
    lineStyle: lineStyle ?? this.lineStyle,
    note: note ?? this.note,
    extra: extra != null ? _cloneJsonMap(extra) : this.extra,
  );

  /// JSON マップへ変換します。
  Map<String, dynamic> toJson() => {
    ..._sortedExtra(extra),
    'id': id,
    'source': source,
    'target': target,
    'direction': direction.key,
    if (label.isNotEmpty) 'label': label,
    if (reverseLabel != null) 'reverseLabel': reverseLabel,
    'color': color,
    'lineStyle': lineStyle.key,
    if (note.isNotEmpty) 'note': note,
  };

  /// JSON オブジェクトからエッジを復元します。不正な形式の場合は `FormatException` を投げます。
  static GraphEdge fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('エッジデータは JSON オブジェクトで指定してください。');
    }
    final id = _requireNonEmptyString(raw, 'id');
    final source = _requireNonEmptyString(raw, 'source');
    final target = _requireNonEmptyString(raw, 'target');

    final directionRaw = raw['direction'];
    final GraphEdgeDirection direction;
    if (directionRaw == null) {
      direction = GraphEdgeDirection.none;
    } else if (directionRaw is String) {
      final parsed = GraphEdgeDirection.fromKey(directionRaw);
      if (parsed == null) {
        throw FormatException('未知のエッジ方向です: $directionRaw');
      }
      direction = parsed;
    } else {
      throw const FormatException('エッジ方向の形式が不正です。');
    }

    final label = _optionalString(raw, 'label') ?? '';
    final reverseLabel = _optionalString(raw, 'reverseLabel');
    final color = _optionalString(raw, 'color') ?? 'slate';

    final lineStyleRaw = raw['lineStyle'];
    final GraphEdgeLineStyle lineStyle;
    if (lineStyleRaw == null) {
      lineStyle = GraphEdgeLineStyle.solid;
    } else if (lineStyleRaw is String) {
      final parsed = GraphEdgeLineStyle.fromKey(lineStyleRaw);
      if (parsed == null) {
        throw FormatException('未知の線種です: $lineStyleRaw');
      }
      lineStyle = parsed;
    } else {
      throw const FormatException('線種の形式が不正です。');
    }

    final note = _optionalString(raw, 'note') ?? '';

    return GraphEdge(
      id: id,
      source: source,
      target: target,
      direction: direction,
      label: label,
      reverseLabel: reverseLabel,
      color: color,
      lineStyle: lineStyle,
      note: note,
      extra: _extractExtra(raw, const {
        'id',
        'source',
        'target',
        'direction',
        'label',
        'reverseLabel',
        'color',
        'lineStyle',
        'note',
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphEdge &&
          id == other.id &&
          source == other.source &&
          target == other.target &&
          direction == other.direction &&
          label == other.label &&
          reverseLabel == other.reverseLabel &&
          color == other.color &&
          lineStyle == other.lineStyle &&
          note == other.note &&
          _jsonEquals(extra, other.extra);

  @override
  int get hashCode => Object.hash(
    id,
    source,
    target,
    direction,
    label,
    reverseLabel,
    color,
    lineStyle,
    note,
    _jsonHash(extra),
  );
}

/// 相関図の意味データ全体（`.graph.json`）を表す不変モデルです。
class RelationshipGraph {
  /// 相関図のメタデータ、カスタム種別、ノード、エッジを指定して生成します。
  const RelationshipGraph({
    this.schemaVersion = currentSchemaVersion,
    required this.id,
    required this.title,
    this.customTypes = const [],
    this.nodes = const [],
    this.edges = const [],
    this.extra = const {},
  });

  /// 現行の相関図スキーマバージョンです。
  static const int currentSchemaVersion = 1;

  /// スキーマバージョンです。
  final int schemaVersion;

  /// 相関図を一意に識別する ID です。
  final String id;

  /// 相関図の表示タイトルです。
  final String title;

  /// この相関図で定義されたカスタムノード種別の一覧です。
  final List<CustomNodeTypeDefinition> customTypes;

  /// 相関図に含まれるノード一覧です。
  final List<GraphNode> nodes;

  /// 相関図に含まれるエッジ一覧です。
  final List<GraphEdge> edges;

  /// 将来拡張用の未知 JSON 項目を非破壊で保持します。
  final Map<String, dynamic> extra;

  /// 指定 ID のノードを検索して返します。見つからない場合は `null` です。
  GraphNode? findNode(String nodeId) {
    for (final node in nodes) {
      if (node.id == nodeId) return node;
    }
    return null;
  }

  /// 指定 ID のエッジを検索して返します。見つからない場合は `null` です。
  GraphEdge? findEdge(String edgeId) {
    for (final edge in edges) {
      if (edge.id == edgeId) return edge;
    }
    return null;
  }

  /// 指定 ID のカスタム種別定義を返します。見つからない場合は `null` です。
  CustomNodeTypeDefinition? findCustomType(String customTypeId) {
    for (final definition in customTypes) {
      if (definition.id == customTypeId) return definition;
    }
    return null;
  }

  /// 指定したノードに接続するエッジ一覧を返します。
  List<GraphEdge> edgesForNode(String nodeId) =>
      edges.where((edge) => edge.connects(nodeId)).toList();

  /// 一部の項目を変更した新しい相関図インスタンスを返します。
  RelationshipGraph copyWith({
    int? schemaVersion,
    String? id,
    String? title,
    List<CustomNodeTypeDefinition>? customTypes,
    List<GraphNode>? nodes,
    List<GraphEdge>? edges,
    Map<String, dynamic>? extra,
  }) => RelationshipGraph(
    schemaVersion: schemaVersion ?? this.schemaVersion,
    id: id ?? this.id,
    title: title ?? this.title,
    customTypes: customTypes ?? this.customTypes,
    nodes: nodes ?? this.nodes,
    edges: edges ?? this.edges,
    extra: extra != null ? _cloneJsonMap(extra) : this.extra,
  );

  /// ID 昇順に整列した正規化 JSON マップへ変換します。
  Map<String, dynamic> toJson() {
    final sortedCustomTypes = [...customTypes]
      ..sort((a, b) => a.id.compareTo(b.id));
    final sortedNodes = [...nodes]..sort((a, b) => a.id.compareTo(b.id));
    final sortedEdges = [...edges]..sort((a, b) => a.id.compareTo(b.id));
    return {
      ..._sortedExtra(extra),
      'schemaVersion': schemaVersion,
      'id': id,
      'title': title,
      if (sortedCustomTypes.isNotEmpty)
        'customTypes': [for (final item in sortedCustomTypes) item.toJson()],
      'nodes': [for (final node in sortedNodes) node.toJson()],
      'edges': [for (final edge in sortedEdges) edge.toJson()],
    };
  }

  /// 2 スペースインデント＋末尾改行付きの正規化 JSON 文字列を返します。
  String toCanonicalJsonString() =>
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  /// JSON オブジェクトから相関図モデルを復元します。不正な形式の場合は `FormatException` を投げます。
  static RelationshipGraph fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('相関図データは JSON オブジェクトで指定してください。');
    }
    final versionRaw = raw['schemaVersion'];
    if (versionRaw is! int || versionRaw != currentSchemaVersion) {
      throw const FormatException('対応していない相関図データのバージョンです。');
    }
    final id = _requireNonEmptyString(raw, 'id');
    final title = _requireString(raw, 'title');

    final customTypes = <CustomNodeTypeDefinition>[];
    final rawCustomTypes = raw['customTypes'];
    if (rawCustomTypes != null) {
      if (rawCustomTypes is! List) {
        throw const FormatException('customTypes は JSON 配列で指定してください。');
      }
      for (final item in rawCustomTypes) {
        customTypes.add(CustomNodeTypeDefinition.fromJson(item));
      }
    }

    final nodes = <GraphNode>[];
    final rawNodes = raw['nodes'];
    if (rawNodes is! List) {
      throw const FormatException('nodes は JSON 配列で指定してください。');
    }
    for (final item in rawNodes) {
      nodes.add(GraphNode.fromJson(item));
    }

    final edges = <GraphEdge>[];
    final rawEdges = raw['edges'];
    if (rawEdges is! List) {
      throw const FormatException('edges は JSON 配列で指定してください。');
    }
    for (final item in rawEdges) {
      edges.add(GraphEdge.fromJson(item));
    }

    return RelationshipGraph(
      schemaVersion: versionRaw,
      id: id,
      title: title,
      customTypes: List.unmodifiable(customTypes),
      nodes: List.unmodifiable(nodes),
      edges: List.unmodifiable(edges),
      extra: _extractExtra(raw, const {
        'schemaVersion',
        'id',
        'title',
        'customTypes',
        'nodes',
        'edges',
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RelationshipGraph &&
          schemaVersion == other.schemaVersion &&
          id == other.id &&
          title == other.title &&
          _listEquals(customTypes, other.customTypes) &&
          _listEquals(nodes, other.nodes) &&
          _listEquals(edges, other.edges) &&
          _jsonEquals(extra, other.extra);

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    id,
    title,
    Object.hashAll(customTypes),
    Object.hashAll(nodes),
    Object.hashAll(edges),
    _jsonHash(extra),
  );
}

/// 1 つのノードのキャンバス配置座標と固定状態を表します。
class GraphNodePosition {
  /// X 座標、Y 座標、ピン留め状態を指定して生成します。
  const GraphNodePosition({
    required this.x,
    required this.y,
    this.pinned = false,
  });

  /// キャンバス上の X 座標です。
  final double x;

  /// キャンバス上の Y 座標です。
  final double y;

  /// 自動レイアウトで位置を固定するかどうかです。
  final bool pinned;

  /// Git 差分を安定させるため、座標値を最も近い `0.5` 刻みへ丸めます。
  static double roundCoordinate(double value) {
    if (!value.isFinite) return 0.0;
    final rounded = (value * 2.0).round() / 2.0;
    return rounded == 0.0 ? 0.0 : rounded;
  }

  /// 座標を `0.5` 刻みに丸めた新しいインスタンスを返します。
  GraphNodePosition rounded() => GraphNodePosition(
    x: roundCoordinate(x),
    y: roundCoordinate(y),
    pinned: pinned,
  );

  /// 一部の項目を変更した新しい配置情報を返します。
  GraphNodePosition copyWith({double? x, double? y, bool? pinned}) =>
      GraphNodePosition(
        x: x ?? this.x,
        y: y ?? this.y,
        pinned: pinned ?? this.pinned,
      );

  /// `0.5` 単位へ丸めた JSON マップへ変換します。
  Map<String, dynamic> toJson() => {
    'x': roundCoordinate(x),
    'y': roundCoordinate(y),
    'pinned': pinned,
  };

  /// JSON オブジェクトから配置情報を復元します。不正な形式の場合は `FormatException` を投げます。
  static GraphNodePosition fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('ノード座標は JSON オブジェクトで指定してください。');
    }
    final rawX = raw['x'];
    final rawY = raw['y'];
    if (rawX is! num || !rawX.isFinite || rawY is! num || !rawY.isFinite) {
      throw const FormatException('ノード座標の数値が不正です。');
    }
    final rawPinned = raw['pinned'];
    if (rawPinned != null && rawPinned is! bool) {
      throw const FormatException('pinned フラグの形式が不正です。');
    }
    return GraphNodePosition(
      x: rawX.toDouble(),
      y: rawY.toDouble(),
      pinned: (rawPinned as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphNodePosition &&
          x == other.x &&
          y == other.y &&
          pinned == other.pinned;

  @override
  int get hashCode => Object.hash(x, y, pinned);
}

/// 相関図のノード座標マップ（`.layout.json`）を表す不変モデルです。
class GraphLayout {
  /// 相関図 ID とノードごとの座標マップを指定して生成します。
  const GraphLayout({
    this.schemaVersion = currentSchemaVersion,
    required this.graphId,
    this.positions = const {},
    this.extra = const {},
  });

  /// 現行のレイアウトスキーマバージョンです。
  static const int currentSchemaVersion = 1;

  /// スキーマバージョンです。
  final int schemaVersion;

  /// 対応する相関図の ID です。
  final String graphId;

  /// ノード ID をキーとした配置座標マップです。
  final Map<String, GraphNodePosition> positions;

  /// 将来拡張用の未知 JSON 項目を非破壊で保持します。
  final Map<String, dynamic> extra;

  /// 一部の項目を変更した新しいレイアウトインスタンスを返します。
  GraphLayout copyWith({
    int? schemaVersion,
    String? graphId,
    Map<String, GraphNodePosition>? positions,
    Map<String, dynamic>? extra,
  }) => GraphLayout(
    schemaVersion: schemaVersion ?? this.schemaVersion,
    graphId: graphId ?? this.graphId,
    positions: positions != null
        ? Map<String, GraphNodePosition>.unmodifiable(positions)
        : this.positions,
    extra: extra != null ? _cloneJsonMap(extra) : this.extra,
  );

  /// `positions` のキーを `nodeId` 昇順へ整列した正規化 JSON マップを返します。
  Map<String, dynamic> toJson() {
    final sortedNodeIds = positions.keys.toList()..sort();
    return {
      ..._sortedExtra(extra),
      'schemaVersion': schemaVersion,
      'graphId': graphId,
      'positions': {
        for (final nodeId in sortedNodeIds) nodeId: positions[nodeId]!.toJson(),
      },
    };
  }

  /// 2 スペースインデント＋末尾改行付きの正規化 JSON 文字列を返します。
  String toCanonicalJsonString() =>
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  /// JSON オブジェクトからレイアウト情報を復元します。不正な形式の場合は `FormatException` を投げます。
  static GraphLayout fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('レイアウトデータは JSON オブジェクトで指定してください。');
    }
    final versionRaw = raw['schemaVersion'];
    if (versionRaw is! int || versionRaw != currentSchemaVersion) {
      throw const FormatException('対応していないレイアウトデータのバージョンです。');
    }
    final graphId = _requireNonEmptyString(raw, 'graphId');

    final rawPositions = raw['positions'];
    if (rawPositions is! Map<String, dynamic>) {
      throw const FormatException('positions は JSON オブジェクトで指定してください。');
    }
    final positions = <String, GraphNodePosition>{};
    for (final entry in rawPositions.entries) {
      if (entry.key.trim().isEmpty) {
        throw const FormatException('positions のノード ID が空です。');
      }
      positions[entry.key] = GraphNodePosition.fromJson(entry.value);
    }

    return GraphLayout(
      schemaVersion: versionRaw,
      graphId: graphId,
      positions: Map<String, GraphNodePosition>.unmodifiable(positions),
      extra: _extractExtra(raw, const {
        'schemaVersion',
        'graphId',
        'positions',
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphLayout &&
          schemaVersion == other.schemaVersion &&
          graphId == other.graphId &&
          _mapEquals(positions, other.positions) &&
          _jsonEquals(extra, other.extra);

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    graphId,
    _mapHash(positions),
    _jsonHash(extra),
  );
}

String _requireString(Map<String, dynamic> raw, String key) {
  final value = raw[key];
  if (value is! String) {
    throw FormatException('必須文字列項目 "$key" が不正です。');
  }
  return value;
}

String _requireNonEmptyString(Map<String, dynamic> raw, String key) {
  final value = _requireString(raw, key);
  if (value.trim().isEmpty) {
    throw FormatException('必須項目 "$key" が空です。');
  }
  return value;
}

String? _optionalString(Map<String, dynamic> raw, String key) {
  final value = raw[key];
  if (value == null) return null;
  if (value is! String) {
    throw FormatException('文字列項目 "$key" の形式が不正です。');
  }
  return value;
}

Map<String, dynamic> _extractExtra(
  Map<String, dynamic> raw,
  Set<String> knownKeys,
) {
  final extra = <String, dynamic>{};
  for (final entry in raw.entries) {
    if (!knownKeys.contains(entry.key)) {
      extra[entry.key] = _cloneJsonValue(entry.value);
    }
  }
  return extra.isEmpty ? const {} : Map<String, dynamic>.unmodifiable(extra);
}

Map<String, dynamic> _cloneJsonMap(Map<String, dynamic> source) {
  if (source.isEmpty) return const {};
  return Map<String, dynamic>.unmodifiable({
    for (final entry in source.entries) entry.key: _cloneJsonValue(entry.value),
  });
}

Object? _cloneJsonValue(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key.toString(): _cloneJsonValue(entry.value),
    });
  }
  if (value is List) {
    return List<dynamic>.unmodifiable([
      for (final item in value) _cloneJsonValue(item),
    ]);
  }
  return value;
}

Map<String, dynamic> _sortedExtra(Map<String, dynamic> extra) {
  if (extra.isEmpty) return const {};
  final keys = extra.keys.toList()..sort();
  return {for (final key in keys) key: extra[key]};
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

int _mapHash<K, V>(Map<K, V> map) {
  final keys = map.keys.toList()
    ..sort((a, b) => a.toString().compareTo(b.toString()));
  return Object.hashAll([for (final key in keys) Object.hash(key, map[key])]);
}

bool _jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_jsonEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int _jsonHash(Object? value) {
  if (value is Map) {
    final keys = value.keys.toList()
      ..sort((a, b) => a.toString().compareTo(b.toString()));
    return Object.hashAll([
      for (final key in keys) Object.hash(key, _jsonHash(value[key])),
    ]);
  }
  if (value is List) {
    return Object.hashAll([for (final item in value) _jsonHash(item)]);
  }
  return value.hashCode;
}
