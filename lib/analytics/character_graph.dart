import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../project/project_config.dart';

/// 登場人物ファイルから抽出した基本情報を表します。
class CharacterProfile {
  /// 登場人物の識別子、ファイル情報、名前、別名、概要を指定して生成します。
  const CharacterProfile({
    required this.id,
    required this.file,
    required this.relativePath,
    required this.name,
    this.aliases = const [],
    this.summary = '',
  });

  /// 登場人物フォルダ内での一意な相対パス（スラッシュ区切り）です。
  final String id;

  /// 読み込み元の登場人物ファイルです。
  final File file;

  /// プロジェクト直下からの相対パス（スラッシュ区切り）です。
  final String relativePath;

  /// 先頭の `# 見出し` または拡張子を除いたファイル名から得た人物名です。
  final String name;

  /// `別名:` / `呼び名:` 行から抽出した別名・呼称の一覧です。
  final List<String> aliases;

  /// 見出し・別名行を除いた人物の概要テキストです。
  final String summary;

  /// 本文検索の対象とする名前および別名の一覧を返します。
  List<String> get searchTerms => [name, ...aliases];
}

/// 特定の原稿ファイル内における登場人物の出現記録です。
class CharacterFileAppearance {
  /// 相対パスと出現回数を指定して生成します。
  const CharacterFileAppearance({
    required this.relativePath,
    required this.mentionCount,
  });

  /// プロジェクト直下からの原稿ファイル相対パス（スラッシュ区切り）です。
  final String relativePath;

  /// その原稿ファイル内での登場回数です。
  final int mentionCount;
}

/// ユーザーが追加・編集したカスタム関係エッジを表します。
class CustomCharacterRelation {
  /// 関係 ID、起点、対象、ラベル、向きを指定して生成します。
  const CustomCharacterRelation({
    required this.id,
    required this.source,
    required this.target,
    required this.label,
    this.directed = false,
  });

  /// 永続化・編集・削除で一意に識別するための ID です。
  final String id;

  /// 起点となる登場人物の ID です。
  final String source;

  /// 対象となる登場人物の ID です。
  final String target;

  /// 関係を表すラベル文字列です。
  final String label;

  /// `source` から `target` への向きを持つ関係かどうかです。
  final bool directed;

  /// 一部の項目を変更した新しいインスタンスを返します。
  CustomCharacterRelation copyWith({
    String? id,
    String? source,
    String? target,
    String? label,
    bool? directed,
  }) => CustomCharacterRelation(
    id: id ?? this.id,
    source: source ?? this.source,
    target: target ?? this.target,
    label: label ?? this.label,
    directed: directed ?? this.directed,
  );

  /// JSON 保存用のマップへ変換します。
  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'target': target,
    'label': label,
    'directed': directed,
  };

  /// JSON オブジェクトから復元します。不正な形式の場合は `null` を返します。
  static CustomCharacterRelation? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id'];
    final source = raw['source'];
    final target = raw['target'];
    final label = raw['label'];
    final directed = raw['directed'];
    if (id is! String ||
        source is! String ||
        target is! String ||
        label is! String ||
        directed is! bool) {
      return null;
    }
    final trimmedId = id.trim();
    final trimmedSource = source.trim();
    final trimmedTarget = target.trim();
    final trimmedLabel = label.trim();
    if (trimmedId.isEmpty ||
        trimmedSource.isEmpty ||
        trimmedTarget.isEmpty ||
        trimmedSource == trimmedTarget ||
        trimmedLabel.isEmpty) {
      return null;
    }
    return CustomCharacterRelation(
      id: trimmedId,
      source: trimmedSource,
      target: trimmedTarget,
      label: trimmedLabel,
      directed: directed,
    );
  }
}

/// 相関図の操作で発生する、入力不備や保存失敗を表す例外です。
class CharacterGraphException implements Exception {
  /// ユーザーへ表示するメッセージを指定して生成します。
  const CharacterGraphException(this.message);

  /// エラー内容を表す日本語メッセージです。
  final String message;

  @override
  String toString() => 'CharacterGraphException: $message';
}

/// 自動共起とカスタム関係を統合した相関図上のエッジを表します。
class CharacterGraphEdge {
  /// 接続情報・ラベル・向き・共起回数・強さを指定して生成します。
  const CharacterGraphEdge({
    required this.source,
    required this.target,
    this.label,
    this.directed = false,
    this.coOccurrenceCount = 0,
    required this.strength,
    this.customRelationId,
  });

  /// 起点となる登場人物の ID です。
  final String source;

  /// 対象となる登場人物の ID です。
  final String target;

  /// カスタム関係に付けられたラベルです。自動検出のみの場合は `null` です。
  final String? label;

  /// `source` から `target` への矢印として描画するかどうかです。
  final bool directed;

  /// 同一段落での共起回数です。カスタム関係のみの場合は `0` になります。
  final int coOccurrenceCount;

  /// 描画の太さやレイアウト引力に使う `0.0`〜`1.0` の関係強さです。
  final double strength;

  /// 元になったカスタム関係の ID です。自動検出のみの場合は `null` です。
  final String? customRelationId;

  /// カスタム関係が設定されているかどうかを返します。
  bool get isCustom => customRelationId != null;

  /// 原稿の共起から自動検出された情報を含むかどうかを返します。
  bool get isAutoDetected => coOccurrenceCount > 0;

  /// 指定した登場人物が端点に含まれるかどうかを返します。
  bool connects(String characterId) =>
      source == characterId || target == characterId;

  /// 指定した登場人物の相手側 ID を返します。
  String otherOf(String characterId) => source == characterId ? target : source;
}

/// レイアウト計算後の座標と統計情報を保持する相関図ノードです。
class PositionedCharacterNode {
  /// 人物情報・登場統計・正規化座標を指定して生成します。
  const PositionedCharacterNode({
    required this.character,
    required this.mentionCount,
    required this.appearingFiles,
    required this.x,
    required this.y,
  });

  /// 登場人物の基本情報です。
  final CharacterProfile character;

  /// 原稿全体での合計登場回数です。
  final int mentionCount;

  /// 登場した原稿ファイルとファイル別の登場回数の一覧です。
  final List<CharacterFileAppearance> appearingFiles;

  /// `0.0`〜`1.0` に正規化された配置 X 座標です。
  final double x;

  /// `0.0`〜`1.0` に正規化された配置 Y 座標です。
  final double y;
}

/// 登場人物相関図の解析・統合・レイアウト結果をまとめたモデルです。
class CharacterGraphData {
  /// 解析結果の各項目を指定して生成します。
  const CharacterGraphData({
    required this.hasCharactersDirectory,
    required this.charactersDirectoryPath,
    required this.nodes,
    required this.edges,
    required this.customRelations,
    required this.scannedManuscriptCount,
    required this.skippedFileCount,
  });

  /// `DirectoryRole.characters` のフォルダが存在したかどうかです。
  final bool hasCharactersDirectory;

  /// 解決された登場人物フォルダのプロジェクト内相対パスです。
  final String? charactersDirectoryPath;

  /// 配置済みの登場人物ノード一覧です。
  final List<PositionedCharacterNode> nodes;

  /// 自動共起とカスタム関係を統合したエッジ一覧です。
  final List<CharacterGraphEdge> edges;

  /// 作品に対して保存されているカスタム関係一覧です。
  final List<CustomCharacterRelation> customRelations;

  /// 走査できた原稿ファイル数です。
  final int scannedManuscriptCount;

  /// 読み込み不能や UTF-8 不正等でスキップしたファイル数です。
  final int skippedFileCount;

  /// ノードが 1 件もないかどうかを返します。
  bool get isEmpty => nodes.isEmpty;

  /// 指定 ID のノードを返します。見つからない場合は `null` を返します。
  PositionedCharacterNode? findNode(String id) {
    for (final node in nodes) {
      if (node.character.id == id) return node;
    }
    return null;
  }

  /// 指定した登場人物に接続するすべてのエッジを返します。
  List<CharacterGraphEdge> edgesFor(String characterId) =>
      edges.where((edge) => edge.connects(characterId)).toList();
}

/// カスタム人物関係を作品フォルダ外のアプリメタデータ JSON へ永続化します。
class CustomRelationStore {
  /// メタデータ保存ルートを指定してストアを生成します。
  CustomRelationStore(Directory metadataRoot)
    : metadataRoot = Directory(p.normalize(metadataRoot.absolute.path));

  /// アプリのローカルメタデータ保存先ディレクトリです。
  final Directory metadataRoot;

  static const String _fileName = 'character_relations.json';
  static const String _stagingPrefix = '.novellog-rel-';

  File get _storeFile => File(p.join(metadataRoot.path, _fileName));

  /// 指定した作品に紐づくカスタム関係一覧を読み込みます。
  List<CustomCharacterRelation> loadForProject(Directory project) {
    final all = _readAll();
    final list = all[_projectKey(project)];
    if (list == null || list.isEmpty) return const [];
    return List.unmodifiable(list);
  }

  /// 指定した作品に新しいカスタム関係を追加して保存します。
  CustomCharacterRelation addRelation(
    Directory project, {
    required String source,
    required String target,
    required String label,
    bool directed = false,
  }) {
    final normalized = _validateInputs(
      source: source,
      target: target,
      label: label,
    );
    final all = _readAll();
    final key = _projectKey(project);
    final current = List<CustomCharacterRelation>.from(all[key] ?? const []);
    final created = CustomCharacterRelation(
      id: _nextId(current),
      source: normalized.source,
      target: normalized.target,
      label: normalized.label,
      directed: directed,
    );
    current.add(created);
    all[key] = current;
    _writeAll(all);
    return created;
  }

  /// 既存のカスタム関係を更新して保存します。
  CustomCharacterRelation updateRelation(
    Directory project,
    CustomCharacterRelation updated,
  ) {
    final normalized = _validateInputs(
      source: updated.source,
      target: updated.target,
      label: updated.label,
    );
    final all = _readAll();
    final key = _projectKey(project);
    final current = List<CustomCharacterRelation>.from(all[key] ?? const []);
    final index = current.indexWhere((item) => item.id == updated.id);
    if (index < 0) {
      throw const CharacterGraphException('対象の関係データが見つかりませんでした。');
    }
    final saved = CustomCharacterRelation(
      id: updated.id,
      source: normalized.source,
      target: normalized.target,
      label: normalized.label,
      directed: updated.directed,
    );
    current[index] = saved;
    all[key] = current;
    _writeAll(all);
    return saved;
  }

  /// 指定 ID のカスタム関係を削除して保存します。削除できた場合は `true` を返します。
  bool removeRelation(Directory project, String relationId) {
    final all = _readAll();
    final key = _projectKey(project);
    final current = List<CustomCharacterRelation>.from(all[key] ?? const []);
    final before = current.length;
    current.removeWhere((item) => item.id == relationId);
    if (current.length == before) return false;
    if (current.isEmpty) {
      all.remove(key);
    } else {
      all[key] = current;
    }
    _writeAll(all);
    return true;
  }

  /// 指定した作品のカスタム関係一覧を丸ごと置き換えて保存します。
  void replaceForProject(
    Directory project,
    List<CustomCharacterRelation> relations,
  ) {
    final all = _readAll();
    final key = _projectKey(project);
    if (relations.isEmpty) {
      all.remove(key);
    } else {
      all[key] = List<CustomCharacterRelation>.from(relations);
    }
    _writeAll(all);
  }

  static ({String source, String target, String label}) _validateInputs({
    required String source,
    required String target,
    required String label,
  }) {
    final trimmedSource = source.trim();
    final trimmedTarget = target.trim();
    final trimmedLabel = label.trim();
    if (trimmedSource.isEmpty || trimmedTarget.isEmpty) {
      throw const CharacterGraphException('関係を設定する登場人物を選択してください。');
    }
    if (trimmedSource == trimmedTarget) {
      throw const CharacterGraphException('同じ登場人物同士には関係を設定できません。');
    }
    if (trimmedLabel.isEmpty) {
      throw const CharacterGraphException('関係ラベルを入力してください。');
    }
    return (source: trimmedSource, target: trimmedTarget, label: trimmedLabel);
  }

  static String _nextId(List<CustomCharacterRelation> existing) {
    var maxNumber = 0;
    for (final relation in existing) {
      final match = RegExp(r'^rel-(\d+)$').firstMatch(relation.id);
      if (match != null) {
        final value = int.tryParse(match.group(1)!) ?? 0;
        if (value > maxNumber) maxNumber = value;
      }
    }
    return 'rel-${maxNumber + 1}';
  }

  Map<String, List<CustomCharacterRelation>> _readAll() {
    try {
      if (FileSystemEntity.typeSync(_storeFile.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return {};
      }
      final decoded = jsonDecode(_storeFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return {};
      final rawProjects = decoded['projects'];
      if (rawProjects is! Map<String, dynamic>) return {};

      final result = <String, List<CustomCharacterRelation>>{};
      for (final entry in rawProjects.entries) {
        final rawList = entry.value;
        if (rawList is! List) continue;
        final items = rawList
            .map(CustomCharacterRelation.fromJson)
            .whereType<CustomCharacterRelation>()
            .toList();
        if (items.isNotEmpty) {
          result[entry.key] = items;
        }
      }
      return result;
    } on FormatException {
      return {};
    } on FileSystemException {
      return {};
    }
  }

  void _writeAll(Map<String, List<CustomCharacterRelation>> data) {
    metadataRoot.createSync(recursive: true);
    final payload = {
      'schemaVersion': 1,
      'projects': {
        for (final entry in data.entries)
          entry.key: entry.value.map((item) => item.toJson()).toList(),
      },
    };
    final bytes = utf8.encode(
      '${const JsonEncoder.withIndent('  ').convert(payload)}\n',
    );
    final staging = metadataRoot.createTempSync(_stagingPrefix);
    try {
      final temporary = File(p.join(staging.path, 'relations.json'));
      temporary.writeAsBytesSync(bytes, flush: true);
      temporary.renameSync(_storeFile.path);
    } finally {
      try {
        if (staging.existsSync()) {
          staging.deleteSync(recursive: true);
        }
      } on FileSystemException {
        // 一時領域の掃除に失敗しても保存自体の完了は維持します。
      }
    }
  }

  static String _projectKey(Directory project) {
    final normalized = p.normalize(project.absolute.path);
    final base = p.basename(normalized);
    return base.isEmpty ? normalized : base;
  }
}

/// 円周初期配置と Fruchterman-Reingold 力学モデルにより決定的な座標を算出します。
class CharacterGraphLayout {
  static const double _margin = 0.12;

  /// ノード ID 一覧とエッジ一覧から `0.0`〜`1.0` の正規化座標を決定的に計算します。
  static List<({String id, double x, double y})> compute({
    required List<String> nodeIds,
    required List<({String source, String target, double strength})> edges,
    int iterations = 80,
  }) {
    final sortedIds = [...nodeIds]..sort();
    final n = sortedIds.length;
    if (n == 0) return const [];
    if (n == 1) {
      return [(id: sortedIds.first, x: 0.5, y: 0.5)];
    }

    final indexById = <String, int>{
      for (var i = 0; i < n; i++) sortedIds[i]: i,
    };

    // 同一ペアの重複エッジを統合し、レイアウト引力の二重適用を防ぎます。
    final undirectedEdges = <(int, int), double>{};
    for (final edge in edges) {
      final a = indexById[edge.source];
      final b = indexById[edge.target];
      if (a == null || b == null || a == b) continue;
      final pair = a < b ? (a, b) : (b, a);
      final clamped = edge.strength.clamp(0.0, 1.0);
      final existing = undirectedEdges[pair];
      if (existing == null || clamped > existing) {
        undirectedEdges[pair] = clamped;
      }
    }

    final px = List<double>.filled(n, 0.5);
    final py = List<double>.filled(n, 0.5);
    const initialRadius = 0.35;
    for (var i = 0; i < n; i++) {
      final angle = -math.pi / 2 + (2 * math.pi * i) / n;
      px[i] = 0.5 + initialRadius * math.cos(angle);
      py[i] = 0.5 + initialRadius * math.sin(angle);
    }

    final k = 0.85 * math.sqrt(1.0 / n);
    final safeIterations = iterations < 1 ? 1 : iterations;
    final sortedPairs = undirectedEdges.entries.toList()
      ..sort((a, b) {
        final cmp = a.key.$1.compareTo(b.key.$1);
        return cmp != 0 ? cmp : a.key.$2.compareTo(b.key.$2);
      });

    for (var iter = 0; iter < safeIterations; iter++) {
      final dispX = List<double>.filled(n, 0.0);
      final dispY = List<double>.filled(n, 0.0);

      // 全ノード対に斥力を加えます。
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          final dx = px[i] - px[j];
          final dy = py[i] - py[j];
          final rawDist = math.sqrt(dx * dx + dy * dy);
          final double ux;
          final double uy;
          final double dist;
          if (rawDist < 1e-4) {
            final fallbackAngle = (i + j + 1) * 0.61803398875;
            ux = math.cos(fallbackAngle);
            uy = math.sin(fallbackAngle);
            dist = 1e-4;
          } else {
            ux = dx / rawDist;
            uy = dy / rawDist;
            dist = rawDist;
          }
          final force = (k * k) / dist;
          dispX[i] += ux * force;
          dispY[i] += uy * force;
          dispX[j] -= ux * force;
          dispY[j] -= uy * force;
        }
      }

      // 接続のあるノード対に強さに応じた引力を加えます。
      for (final entry in sortedPairs) {
        final u = entry.key.$1;
        final v = entry.key.$2;
        final dx = px[u] - px[v];
        final dy = py[u] - py[v];
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 1e-4) continue;
        final weight = 0.7 + 0.6 * entry.value;
        final force = ((dist * dist) / k) * weight;
        final ux = dx / dist;
        final uy = dy / dist;
        dispX[u] -= ux * force;
        dispY[u] -= uy * force;
        dispX[v] += ux * force;
        dispY[v] += uy * force;
      }

      // 孤立ノードが遠方へ拡散しすぎないよう中心へ弱い引力を加えます。
      final gravity = 0.05 * k;
      for (var i = 0; i < n; i++) {
        dispX[i] += (0.5 - px[i]) * gravity;
        dispY[i] += (0.5 - py[i]) * gravity;
      }

      final temp = 0.16 * (1.0 - iter / safeIterations);
      for (var i = 0; i < n; i++) {
        final dispLen = math.sqrt(dispX[i] * dispX[i] + dispY[i] * dispY[i]);
        if (dispLen < 1e-9) continue;
        final step = math.min(dispLen, temp);
        px[i] += (dispX[i] / dispLen) * step;
        py[i] += (dispY[i] / dispLen) * step;
      }
    }

    // 縦横比を保ったまま余白付きの [margin, 1 - margin] 領域へ正規化します。
    var minX = px[0];
    var maxX = px[0];
    var minY = py[0];
    var maxY = py[0];
    for (var i = 1; i < n; i++) {
      if (px[i] < minX) minX = px[i];
      if (px[i] > maxX) maxX = px[i];
      if (py[i] < minY) minY = py[i];
      if (py[i] > maxY) maxY = py[i];
    }

    final spanX = maxX - minX;
    final spanY = maxY - minY;
    final maxSpan = math.max(spanX, spanY);
    if (maxSpan < 1e-6) {
      return [for (final id in sortedIds) (id: id, x: 0.5, y: 0.5)];
    }

    final usableSpan = 1.0 - 2 * _margin;
    final scale = usableSpan / maxSpan;
    final midX = (minX + maxX) / 2;
    final midY = (minY + maxY) / 2;

    final nx = List<double>.generate(
      n,
      (i) => (0.5 + (px[i] - midX) * scale)
          .clamp(_margin, 1.0 - _margin)
          .toDouble(),
    );
    final ny = List<double>.generate(
      n,
      (i) => (0.5 + (py[i] - midY) * scale)
          .clamp(_margin, 1.0 - _margin)
          .toDouble(),
    );

    // 複数クラスタで正規化後に近接しすぎたノード同士の重なりを解消します。
    final minSeparation = math.min(0.16, 0.65 / math.sqrt(n));
    for (var pass = 0; pass < 24; pass++) {
      var moved = false;
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          final dx = nx[i] - nx[j];
          final dy = ny[i] - ny[j];
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist >= minSeparation) continue;
          moved = true;
          final double ux;
          final double uy;
          if (dist < 1e-4) {
            final angle = (i + j + 1) * 0.61803398875;
            ux = math.cos(angle);
            uy = math.sin(angle);
          } else {
            ux = dx / dist;
            uy = dy / dist;
          }
          final push = (minSeparation - dist) * 0.55;
          nx[i] = (nx[i] + ux * push).clamp(_margin, 1.0 - _margin).toDouble();
          ny[i] = (ny[i] + uy * push).clamp(_margin, 1.0 - _margin).toDouble();
          nx[j] = (nx[j] - ux * push).clamp(_margin, 1.0 - _margin).toDouble();
          ny[j] = (ny[j] - uy * push).clamp(_margin, 1.0 - _margin).toDouble();
        }
      }
      if (!moved) break;
    }

    return [for (var i = 0; i < n; i++) (id: sortedIds[i], x: nx[i], y: ny[i])];
  }
}

/// 作品の登場人物抽出・原稿共起解析・カスタム関係統合を行う解析器です。
class CharacterGraphAnalyzer {
  /// カスタム関係ストアを指定して解析器を生成します。
  const CharacterGraphAnalyzer({required this.relationStore});

  /// カスタム関係の保存・読み込みを行うストアです。
  final CustomRelationStore relationStore;

  static const Set<String> _draftExtensions = {'.txt', '.md', '.markdown'};
  static final RegExp _headingPattern = RegExp(r'^\s*#\s+(.+?)\s*$');
  static final RegExp _aliasLinePattern = RegExp(
    r'^\s*(?:[-*]\s*)?(?:別名|呼び名)\s*[:：]\s*(.*)$',
  );
  static final RegExp _aliasSplitter = RegExp(r'[,、，/／;；]');
  static final RegExp _asciiWordStart = RegExp(r'^[A-Za-z0-9_]');
  static final RegExp _asciiWordEnd = RegExp(r'[A-Za-z0-9_]$');

  /// 指定された作品ディレクトリを解析し、相関図データを生成します。
  CharacterGraphData analyze(Directory project, {ProjectConfig? config}) {
    final root = Directory(p.normalize(project.absolute.path));
    final effectiveConfig = config ?? ProjectConfig.loadSafe(root);
    final resolved = effectiveConfig.resolveDirectories(root);
    final charactersDir = resolved[DirectoryRole.characters];

    if (charactersDir == null) {
      return CharacterGraphData(
        hasCharactersDirectory: false,
        charactersDirectoryPath: null,
        nodes: const [],
        edges: const [],
        customRelations: relationStore.loadForProject(root),
        scannedManuscriptCount: 0,
        skippedFileCount: 0,
      );
    }

    final characters = extractCharactersFromDirectory(root, charactersDir);
    final charactersDirRel = p
        .split(p.relative(charactersDir.path, from: root.path))
        .join('/');
    final customRelations = relationStore.loadForProject(root);

    if (characters.isEmpty) {
      return CharacterGraphData(
        hasCharactersDirectory: true,
        charactersDirectoryPath: charactersDirRel,
        nodes: const [],
        edges: const [],
        customRelations: customRelations,
        scannedManuscriptCount: 0,
        skippedFileCount: 0,
      );
    }

    final manuscriptsDir = resolved[DirectoryRole.manuscripts];
    final scanRoot = manuscriptsDir ?? root;
    final excludedDirs = <String>{
      for (final entry in resolved.entries)
        if (entry.key != DirectoryRole.manuscripts)
          p.normalize(entry.value.absolute.path),
    };

    final manuscriptFiles = _collectDraftFiles(
      scanRoot,
      excludedNormalizedPaths: excludedDirs,
    );

    final mentionTotals = <String, int>{for (final c in characters) c.id: 0};
    final appearancesByCharacter = <String, List<CharacterFileAppearance>>{
      for (final c in characters) c.id: [],
    };
    final coOccurrences = <(String, String), int>{};
    var scannedCount = 0;
    var skippedCount = 0;

    final matcher = _CharacterMentionMatcher.build(characters);
    for (final file in manuscriptFiles) {
      final text = _readUtf8Normalized(file);
      if (text == null) {
        skippedCount++;
        continue;
      }
      scannedCount++;

      final fileMentions = <String, int>{};
      for (final rawParagraph in text.split(RegExp(r'\n(?:\s*\n)+'))) {
        if (rawParagraph.trim().isEmpty) continue;
        final paragraphCounts = matcher.countInParagraph(rawParagraph);
        if (paragraphCounts.isEmpty) continue;

        for (final entry in paragraphCounts.entries) {
          mentionTotals[entry.key] =
              (mentionTotals[entry.key] ?? 0) + entry.value;
          fileMentions[entry.key] =
              (fileMentions[entry.key] ?? 0) + entry.value;
        }

        if (paragraphCounts.length >= 2) {
          final presentIds = paragraphCounts.keys.toList()..sort();
          for (var i = 0; i < presentIds.length; i++) {
            for (var j = i + 1; j < presentIds.length; j++) {
              final pair = (presentIds[i], presentIds[j]);
              coOccurrences[pair] = (coOccurrences[pair] ?? 0) + 1;
            }
          }
        }
      }

      if (fileMentions.isNotEmpty) {
        final relativePath = p
            .split(p.relative(file.path, from: root.path))
            .join('/');
        for (final entry in fileMentions.entries) {
          appearancesByCharacter[entry.key]!.add(
            CharacterFileAppearance(
              relativePath: relativePath,
              mentionCount: entry.value,
            ),
          );
        }
      }
    }

    final validIds = {for (final c in characters) c.id};
    final activeCustomRelations = customRelations
        .where(
          (r) => validIds.contains(r.source) && validIds.contains(r.target),
        )
        .toList();

    final edges = _mergeEdges(
      coOccurrences: coOccurrences,
      customRelations: activeCustomRelations,
    );

    final positioned = CharacterGraphLayout.compute(
      nodeIds: [for (final c in characters) c.id],
      edges: [
        for (final e in edges)
          (source: e.source, target: e.target, strength: e.strength),
      ],
    );
    final positionById = {
      for (final pos in positioned) pos.id: (x: pos.x, y: pos.y),
    };

    final nodes = [
      for (final character in characters)
        PositionedCharacterNode(
          character: character,
          mentionCount: mentionTotals[character.id] ?? 0,
          appearingFiles: List.unmodifiable(
            appearancesByCharacter[character.id]!,
          ),
          x: positionById[character.id]?.x ?? 0.5,
          y: positionById[character.id]?.y ?? 0.5,
        ),
    ];

    return CharacterGraphData(
      hasCharactersDirectory: true,
      charactersDirectoryPath: charactersDirRel,
      nodes: List.unmodifiable(nodes),
      edges: List.unmodifiable(edges),
      customRelations: List.unmodifiable(activeCustomRelations),
      scannedManuscriptCount: scannedCount,
      skippedFileCount: skippedCount,
    );
  }

  /// プロジェクトの登場人物フォルダから人物情報の一覧を抽出します。
  static List<CharacterProfile> extractCharacters(
    Directory project, {
    ProjectConfig? config,
  }) {
    final root = Directory(p.normalize(project.absolute.path));
    final effectiveConfig = config ?? ProjectConfig.loadSafe(root);
    final charactersDir = effectiveConfig.resolveDirectories(
      root,
    )[DirectoryRole.characters];
    if (charactersDir == null) return const [];
    return extractCharactersFromDirectory(root, charactersDir);
  }

  /// 指定された登場人物ディレクトリ配下の原稿ファイルを解析して人物情報を返します。
  static List<CharacterProfile> extractCharactersFromDirectory(
    Directory projectRoot,
    Directory charactersDir,
  ) {
    final files = _collectDraftFiles(charactersDir);
    final characters = <CharacterProfile>[];
    for (final file in files) {
      final content = _readUtf8Normalized(file);
      if (content == null) continue;
      characters.add(
        parseCharacterFile(
          projectRoot: projectRoot,
          charactersDir: charactersDir,
          file: file,
          content: content,
        ),
      );
    }
    characters.sort((a, b) => a.id.compareTo(b.id));
    return characters;
  }

  /// 単一の登場人物ファイル文字列から名前・別名・概要を抽出します。
  static CharacterProfile parseCharacterFile({
    required Directory projectRoot,
    required Directory charactersDir,
    required File file,
    required String content,
  }) {
    final normalized = content.replaceAll(RegExp(r'\r\n|\r'), '\n');
    final lines = normalized.split('\n');

    String? headingName;
    int? headingLineIndex;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim().isEmpty) continue;
      final match = _headingPattern.firstMatch(line);
      if (match != null) {
        final candidate = match.group(1)!.trim();
        if (candidate.isNotEmpty) {
          headingName = candidate;
          headingLineIndex = i;
        }
      }
      break;
    }

    final fallbackName = p.basenameWithoutExtension(file.path).trim();
    final name = headingName ?? fallbackName;

    final aliases = <String>[];
    final seenAliases = <String>{name};
    final summaryLines = <String>[];

    for (var i = 0; i < lines.length; i++) {
      if (i == headingLineIndex) continue;
      final line = lines[i];
      final aliasMatch = _aliasLinePattern.firstMatch(line);
      if (aliasMatch != null) {
        final rawAliases = aliasMatch.group(1) ?? '';
        for (final part in rawAliases.split(_aliasSplitter)) {
          final alias = part.trim();
          if (alias.isNotEmpty && seenAliases.add(alias)) {
            aliases.add(alias);
          }
        }
        continue;
      }
      summaryLines.add(line);
    }

    final id = p
        .split(p.relative(file.path, from: charactersDir.path))
        .join('/');
    final relativePath = p
        .split(p.relative(file.path, from: projectRoot.path))
        .join('/');

    return CharacterProfile(
      id: id,
      file: file,
      relativePath: relativePath,
      name: name,
      aliases: List.unmodifiable(aliases),
      summary: summaryLines.join('\n').trim(),
    );
  }

  static List<CharacterGraphEdge> _mergeEdges({
    required Map<(String, String), int> coOccurrences,
    required List<CustomCharacterRelation> customRelations,
  }) {
    var maxCoOccurrence = 0;
    for (final count in coOccurrences.values) {
      if (count > maxCoOccurrence) maxCoOccurrence = count;
    }

    double strengthForCount(int count) {
      if (count <= 0 || maxCoOccurrence <= 0) return 0.35;
      return (count / maxCoOccurrence).clamp(0.15, 1.0);
    }

    final customByPair = <(String, String), List<CustomCharacterRelation>>{};
    for (final relation in customRelations) {
      final pair = relation.source.compareTo(relation.target) < 0
          ? (relation.source, relation.target)
          : (relation.target, relation.source);
      customByPair.putIfAbsent(pair, () => []).add(relation);
    }

    final allPairs = <({String first, String second})>[];
    final seenPairs = <(String, String)>{};
    for (final pair in {...coOccurrences.keys, ...customByPair.keys}) {
      if (seenPairs.add(pair)) {
        allPairs.add((first: pair.$1, second: pair.$2));
      }
    }
    allPairs.sort((a, b) {
      final cmp = a.first.compareTo(b.first);
      return cmp != 0 ? cmp : a.second.compareTo(b.second);
    });

    final merged = <CharacterGraphEdge>[];
    for (final pair in allPairs) {
      final key = (pair.first, pair.second);
      final coCount = coOccurrences[key] ?? 0;
      final customs = customByPair[key];
      final strength = strengthForCount(coCount);

      if (customs == null || customs.isEmpty) {
        merged.add(
          CharacterGraphEdge(
            source: pair.first,
            target: pair.second,
            coOccurrenceCount: coCount,
            strength: strength,
          ),
        );
      } else {
        for (final rel in customs) {
          merged.add(
            CharacterGraphEdge(
              source: rel.source,
              target: rel.target,
              label: rel.label,
              directed: rel.directed,
              coOccurrenceCount: coCount,
              strength: strength,
              customRelationId: rel.id,
            ),
          );
        }
      }
    }
    return merged;
  }

  static List<File> _collectDraftFiles(
    Directory root, {
    Set<String> excludedNormalizedPaths = const {},
  }) {
    final normalizedRoot = p.normalize(root.absolute.path);
    if (FileSystemEntity.typeSync(normalizedRoot, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const [];
    }

    final result = <File>[];
    void visit(Directory dir) {
      final List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false)
          ..sort((a, b) => a.path.compareTo(b.path));
      } on FileSystemException {
        return;
      }

      for (final entity in entries) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;

        final FileSystemEntityType type;
        try {
          type = FileSystemEntity.typeSync(entity.path, followLinks: false);
        } on FileSystemException {
          continue;
        }

        if (type == FileSystemEntityType.directory) {
          final normalizedDir = p.normalize(entity.absolute.path);
          if (excludedNormalizedPaths.any(
            (excluded) => p.equals(excluded, normalizedDir),
          )) {
            continue;
          }
          visit(Directory(entity.path));
        } else if (type == FileSystemEntityType.file &&
            _draftExtensions.contains(p.extension(name).toLowerCase())) {
          result.add(File(entity.path));
        }
      }
    }

    visit(Directory(normalizedRoot));
    result.sort((a, b) => a.path.compareTo(b.path));
    return result;
  }

  static String? _readUtf8Normalized(File file) {
    final List<int> bytes;
    try {
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      bytes = file.readAsBytesSync();
    } on FileSystemException {
      return null;
    }
    final hasBom =
        bytes.length >= 3 &&
        bytes[0] == 239 &&
        bytes[1] == 187 &&
        bytes[2] == 191;
    try {
      final raw = utf8.decode(hasBom ? bytes.sublist(3) : bytes);
      return raw.replaceAll(RegExp(r'\r\n|\r'), '\n');
    } on FormatException {
      return null;
    }
  }
}

class _CharacterMentionMatcher {
  const _CharacterMentionMatcher(this._pattern, this._termToCharacterIds);

  final RegExp? _pattern;
  final Map<String, List<String>> _termToCharacterIds;

  static _CharacterMentionMatcher build(List<CharacterProfile> characters) {
    final termToIds = <String, List<String>>{};
    for (final character in characters) {
      for (final rawTerm in character.searchTerms) {
        final term = rawTerm.trim();
        if (term.isEmpty) continue;
        final list = termToIds.putIfAbsent(term, () => []);
        if (!list.contains(character.id)) {
          list.add(character.id);
        }
      }
    }

    if (termToIds.isEmpty) {
      return const _CharacterMentionMatcher(null, {});
    }

    // 長い呼称を先に並べることで部分一致による二重計上を防ぎます。
    final terms = termToIds.keys.toList()
      ..sort((a, b) {
        final lenCmp = b.length.compareTo(a.length);
        return lenCmp != 0 ? lenCmp : a.compareTo(b);
      });

    final parts = <String>[];
    for (final term in terms) {
      final escaped = RegExp.escape(term);
      final prefix = CharacterGraphAnalyzer._asciiWordStart.hasMatch(term)
          ? r'(?<![A-Za-z0-9_])'
          : '';
      final suffix = CharacterGraphAnalyzer._asciiWordEnd.hasMatch(term)
          ? r'(?![A-Za-z0-9_])'
          : '';
      parts.add('$prefix$escaped$suffix');
    }

    return _CharacterMentionMatcher(RegExp(parts.join('|')), termToIds);
  }

  Map<String, int> countInParagraph(String paragraph) {
    final pattern = _pattern;
    if (pattern == null) return const {};
    final counts = <String, int>{};
    for (final match in pattern.allMatches(paragraph)) {
      final matchedText = match.group(0);
      if (matchedText == null) continue;
      final ids = _termToCharacterIds[matchedText];
      if (ids == null) continue;
      for (final id in ids) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }
}
