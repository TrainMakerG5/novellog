import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/character_graph.dart';
import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../local_library.dart';
import '../project/project_config.dart';
import 'dialogs.dart';

/// 登場人物の抽出結果と共起・カスタム関係を相関図として表示・編集する画面です。
class CharacterGraphPage extends StatefulWidget {
  /// ローカルライブラリと対象プロジェクトを指定して画面を生成します。
  const CharacterGraphPage({
    super.key,
    required this.library,
    required this.project,
    this.projectTitle,
  });

  /// アプリのメタデータルートを保持するローカルライブラリです。
  final LocalLibrary library;

  /// 解析対象となる作品のディレクトリです。
  final Directory project;

  /// アプリバーや概要に表示する任意の作品タイトルです。
  final String? projectTitle;

  @override
  State<CharacterGraphPage> createState() => _CharacterGraphPageState();
}

class _CharacterGraphPageState extends State<CharacterGraphPage> {
  final TransformationController _transformController =
      TransformationController();

  late final CustomRelationStore _relationStore = CustomRelationStore(
    widget.library.root,
  );
  late final CharacterGraphAnalyzer _analyzer = CharacterGraphAnalyzer(
    relationStore: _relationStore,
  );

  late CharacterGraphData _data;
  String? _resolvedTitle;
  String? _selectedCharacterId;

  @override
  void initState() {
    super.initState();
    _loadGraph();
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _loadGraph() {
    final config = ProjectConfig.loadSafe(widget.project);
    final analyzed = _analyzer.analyze(widget.project, config: config);
    final explicitTitle = widget.projectTitle?.trim();
    final configTitle = config.title?.trim();
    final fallbackTitle = p.basename(p.normalize(widget.project.path));

    _data = analyzed;
    _resolvedTitle = (explicitTitle != null && explicitTitle.isNotEmpty)
        ? explicitTitle
        : (configTitle != null && configTitle.isNotEmpty
              ? configTitle
              : fallbackTitle);
    if (_selectedCharacterId != null &&
        _data.findNode(_selectedCharacterId!) == null) {
      _selectedCharacterId = null;
    }
  }

  void _reload() {
    setState(_loadGraph);
  }

  void _resetTransform() {
    _transformController.value = Matrix4.identity();
  }

  void _handleCanvasTap(Offset localPosition, Size canvasSize) {
    if (_data.nodes.isEmpty) return;

    var maxMentions = 0;
    for (final node in _data.nodes) {
      if (node.mentionCount > maxMentions) {
        maxMentions = node.mentionCount;
      }
    }

    PositionedCharacterNode? hitNode;
    var bestDistance = double.infinity;
    for (final node in _data.nodes) {
      final center = _CharacterGraphPainter.nodeOffset(node, canvasSize);
      final hitRadius =
          _CharacterGraphPainter.nodeRadius(node, maxMentions) + 14.0;
      final distance = (localPosition - center).distance;
      if (distance <= hitRadius && distance < bestDistance) {
        bestDistance = distance;
        hitNode = node;
      }
    }

    if (hitNode == null) {
      if (_selectedCharacterId != null) {
        setState(() => _selectedCharacterId = null);
      }
      return;
    }

    setState(() => _selectedCharacterId = hitNode!.character.id);
    _openCharacterDetailSheet(hitNode);
  }

  Future<void> _openCharacterDetailSheet(PositionedCharacterNode node) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        builder: (_, scrollController) => _CharacterDetailSheet(
          node: node,
          data: _data,
          scrollController: scrollController,
          onSelectCharacter: (partnerId) {
            final partner = _data.findNode(partnerId);
            if (partner == null) return;
            Navigator.of(sheetContext).pop();
            setState(() => _selectedCharacterId = partner.character.id);
            _openCharacterDetailSheet(partner);
          },
          onAddRelation: _data.nodes.length >= 2
              ? () {
                  Navigator.of(sheetContext).pop();
                  _openRelationDialog(initialSourceId: node.character.id);
                }
              : null,
          onEditRelation: (relation) {
            Navigator.of(sheetContext).pop();
            _openRelationDialog(initialRelation: relation);
          },
          onDeleteRelation: (relation) {
            Navigator.of(sheetContext).pop();
            _confirmAndDeleteRelation(relation);
          },
        ),
      ),
    );
  }

  Future<void> _openRelationDialog({
    String? initialSourceId,
    CustomCharacterRelation? initialRelation,
  }) async {
    if (_data.nodes.length < 2) return;

    final profiles = [for (final n in _data.nodes) n.character];
    final result = await showDialog<_RelationDialogResult>(
      context: context,
      builder: (_) => _CustomRelationDialog(
        characters: profiles,
        initialSourceId: initialSourceId,
        initialRelation: initialRelation,
      ),
    );
    if (!mounted || result == null) return;

    try {
      switch (result) {
        case _SaveRelationResult(
          :final source,
          :final target,
          :final label,
          :final directed,
        ):
          if (initialRelation == null) {
            _relationStore.addRelation(
              widget.project,
              source: source,
              target: target,
              label: label,
              directed: directed,
            );
          } else {
            _relationStore.updateRelation(
              widget.project,
              initialRelation.copyWith(
                source: source,
                target: target,
                label: label,
                directed: directed,
              ),
            );
          }
          _reload();
        case _DeleteRelationResult():
          if (initialRelation != null) {
            await _confirmAndDeleteRelation(initialRelation);
          }
      }
    } on CharacterGraphException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on FileSystemException {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('関係データの保存に失敗しました。')));
      }
    }
  }

  Future<void> _confirmAndDeleteRelation(
    CustomCharacterRelation relation,
  ) async {
    final sourceName =
        _data.findNode(relation.source)?.character.name ?? relation.source;
    final targetName =
        _data.findNode(relation.target)?.character.name ?? relation.target;
    final connector = relation.directed ? '→' : '―';

    final confirmed = await confirmAction(
      context,
      title: '関係を削除',
      message:
          '「$sourceName $connector $targetName（${relation.label}）」を削除しますか？',
      confirmLabel: '削除',
    );
    if (!confirmed || !mounted) return;

    try {
      _relationStore.removeRelation(widget.project, relation.id);
      _reload();
    } on FileSystemException {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('関係データの削除に失敗しました。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NovellogTokens.of(context);
    final title = _resolvedTitle;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          title != null && title.isNotEmpty ? '$title の人物相関図' : '人物相関図',
        ),
        actions: [
          if (_data.nodes.length >= 2)
            IconButton(
              tooltip: '関係を追加',
              onPressed: () => _openRelationDialog(),
              icon: const Icon(Icons.add_link),
            ),
          if (_data.nodes.isNotEmpty)
            IconButton(
              tooltip: '表示をリセット',
              onPressed: _resetTransform,
              icon: const Icon(Icons.center_focus_strong),
            ),
          IconButton(
            tooltip: '再読み込み',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _data.isEmpty
          ? _EmptyCharacterGuide(
              hasCharactersDirectory: _data.hasCharactersDirectory,
              charactersDirectoryPath: _data.charactersDirectoryPath,
              onReload: _reload,
            )
          : Column(
              children: [
                _GraphSummaryBar(data: _data, tokens: tokens),
                Expanded(
                  child: ColoredBox(
                    color: tokens.editorCanvas,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.hasBoundedWidth
                            ? math.max(constraints.maxWidth, 320.0)
                            : 600.0;
                        final height = constraints.hasBoundedHeight
                            ? math.max(constraints.maxHeight, 320.0)
                            : 480.0;
                        final canvasSize = Size(width, height);
                        return InteractiveViewer(
                          transformationController: _transformController,
                          minScale: 0.5,
                          maxScale: 3.5,
                          boundaryMargin: const EdgeInsets.all(160),
                          child: SizedBox(
                            width: canvasSize.width,
                            height: canvasSize.height,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapUp: (details) => _handleCanvasTap(
                                details.localPosition,
                                canvasSize,
                              ),
                              child: CustomPaint(
                                size: canvasSize,
                                painter: _CharacterGraphPainter(
                                  data: _data,
                                  selectedCharacterId: _selectedCharacterId,
                                  colorScheme: scheme,
                                  tokens: tokens,
                                  textTheme: Theme.of(context).textTheme,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _GraphSummaryBar extends StatelessWidget {
  const _GraphSummaryBar({required this.data, required this.tokens});

  final CharacterGraphData data;
  final NovellogTokens tokens;

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodySmall;
    final coOccurColor = tokens
        .graphColor(NovellogGraphPaletteKey.indigo)
        .foreground;
    final customColor = tokens
        .graphColor(NovellogGraphPaletteKey.crimson)
        .foreground;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.subtleSurface,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.lg,
          vertical: tokens.spacing.sm + 2,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '登場人物 ${data.nodes.length}人 · 関係 ${data.edges.length}件'
                '（原稿 ${data.scannedManuscriptCount}件）',
                style: textStyle,
              ),
            ),
            _LegendDot(color: coOccurColor, label: '共起'),
            const SizedBox(width: 12),
            _LegendDot(color: customColor, label: 'カスタム'),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _EmptyCharacterGuide extends StatelessWidget {
  const _EmptyCharacterGuide({
    required this.hasCharactersDirectory,
    required this.charactersDirectoryPath,
    required this.onReload,
  });

  final bool hasCharactersDirectory;
  final String? charactersDirectoryPath;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final title = hasCharactersDirectory
        ? '登場人物ファイルがまだありません'
        : '登場人物フォルダが見つかりません';
    final description = hasCharactersDirectory
        ? '「${charactersDirectoryPath ?? '登場人物'}」フォルダ内に .txt または .md ファイルを追加すると、'
              '原稿内の登場回数や共起関係から相関図を自動生成します。'
        : 'プロジェクト内に「登場人物」（または「キャラ」「characters」）フォルダを作成するか、'
              '作品設定で登場人物フォルダを指定してください。';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasCharactersDirectory
                    ? Icons.person_add_outlined
                    : Icons.group_outlined,
                size: 48,
                color: scheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                description,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              NovellogSectionCard(
                title: '人物ファイルの書き方例',
                backgroundColor: NovellogTokens.of(context).subtleSurface,
                child: Text(
                  '# 朝霧 蓮\n'
                  '別名: 蓮、あさぎり\n'
                  '主人公。古書店で働く青年。',
                  style: textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: onReload,
                icon: const Icon(Icons.refresh),
                label: const Text('再読み込み'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CharacterGraphPainter extends CustomPainter {
  const _CharacterGraphPainter({
    required this.data,
    required this.selectedCharacterId,
    required this.colorScheme,
    required this.tokens,
    required this.textTheme,
  });

  final CharacterGraphData data;
  final String? selectedCharacterId;
  final ColorScheme colorScheme;
  final NovellogTokens tokens;
  final TextTheme textTheme;

  static const double _canvasPadding = 56.0;

  static Offset nodeOffset(PositionedCharacterNode node, Size size) {
    final usableWidth = math.max(1.0, size.width - _canvasPadding * 2);
    final usableHeight = math.max(1.0, size.height - _canvasPadding * 2);
    return Offset(
      _canvasPadding + node.x * usableWidth,
      _canvasPadding + node.y * usableHeight,
    );
  }

  static double nodeRadius(PositionedCharacterNode node, int maxMentions) {
    if (maxMentions <= 0) return 24.0;
    return 22.0 + 10.0 * (node.mentionCount / maxMentions);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (data.nodes.isEmpty) return;

    var maxMentions = 0;
    for (final node in data.nodes) {
      if (node.mentionCount > maxMentions) {
        maxMentions = node.mentionCount;
      }
    }

    final nodeById = <String, PositionedCharacterNode>{
      for (final node in data.nodes) node.character.id: node,
    };

    // 同じ人物対の複数エッジが重ならないようグループ化します。
    final edgesByPair = <(String, String), List<CharacterGraphEdge>>{};
    for (final edge in data.edges) {
      final pair = edge.source.compareTo(edge.target) < 0
          ? (edge.source, edge.target)
          : (edge.target, edge.source);
      edgesByPair.putIfAbsent(pair, () => []).add(edge);
    }

    for (final entry in edgesByPair.entries) {
      final pair = entry.key;
      final group = entry.value;
      final firstNode = nodeById[pair.$1];
      final secondNode = nodeById[pair.$2];
      if (firstNode == null || secondNode == null) continue;

      final firstCenter = nodeOffset(firstNode, size);
      final secondCenter = nodeOffset(secondNode, size);
      final pairDelta = secondCenter - firstCenter;
      final pairDist = pairDelta.distance;
      if (pairDist < 1e-3) continue;
      final canonicalNormal = Offset(
        -pairDelta.dy / pairDist,
        pairDelta.dx / pairDist,
      );

      for (var i = 0; i < group.length; i++) {
        final edge = group[i];
        final sourceNode = nodeById[edge.source];
        final targetNode = nodeById[edge.target];
        if (sourceNode == null || targetNode == null) continue;

        final startCenter = nodeOffset(sourceNode, size);
        final endCenter = nodeOffset(targetNode, size);
        final delta = endCenter - startCenter;
        final dist = delta.distance;
        if (dist < 1e-3) continue;

        final dir = delta / dist;
        final sourceRadius = nodeRadius(sourceNode, maxMentions);
        final targetRadius = nodeRadius(targetNode, maxMentions);
        final curveOffset = group.length > 1
            ? (i - (group.length - 1) / 2.0) * 34.0
            : 0.0;

        _paintEdge(
          canvas: canvas,
          edge: edge,
          startCenter: startCenter,
          endCenter: endCenter,
          dir: dir,
          sourceRadius: sourceRadius,
          targetRadius: targetRadius,
          canonicalNormal: canonicalNormal,
          curveOffset: curveOffset,
        );
      }
    }

    for (final node in data.nodes) {
      _paintNode(
        canvas: canvas,
        node: node,
        center: nodeOffset(node, size),
        radius: nodeRadius(node, maxMentions),
        selected: node.character.id == selectedCharacterId,
      );
    }
  }

  void _paintEdge({
    required Canvas canvas,
    required CharacterGraphEdge edge,
    required Offset startCenter,
    required Offset endCenter,
    required Offset dir,
    required double sourceRadius,
    required double targetRadius,
    required Offset canonicalNormal,
    required double curveOffset,
  }) {
    final isHighlighted =
        selectedCharacterId != null && edge.connects(selectedCharacterId!);
    final edgePalette = edge.isCustom
        ? tokens.graphColor(NovellogGraphPaletteKey.crimson)
        : tokens.graphColor(NovellogGraphPaletteKey.indigo);
    final baseColor = edgePalette.foreground;
    final alpha = isHighlighted
        ? 0.95
        : (edge.isCustom ? 0.85 : (0.45 + 0.4 * edge.strength));
    final strokeColor = baseColor.withValues(alpha: alpha);
    final strokeWidth =
        (edge.isCustom ? 2.0 : 1.5) +
        2.5 * edge.strength +
        (isHighlighted ? 0.8 : 0.0);

    final startPoint = startCenter + dir * (sourceRadius + 2.0);
    final endPoint =
        endCenter - dir * (targetRadius + (edge.directed ? 4.0 : 2.0));
    if ((endPoint - startPoint).distance < 4.0) return;

    final midPoint = (startPoint + endPoint) / 2.0;
    final controlPoint = midPoint + canonicalNormal * curveOffset;

    final paint = Paint()
      ..color = strokeColor
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path()..moveTo(startPoint.dx, startPoint.dy);
    if (curveOffset.abs() > 0.1) {
      path.quadraticBezierTo(
        controlPoint.dx,
        controlPoint.dy,
        endPoint.dx,
        endPoint.dy,
      );
    } else {
      path.lineTo(endPoint.dx, endPoint.dy);
    }
    canvas.drawPath(path, paint);

    if (edge.directed) {
      final tangentRaw = curveOffset.abs() > 0.1
          ? (endPoint - controlPoint)
          : (endPoint - startPoint);
      final tangentLen = tangentRaw.distance;
      if (tangentLen > 1e-3) {
        _paintArrowHead(
          canvas: canvas,
          tip: endPoint,
          direction: tangentRaw / tangentLen,
          color: strokeColor,
          size: 8.5 + strokeWidth * 0.6,
        );
      }
    }

    final labelText = _edgeLabelText(edge);
    if (labelText != null) {
      final labelCenter = curveOffset.abs() > 0.1
          ? Offset(
              0.25 * startPoint.dx + 0.5 * controlPoint.dx + 0.25 * endPoint.dx,
              0.25 * startPoint.dy + 0.5 * controlPoint.dy + 0.25 * endPoint.dy,
            )
          : midPoint;
      _paintLabelPill(
        canvas: canvas,
        center: labelCenter,
        text: labelText,
        style: (textTheme.labelSmall ?? const TextStyle(fontSize: 11)).copyWith(
          color: edge.isCustom ? edgePalette.foreground : colorScheme.onSurface,
          fontWeight: edge.isCustom ? FontWeight.w600 : FontWeight.normal,
        ),
        borderColor: edgePalette.border.withValues(alpha: 0.55),
      );
    }
  }

  static String? _edgeLabelText(CharacterGraphEdge edge) {
    final custom = edge.label?.trim();
    if (custom != null && custom.isNotEmpty) {
      return edge.coOccurrenceCount > 0
          ? '$custom (${edge.coOccurrenceCount})'
          : custom;
    }
    if (edge.coOccurrenceCount > 0) {
      return '共起 ${edge.coOccurrenceCount}';
    }
    return null;
  }

  void _paintArrowHead({
    required Canvas canvas,
    required Offset tip,
    required Offset direction,
    required Color color,
    required double size,
  }) {
    final perp = Offset(-direction.dy, direction.dx);
    final back = tip - direction * size;
    final left = back + perp * (size * 0.48);
    final right = back - perp * (size * 0.48);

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

  void _paintLabelPill({
    required Canvas canvas,
    required Offset center,
    required String text,
    required TextStyle style,
    required Color borderColor,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 130);

    final rect = Rect.fromCenter(
      center: center,
      width: painter.width + 10,
      height: painter.height + 4,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));

    canvas.drawRRect(
      rrect,
      Paint()..color = tokens.cardSurface.withValues(alpha: 0.94),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  void _paintNode({
    required Canvas canvas,
    required PositionedCharacterNode node,
    required Offset center,
    required double radius,
    required bool selected,
  }) {
    final palette = tokens.graphColor(NovellogGraphPaletteKey.indigo);
    if (selected) {
      canvas.drawCircle(
        center,
        radius + 5.0,
        Paint()
          ..color = palette.border.withValues(alpha: 0.25)
          ..style = PaintingStyle.fill,
      );
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = selected ? palette.foreground : palette.background
        ..style = PaintingStyle.fill,
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = palette.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 2.6 : 1.6,
    );

    final chars = node.character.name.characters;
    final initial = chars.isEmpty ? '?' : chars.first;
    final initialPainter = TextPainter(
      text: TextSpan(
        text: initial,
        style: (textTheme.titleMedium ?? const TextStyle(fontSize: 16))
            .copyWith(
              color: selected ? palette.background : palette.foreground,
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

    final namePainter = TextPainter(
      text: TextSpan(
        text: node.character.name,
        style: (textTheme.labelMedium ?? const TextStyle(fontSize: 12))
            .copyWith(
              color: colorScheme.onSurface,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: 112);

    final labelTop = center.dy + radius + 4;
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        center.dx - namePainter.width / 2 - 4,
        labelTop - 1,
        namePainter.width + 8,
        namePainter.height + 2,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      bgRect,
      Paint()..color = tokens.cardSurface.withValues(alpha: 0.90),
    );
    namePainter.paint(
      canvas,
      Offset(center.dx - namePainter.width / 2, labelTop),
    );
  }

  @override
  bool shouldRepaint(covariant _CharacterGraphPainter oldDelegate) =>
      oldDelegate.data != data ||
      oldDelegate.selectedCharacterId != selectedCharacterId ||
      oldDelegate.colorScheme != colorScheme ||
      oldDelegate.tokens != tokens ||
      oldDelegate.textTheme != textTheme;
}

class _CharacterDetailSheet extends StatelessWidget {
  const _CharacterDetailSheet({
    required this.node,
    required this.data,
    required this.scrollController,
    required this.onSelectCharacter,
    this.onAddRelation,
    required this.onEditRelation,
    required this.onDeleteRelation,
  });

  final PositionedCharacterNode node;
  final CharacterGraphData data;
  final ScrollController scrollController;
  final ValueChanged<String> onSelectCharacter;
  final VoidCallback? onAddRelation;
  final ValueChanged<CustomCharacterRelation> onEditRelation;
  final ValueChanged<CustomCharacterRelation> onDeleteRelation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final character = node.character;
    final connectedEdges = data.edgesFor(character.id);
    final customById = {for (final rel in data.customRelations) rel.id: rel};

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Text(character.name, style: textTheme.headlineSmall),
        if (character.aliases.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '別名: ${character.aliases.join('、')}',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(
              avatar: const Icon(Icons.format_quote, size: 18),
              label: Text('登場回数: ${node.mentionCount} 回'),
            ),
            Chip(
              avatar: const Icon(Icons.description_outlined, size: 18),
              label: Text('登場ファイル: ${node.appearingFiles.length} 件'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('概要', style: textTheme.titleSmall),
        const SizedBox(height: 6),
        Text(
          character.summary.isNotEmpty ? character.summary : '概要の記載はありません。',
          style: textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        Text('登場ファイル', style: textTheme.titleSmall),
        const SizedBox(height: 6),
        if (node.appearingFiles.isEmpty)
          Text(
            '原稿での登場はまだありません。',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else
          for (final appearance in node.appearingFiles)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.article_outlined, size: 20),
              title: Text(appearance.relativePath),
              trailing: Text('${appearance.mentionCount} 回'),
            ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text('関連する登場人物', style: textTheme.titleSmall)),
            if (onAddRelation != null)
              TextButton.icon(
                onPressed: onAddRelation,
                icon: const Icon(Icons.add_link, size: 18),
                label: const Text('関係を追加'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (connectedEdges.isEmpty)
          Text(
            '関連する登場人物はありません。',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else
          for (final edge in connectedEdges)
            _buildRelationTile(
              context: context,
              edge: edge,
              customRelation: edge.customRelationId != null
                  ? customById[edge.customRelationId!]
                  : null,
            ),
      ],
    );
  }

  Widget _buildRelationTile({
    required BuildContext context,
    required CharacterGraphEdge edge,
    required CustomCharacterRelation? customRelation,
  }) {
    final partnerId = edge.otherOf(node.character.id);
    final partnerName = data.findNode(partnerId)?.character.name ?? partnerId;
    final directionSymbol = !edge.directed
        ? '―'
        : (edge.source == node.character.id ? '→' : '←');

    final details = <String>[
      if (edge.label != null && edge.label!.isNotEmpty) '関係: ${edge.label}',
      if (edge.coOccurrenceCount > 0) '共起 ${edge.coOccurrenceCount} 回',
    ];

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Text(
        directionSymbol,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      title: Text(partnerName),
      subtitle: details.isNotEmpty ? Text(details.join(' · ')) : null,
      onTap: () => onSelectCharacter(partnerId),
      trailing: customRelation == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '関係を編集',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => onEditRelation(customRelation),
                ),
                IconButton(
                  tooltip: '関係を削除',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => onDeleteRelation(customRelation),
                ),
              ],
            ),
    );
  }
}

sealed class _RelationDialogResult {
  const _RelationDialogResult();
}

final class _SaveRelationResult extends _RelationDialogResult {
  const _SaveRelationResult({
    required this.source,
    required this.target,
    required this.label,
    required this.directed,
  });

  final String source;
  final String target;
  final String label;
  final bool directed;
}

final class _DeleteRelationResult extends _RelationDialogResult {
  const _DeleteRelationResult();
}

class _CustomRelationDialog extends StatefulWidget {
  const _CustomRelationDialog({
    required this.characters,
    this.initialSourceId,
    this.initialRelation,
  });

  final List<CharacterProfile> characters;
  final String? initialSourceId;
  final CustomCharacterRelation? initialRelation;

  @override
  State<_CustomRelationDialog> createState() => _CustomRelationDialogState();
}

class _CustomRelationDialogState extends State<_CustomRelationDialog> {
  late String _sourceId;
  late String _targetId;
  late final TextEditingController _labelController;
  late bool _directed;
  String? _errorText;

  bool get _isEditing => widget.initialRelation != null;

  @override
  void initState() {
    super.initState();
    final relation = widget.initialRelation;
    if (relation != null) {
      _sourceId = relation.source;
      _targetId = relation.target;
      _labelController = TextEditingController(text: relation.label);
      _directed = relation.directed;
    } else {
      _sourceId = widget.initialSourceId ?? widget.characters.first.id;
      _targetId = widget.characters
          .firstWhere(
            (c) => c.id != _sourceId,
            orElse: () => widget.characters.last,
          )
          .id;
      _labelController = TextEditingController();
      _directed = false;
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  void _submit() {
    final label = _labelController.text.trim();
    if (_sourceId == _targetId) {
      setState(() => _errorText = '異なる登場人物を選択してください。');
      return;
    }
    if (label.isEmpty) {
      setState(() => _errorText = '関係ラベルを入力してください。');
      return;
    }
    Navigator.of(context).pop(
      _SaveRelationResult(
        source: _sourceId,
        target: _targetId,
        label: label,
        directed: _directed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(_isEditing ? '関係を編集' : '関係を追加'),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InputDecorator(
                decoration: const InputDecoration(labelText: '人物 1（起点）'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _sourceId,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      for (final c in widget.characters)
                        DropdownMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _sourceId = value;
                        _errorText = null;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration: const InputDecoration(labelText: '人物 2（対象）'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _targetId,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      for (final c in widget.characters)
                        DropdownMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _targetId = value;
                        _errorText = null;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _labelController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '関係ラベル',
                  hintText: '例: 幼馴染、ライバル、師弟',
                  errorText: _errorText,
                ),
                onChanged: (_) {
                  if (_errorText != null) {
                    setState(() => _errorText = null);
                  }
                },
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('向きのある関係'),
                subtitle: const Text('人物 1 → 人物 2 の矢印を表示します'),
                value: _directed,
                onChanged: (value) => setState(() => _directed = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (_isEditing)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () =>
                Navigator.of(context).pop(const _DeleteRelationResult()),
            child: const Text('削除'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
