import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../analytics/character_graph.dart';
import '../../design/novellog_components.dart';
import '../../design/novellog_tokens.dart';
import '../../graph/graph_editor_controller.dart';
import '../../graph/relationship_graph_models.dart';
import '../../local_library.dart';
import '../../project/project_config.dart';
import '../dialogs.dart';

/// 相関図ノードで選択可能なプリセットアイコン定義を表します。
class GraphNodeIconOption {
  /// アイコン識別子、表示名、アイコンデータを指定して生成します。
  const GraphNodeIconOption({
    required this.key,
    required this.label,
    required this.icon,
  });

  /// JSON へ保存するアイコン識別子です。
  final String key;

  /// シート上に表示する日本語ラベルです。
  final String label;

  /// 描画に使用する Material アイコンです。
  final IconData icon;
}

/// 相関図ノードで利用できる標準アイコン選択肢の一覧です。
const List<GraphNodeIconOption> kGraphNodeIconOptions = [
  GraphNodeIconOption(key: 'person', label: '人物', icon: Icons.person_outline),
  GraphNodeIconOption(key: 'groups', label: '組織', icon: Icons.groups_outlined),
  GraphNodeIconOption(
    key: 'account_balance',
    label: '拠点',
    icon: Icons.account_balance_outlined,
  ),
  GraphNodeIconOption(key: 'place', label: '場所', icon: Icons.place_outlined),
  GraphNodeIconOption(key: 'event', label: '出来事', icon: Icons.event_outlined),
  GraphNodeIconOption(
    key: 'auto_awesome',
    label: 'アイテム',
    icon: Icons.auto_awesome_outlined,
  ),
  GraphNodeIconOption(
    key: 'menu_book',
    label: '記録',
    icon: Icons.menu_book_outlined,
  ),
  GraphNodeIconOption(key: 'shield', label: '陣営', icon: Icons.shield_outlined),
  GraphNodeIconOption(key: 'star', label: '重要', icon: Icons.star_outline),
  GraphNodeIconOption(key: 'flag', label: '旗印', icon: Icons.flag_outlined),
];

/// アイコン識別子から対応する `IconData` を返します。未設定または未知の場合は `null` です。
IconData? resolveGraphNodeIcon(String? iconKey) {
  if (iconKey == null || iconKey.isEmpty) return null;
  for (final option in kGraphNodeIconOptions) {
    if (option.key == iconKey) return option.icon;
  }
  return null;
}

/// ノード種別に対応する補助アイコンを返します。
IconData defaultIconForNodeType(GraphNodeType type) => switch (type) {
  GraphNodeType.character => Icons.person_outline,
  GraphNodeType.organization => Icons.groups_outlined,
  GraphNodeType.location => Icons.place_outlined,
  GraphNodeType.event => Icons.event_outlined,
  GraphNodeType.item => Icons.auto_awesome_outlined,
  GraphNodeType.custom => Icons.category_outlined,
};

/// ノード種別の表示名（カスタム種別名を考慮）を返します。
String resolveNodeTypeLabel(RelationshipGraph graph, GraphNode node) {
  if (node.type == GraphNodeType.custom && node.customTypeId != null) {
    final custom = graph.findCustomType(node.customTypeId!);
    if (custom != null && custom.label.trim().isNotEmpty) {
      return custom.label;
    }
  }
  return node.type.label;
}

/// 作品内の参照資料ファイル 1 件の概要情報を表します。
class GraphProjectMaterial {
  /// 各属性を指定して資料項目を生成します。
  const GraphProjectMaterial({
    required this.file,
    required this.fileName,
    required this.relativePath,
    required this.role,
    required this.title,
    this.aliases = const [],
    this.excerpt = '',
  });

  /// 実体ファイルです。
  final File file;

  /// ファイル名（拡張子付き）です。
  final String fileName;

  /// プロジェクト直下からのスラッシュ区切り相対パスです。
  final String relativePath;

  /// 所属するフォルダの役割です。
  final DirectoryRole role;

  /// 先頭見出しまたは拡張子を除いた表示タイトルです。
  final String title;

  /// 登場人物ファイル等から抽出した別名一覧です。
  final List<String> aliases;

  /// 本文の冒頭抜粋です。
  final String excerpt;
}

/// プロジェクト相対パスを境界・シンボリックリンク検証付きで解決します。
///
/// 対象が存在しない場合やパス逸脱を含む場合は `null` を返します。
File? resolveSafeProjectMaterialFile(Directory project, String? linkedPath) {
  if (linkedPath == null) return null;
  final trimmed = linkedPath.trim();
  if (trimmed.isEmpty ||
      trimmed.startsWith('/') ||
      trimmed.contains(r'\') ||
      trimmed.contains('\x00')) {
    return null;
  }

  final rootPath = p.normalize(project.absolute.path);
  try {
    if (FileSystemEntity.typeSync(rootPath, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }
  } on FileSystemException {
    return null;
  }

  final segments = trimmed.split('/');
  var current = rootPath;
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    if (segment.isEmpty ||
        segment == '.' ||
        segment == '..' ||
        segment.startsWith('.')) {
      return null;
    }
    current = p.join(current, segment);
    final expected = i == segments.length - 1
        ? FileSystemEntityType.file
        : FileSystemEntityType.directory;
    try {
      if (FileSystemEntity.typeSync(current, followLinks: false) != expected) {
        return null;
      }
    } on FileSystemException {
      return null;
    }
  }

  final normalizedTarget = p.normalize(current);
  if (!p.isWithin(rootPath, normalizedTarget)) {
    return null;
  }
  return File(normalizedTarget);
}

/// 指定ノード群のうち、`linkedPath` が設定されているものの実体が見つからないノード ID 集合を返します。
Set<String> detectBrokenLinkNodeIds(
  Directory project,
  Iterable<GraphNode> nodes,
) {
  final broken = <String>{};
  for (final node in nodes) {
    final linked = node.linkedPath;
    if (linked != null && linked.trim().isNotEmpty) {
      if (resolveSafeProjectMaterialFile(project, linked) == null) {
        broken.add(node.id);
      }
    }
  }
  return broken;
}

/// プロジェクト内の参照資料（登場人物・設定資料・プロット・エピソード案・メモ）を安全に収集します。
List<GraphProjectMaterial> collectGraphProjectMaterials({
  required LocalLibrary library,
  required Directory project,
}) {
  const extensions = {'.txt', '.md', '.markdown'};
  final referenceRoles = [
    DirectoryRole.characters,
    DirectoryRole.references,
    DirectoryRole.plots,
    DirectoryRole.ideas,
    DirectoryRole.notes,
  ];
  final headingPattern = RegExp(r'^\s*#\s+(.+?)\s*$');

  final root = Directory(p.normalize(project.absolute.path));
  final config = ProjectConfig.loadSafe(root);
  final resolved = config.resolveDirectories(root);

  // ネストした役割フォルダが親フォルダより優先されるよう、深いパス順に走査します。
  final roleDirs = <(DirectoryRole, Directory)>[
    for (final role in referenceRoles)
      if (resolved[role] != null) (role, resolved[role]!),
  ]..sort((a, b) => b.$2.path.length.compareTo(a.$2.path.length));

  final results = <GraphProjectMaterial>[];
  final seenPaths = <String>{};

  void collectInDir(Directory dir, DirectoryRole role, Directory roleRoot) {
    final List<FileSystemEntity> entries;
    try {
      if (FileSystemEntity.typeSync(dir.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      entries = dir.listSync(followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      return;
    }

    for (final entry in entries) {
      final name = p.basename(entry.path);
      if (name.startsWith('.')) continue;
      FileSystemEntityType entityType;
      try {
        entityType = FileSystemEntity.typeSync(entry.path, followLinks: false);
      } on FileSystemException {
        continue;
      }
      if (entityType == FileSystemEntityType.directory && entry is Directory) {
        collectInDir(entry, role, roleRoot);
      } else if (entityType == FileSystemEntityType.file &&
          entry is File &&
          extensions.contains(p.extension(name).toLowerCase())) {
        final normalized = p.normalize(entry.absolute.path);
        if (!seenPaths.add(normalized)) continue;
        final relativePath = p
            .split(p.relative(normalized, from: root.path))
            .join('/');

        var title = p.basenameWithoutExtension(name).trim();
        var aliases = const <String>[];
        var excerpt = '';

        try {
          final draft = library.read(entry);
          if (role == DirectoryRole.characters) {
            final parsed = CharacterGraphAnalyzer.parseCharacterFile(
              projectRoot: root,
              charactersDir: roleRoot,
              file: entry,
              content: draft.text,
            );
            title = parsed.name;
            aliases = parsed.aliases;
            excerpt = parsed.summary;
          } else {
            final lines = draft.text.split('\n');
            int? headingIndex;
            for (var i = 0; i < lines.length; i++) {
              final line = lines[i].trim();
              if (line.isEmpty) continue;
              final match = headingPattern.firstMatch(lines[i]);
              if (match != null) {
                final candidate = match.group(1)!.trim();
                if (candidate.isNotEmpty) {
                  title = candidate;
                  headingIndex = i;
                }
              }
              break;
            }
            final bodyLines = <String>[
              for (var i = 0; i < lines.length; i++)
                if (i != headingIndex && lines[i].trim().isNotEmpty)
                  lines[i].trim(),
            ];
            excerpt = bodyLines.take(3).join(' ');
          }
        } on LibraryException {
          // 読み取り不能なファイルもパス候補としては安全に表示します。
        } on FileSystemException {
          // ファイルアクセス失敗時はファイル名タイトルにフォールバックします。
        }

        results.add(
          GraphProjectMaterial(
            file: entry,
            fileName: name,
            relativePath: relativePath,
            role: role,
            title: title.isEmpty ? name : title,
            aliases: aliases,
            excerpt: excerpt,
          ),
        );
      }
    }
  }

  for (final (role, dir) in roleDirs) {
    collectInDir(dir, role, dir);
  }
  return results;
}

/// 役割に応じた既定の相関図ノード種別を返します。
GraphNodeType suggestNodeTypeForRole(DirectoryRole role) => switch (role) {
  DirectoryRole.characters => GraphNodeType.character,
  DirectoryRole.plots => GraphNodeType.event,
  DirectoryRole.ideas => GraphNodeType.event,
  DirectoryRole.references => GraphNodeType.location,
  DirectoryRole.notes => GraphNodeType.item,
  DirectoryRole.manuscripts => GraphNodeType.character,
};

/// 相関図ノードの詳細・連携資料プレビュー・リンク復旧シートを表示します。
Future<void> showGraphNodeDetailSheet(
  BuildContext context, {
  required GraphEditorController controller,
  required LocalLibrary library,
  required Directory project,
  required String nodeId,
  bool readOnly = false,
  void Function(File file)? onOpenFileForEdit,
  VoidCallback? onRequestEditNode,
  VoidCallback? onRequestStartConnection,
  void Function(GraphEdge edge)? onRequestEditEdge,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.38,
      maxChildSize: 0.94,
      builder: (sheetContext, scrollController) => GraphNodeDetailSheet(
        controller: controller,
        library: library,
        project: project,
        initialNodeId: nodeId,
        scrollController: scrollController,
        readOnly: readOnly,
        onOpenFileForEdit: onOpenFileForEdit == null
            ? null
            : (file) {
                Navigator.of(sheetContext).pop();
                onOpenFileForEdit(file);
              },
        onRequestEditNode: onRequestEditNode == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onRequestEditNode();
              },
        onRequestStartConnection: onRequestStartConnection == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onRequestStartConnection();
              },
        onRequestEditEdge: onRequestEditEdge == null
            ? null
            : (edge) {
                Navigator.of(sheetContext).pop();
                onRequestEditEdge(edge);
              },
      ),
    ),
  );
}

/// ノードの詳細情報、リンク資料プレビュー、リンク切れ復旧、接続エッジ一覧を表示するシートです。
class GraphNodeDetailSheet extends StatefulWidget {
  /// コントローラーと初期表示ノード ID を指定して生成します。
  const GraphNodeDetailSheet({
    super.key,
    required this.controller,
    required this.library,
    required this.project,
    required this.initialNodeId,
    this.scrollController,
    this.readOnly = false,
    this.onOpenFileForEdit,
    this.onRequestEditNode,
    this.onRequestStartConnection,
    this.onRequestEditEdge,
  });

  /// 相関図の状態コントローラーです。
  final GraphEditorController controller;

  /// 資料を安全に読み込むためのローカルライブラリです。
  final LocalLibrary library;

  /// 対象の作品ディレクトリです。
  final Directory project;

  /// 初期表示するノードの ID です。
  final String initialNodeId;

  /// ボトムシートと連動するスクロールコントローラーです。
  final ScrollController? scrollController;

  /// 閲覧専用モードとして編集操作を隠すかどうかです。
  final bool readOnly;

  /// 紐づく資料ファイルを執筆タブで開くコールバックです。
  final void Function(File file)? onOpenFileForEdit;

  /// ノード編集シートを開くコールバックです。
  final VoidCallback? onRequestEditNode;

  /// このノードを起点に 2 タップ接続を開始するコールバックです。
  final VoidCallback? onRequestStartConnection;

  /// 接続エッジの編集シートを開くコールバックです。
  final void Function(GraphEdge edge)? onRequestEditEdge;

  @override
  State<GraphNodeDetailSheet> createState() => _GraphNodeDetailSheetState();
}

class _GraphNodeDetailSheetState extends State<GraphNodeDetailSheet> {
  late String _currentNodeId = widget.initialNodeId;
  bool _showAllRelinkCandidates = false;

  Future<void> _confirmDeleteNode(GraphNode node) async {
    final confirmed = await confirmAction(
      context,
      title: 'ノードを削除',
      message: '「${node.label}」と、接続されている関係線を削除しますか？（作品内の資料ファイル自体は削除されません）',
      confirmLabel: '削除',
    );
    if (!confirmed || !mounted) return;
    widget.controller.deleteNode(node.id);
    Navigator.of(context).pop();
  }

  List<GraphProjectMaterial> _suggestRelinkMaterials(
    GraphNode node,
    List<GraphProjectMaterial> allMaterials,
  ) {
    final oldBase = node.linkedPath != null
        ? p.basenameWithoutExtension(node.linkedPath!).toLowerCase()
        : '';
    final labelLower = node.label.trim().toLowerCase();

    final scored = <({GraphProjectMaterial item, int score})>[];
    for (final item in allMaterials) {
      var score = 0;
      final itemTitle = item.title.toLowerCase();
      final itemBase = p.basenameWithoutExtension(item.fileName).toLowerCase();
      if (labelLower.isNotEmpty &&
          (itemTitle == labelLower || itemBase == labelLower)) {
        score += 10;
      } else if (labelLower.isNotEmpty &&
          (itemTitle.contains(labelLower) || labelLower.contains(itemTitle))) {
        score += 5;
      }
      if (oldBase.isNotEmpty && (itemBase == oldBase || itemTitle == oldBase)) {
        score += 8;
      }
      if (node.type == GraphNodeType.character &&
          item.role == DirectoryRole.characters) {
        score += 2;
      }
      scored.add((item: item, score: score));
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0
          ? cmp
          : a.item.relativePath.compareTo(b.item.relativePath);
    });
    return [for (final entry in scored) entry.item];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final tokens = NovellogTokens.of(context);
        final graph = widget.controller.graph;
        final node = graph.findNode(_currentNodeId);

        if (node == null) {
          return NovellogEmptyState(
            icon: Icons.info_outline,
            title: 'ノードが見つかりません',
            message: '対象ノードは削除されたか、別の相関図へ切り替わりました。',
            action: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('閉じる'),
            ),
          );
        }

        final colorSet = tokens.graphColorByName(node.color);
        final isPinned =
            widget.controller.layout.positions[node.id]?.pinned ?? false;
        final isEgoFocused = widget.controller.egoFocusNodeId == node.id;
        final typeLabel = resolveNodeTypeLabel(graph, node);
        final connectedEdges = graph.edgesForNode(node.id);
        final iconData = resolveGraphNodeIcon(node.icon);
        final initialChar = node.label.characters.isEmpty
            ? '?'
            : node.label.characters.first;

        final linkedPath = node.linkedPath;
        final hasLink = linkedPath != null && linkedPath.trim().isNotEmpty;
        final resolvedFile = hasLink
            ? resolveSafeProjectMaterialFile(widget.project, linkedPath)
            : null;
        final isBrokenLink = hasLink && resolvedFile == null;

        String? materialPreviewText;
        String? materialReadError;
        if (resolvedFile != null) {
          try {
            materialPreviewText = widget.library.read(resolvedFile).text;
          } on LibraryException catch (error) {
            materialReadError = error.message;
          } on FileSystemException {
            materialReadError = '連携資料を読み込めませんでした。';
          }
        }

        final relinkCandidates = isBrokenLink
            ? _suggestRelinkMaterials(
                node,
                collectGraphProjectMaterials(
                  library: widget.library,
                  project: widget.project,
                ),
              )
            : const <GraphProjectMaterial>[];
        final displayedCandidates = _showAllRelinkCandidates
            ? relinkCandidates
            : relinkCandidates.take(3).toList();

        return ListView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.lg,
            tokens.spacing.xs,
            tokens.spacing.lg,
            tokens.spacing.xl,
          ),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colorSet.background,
                    borderRadius: tokens.radius.mediumBorderRadius,
                    border: Border.all(color: colorSet.border, width: 1.8),
                  ),
                  alignment: Alignment.center,
                  child: iconData != null
                      ? Icon(iconData, color: colorSet.foreground, size: 24)
                      : Text(
                          initialChar,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colorSet.foreground,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                SizedBox(width: tokens.spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        node.label,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (node.subtitle.isNotEmpty) ...[
                        SizedBox(height: tokens.spacing.xs),
                        Text(
                          node.subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: tokens.spacing.md),
            Wrap(
              spacing: tokens.spacing.sm,
              runSpacing: tokens.spacing.sm,
              children: [
                NovellogStatusBadge(
                  label: typeLabel,
                  kind: NovellogStatusKind.info,
                  icon: defaultIconForNodeType(node.type),
                  compact: true,
                ),
                NovellogStatusBadge(
                  label: '形状: ${node.shape.label}',
                  kind: NovellogStatusKind.saved,
                  icon: Icons.pentagon_outlined,
                  compact: true,
                ),
                if (isPinned)
                  const NovellogStatusBadge(
                    label: '位置固定中',
                    kind: NovellogStatusKind.editing,
                    icon: Icons.push_pin_outlined,
                    compact: true,
                  ),
                if (isBrokenLink)
                  const NovellogStatusBadge(
                    label: 'リンク切れ',
                    kind: NovellogStatusKind.conflict,
                    icon: Icons.link_off,
                    compact: true,
                  ),
              ],
            ),
            SizedBox(height: tokens.spacing.md),
            Wrap(
              spacing: tokens.spacing.sm,
              runSpacing: tokens.spacing.sm,
              children: [
                FilterChip(
                  avatar: Icon(
                    isEgoFocused ? Icons.hub : Icons.hub_outlined,
                    size: 18,
                  ),
                  label: Text(isEgoFocused ? '1ホップ絞り込み中' : '1ホップ絞り込み'),
                  selected: isEgoFocused,
                  onSelected: (_) => widget.controller.toggleEgoFocus(node.id),
                ),
                if (!widget.readOnly) ...[
                  FilterChip(
                    avatar: const Icon(Icons.push_pin_outlined, size: 18),
                    label: Text(isPinned ? '固定を解除' : '位置を固定'),
                    selected: isPinned,
                    onSelected: (value) =>
                        widget.controller.setNodePinned(node.id, value),
                  ),
                  if (widget.onRequestEditNode != null)
                    ActionChip(
                      avatar: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('ノードを編集'),
                      onPressed: widget.onRequestEditNode,
                    ),
                  if (widget.onRequestStartConnection != null)
                    ActionChip(
                      avatar: const Icon(Icons.add_link, size: 18),
                      label: const Text('相手と接続'),
                      onPressed: widget.onRequestStartConnection,
                    ),
                  ActionChip(
                    avatar: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: scheme.error,
                    ),
                    label: Text('削除', style: TextStyle(color: scheme.error)),
                    onPressed: () => _confirmDeleteNode(node),
                  ),
                ],
              ],
            ),
            if (node.note.isNotEmpty) ...[
              SizedBox(height: tokens.spacing.lg),
              NovellogSectionCard(
                title: 'メモ・説明',
                child: SelectableText(
                  node.note,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
                ),
              ),
            ],
            SizedBox(height: tokens.spacing.lg),
            if (isBrokenLink) ...[
              NovellogErrorBanner(
                isWarning: true,
                title: '連携資料が見つかりません',
                message:
                    '「$linkedPath」が削除または移動されています。ノード自体は保持されているため、別の資料へ再リンクするか独立ノードへ切り替えられます。',
                actionLabel: widget.readOnly ? null : '独立ノードにする（リンク解除）',
                onAction: widget.readOnly
                    ? null
                    : () {
                        widget.controller.updateNode(
                          node.copyWith(clearLinkedPath: true),
                        );
                      },
              ),
              if (!widget.readOnly && relinkCandidates.isNotEmpty) ...[
                SizedBox(height: tokens.spacing.md),
                NovellogSectionCard(
                  title: '再リンク候補の資料',
                  subtitle: 'タップするとこのノードの連携先を更新します',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final candidate in displayedCandidates)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.link_outlined),
                          title: Text(candidate.title),
                          subtitle: Text(
                            '${candidate.role.label} · ${candidate.relativePath}',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: () {
                              widget.controller.updateNode(
                                node.copyWith(
                                  linkedPath: candidate.relativePath,
                                ),
                              );
                            },
                            child: const Text('再リンク'),
                          ),
                        ),
                      if (relinkCandidates.length > 3 &&
                          !_showAllRelinkCandidates)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _showAllRelinkCandidates = true),
                            child: Text(
                              'すべての資料を表示（全 ${relinkCandidates.length} 件）',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ] else if (resolvedFile != null) ...[
              NovellogSectionCard(
                title: '連携中の作品資料',
                subtitle: linkedPath,
                trailing: widget.onOpenFileForEdit != null
                    ? FilledButton.tonalIcon(
                        onPressed: () =>
                            widget.onOpenFileForEdit!(resolvedFile),
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text('執筆タブで編集'),
                      )
                    : null,
                child: materialReadError != null
                    ? Text(
                        materialReadError,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: tokens.status.error,
                        ),
                      )
                    : (materialPreviewText == null ||
                          materialPreviewText.trim().isEmpty)
                    ? Text(
                        'この資料にはまだ本文がありません。',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            materialPreviewText,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.6,
                            ),
                          ),
                        ),
                      ),
              ),
            ] else ...[
              NovellogSectionCard(
                title: '連携資料',
                child: Text(
                  '独立ノードです（作品内の資料ファイルには紐づいていません）。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            SizedBox(height: tokens.spacing.lg),
            NovellogSectionCard(
              title: 'つながりのある要素（${connectedEdges.length} 件）',
              child: connectedEdges.isEmpty
                  ? Text(
                      'まだ接続されている関係はありません。',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : Column(
                      children: [
                        for (final edge in connectedEdges)
                          _buildConnectedEdgeTile(
                            context: context,
                            graph: graph,
                            currentNode: node,
                            edge: edge,
                            tokens: tokens,
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildConnectedEdgeTile({
    required BuildContext context,
    required RelationshipGraph graph,
    required GraphNode currentNode,
    required GraphEdge edge,
    required NovellogTokens tokens,
  }) {
    final theme = Theme.of(context);
    final isSource = edge.source == currentNode.id;
    final partnerId = edge.otherOf(currentNode.id);
    final partner = graph.findNode(partnerId);
    final partnerName = partner?.label ?? partnerId;
    final edgeColor = tokens.graphColorByName(edge.color);

    final arrowSymbol = switch (edge.direction) {
      GraphEdgeDirection.none => '―',
      GraphEdgeDirection.forward => isSource ? '→' : '←',
      GraphEdgeDirection.bidirectional => '↔',
    };

    final labelParts = <String>[];
    if (edge.direction == GraphEdgeDirection.bidirectional &&
        edge.reverseLabel != null &&
        edge.reverseLabel!.trim().isNotEmpty) {
      final outgoing = isSource ? edge.label : edge.reverseLabel!;
      final incoming = isSource ? edge.reverseLabel! : edge.label;
      if (outgoing.isNotEmpty) labelParts.add('→ $outgoing');
      if (incoming.isNotEmpty) labelParts.add('← $incoming');
    } else if (edge.label.isNotEmpty) {
      labelParts.add(edge.label);
    }
    if (edge.lineStyle != GraphEdgeLineStyle.solid) {
      labelParts.add(edge.lineStyle.label);
    }

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: edgeColor.background,
          shape: BoxShape.circle,
          border: Border.all(color: edgeColor.border),
        ),
        alignment: Alignment.center,
        child: Text(
          arrowSymbol,
          style: theme.textTheme.titleSmall?.copyWith(
            color: edgeColor.foreground,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      title: Text(partnerName),
      subtitle: labelParts.isEmpty ? null : Text(labelParts.join(' · ')),
      onTap: partner == null
          ? null
          : () {
              widget.controller.selectNode(partner.id);
              setState(() {
                _currentNodeId = partner.id;
                _showAllRelinkCandidates = false;
              });
            },
      trailing: (!widget.readOnly && widget.onRequestEditEdge != null)
          ? IconButton(
              tooltip: '関係を編集',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => widget.onRequestEditEdge!(edge),
            )
          : null,
    );
  }
}

/// 相関図ノードの新規作成または編集ボトムシートを表示します。
Future<GraphNode?> showGraphNodeEditSheet(
  BuildContext context, {
  required GraphEditorController controller,
  required LocalLibrary library,
  required Directory project,
  GraphNode? initialNode,
  Offset? initialCanvasPosition,
}) {
  return showModalBottomSheet<GraphNode>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (_, scrollController) => GraphNodeEditSheet(
        controller: controller,
        library: library,
        project: project,
        initialNode: initialNode,
        initialCanvasPosition: initialCanvasPosition,
        scrollController: scrollController,
      ),
    ),
  );
}

/// 既存資料からの選択または独立ノードとしての作成・スタイル編集を行うシートです。
class GraphNodeEditSheet extends StatefulWidget {
  /// コントローラーと編集対象（新規時は `null`）を指定して生成します。
  const GraphNodeEditSheet({
    super.key,
    required this.controller,
    required this.library,
    required this.project,
    this.initialNode,
    this.initialCanvasPosition,
    this.scrollController,
  });

  /// 相関図の状態コントローラーです。
  final GraphEditorController controller;

  /// 資料一覧を安全に読み込むローカルライブラリです。
  final LocalLibrary library;

  /// 対象の作品ディレクトリです。
  final Directory project;

  /// 編集対象の既存ノードです。新規作成時は `null` を指定します。
  final GraphNode? initialNode;

  /// 新規作成時の初期配置座標（グラフ座標系）です。
  final Offset? initialCanvasPosition;

  /// シート用のスクロールコントローラーです。
  final ScrollController? scrollController;

  @override
  State<GraphNodeEditSheet> createState() => _GraphNodeEditSheetState();
}

class _GraphNodeEditSheetState extends State<GraphNodeEditSheet> {
  late final List<GraphProjectMaterial> _materials;
  late bool _linkMaterialMode;
  DirectoryRole? _roleFilter;
  String? _linkedPath;

  late final TextEditingController _labelController;
  late final TextEditingController _subtitleController;
  late final TextEditingController _noteController;

  late GraphNodeType _type;
  String? _customTypeId;
  late GraphNodeShape _shape;
  late String _color;
  String? _icon;
  late bool _pinned;
  String? _errorText;

  bool get _isEditing => widget.initialNode != null;

  @override
  void initState() {
    super.initState();
    _materials = collectGraphProjectMaterials(
      library: widget.library,
      project: widget.project,
    );
    final node = widget.initialNode;
    if (node != null) {
      _linkMaterialMode =
          node.linkedPath != null && node.linkedPath!.trim().isNotEmpty;
      _linkedPath = node.linkedPath;
      _labelController = TextEditingController(text: node.label);
      _subtitleController = TextEditingController(text: node.subtitle);
      _noteController = TextEditingController(text: node.note);
      _type = node.type;
      _customTypeId = node.customTypeId;
      _shape = node.shape;
      _color = node.color;
      _icon = node.icon;
      _pinned = widget.controller.layout.positions[node.id]?.pinned ?? false;
    } else {
      _linkMaterialMode = false;
      _linkedPath = null;
      _labelController = TextEditingController();
      _subtitleController = TextEditingController();
      _noteController = TextEditingController();
      _type = GraphNodeType.character;
      _customTypeId = null;
      _shape = defaultShapeForNodeType(GraphNodeType.character);
      _color = defaultColorForNodeType(GraphNodeType.character);
      _icon = null;
      _pinned = false;
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _subtitleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _selectPresetType(GraphNodeType nextType, {String? customId}) {
    setState(() {
      _type = nextType;
      _customTypeId = nextType == GraphNodeType.custom ? customId : null;
      if (nextType == GraphNodeType.custom && customId != null) {
        final def = widget.controller.graph.findCustomType(customId);
        if (def != null) {
          _shape = def.shape;
          _color = def.defaultColor;
          _icon = def.icon;
          return;
        }
      }
      _shape = defaultShapeForNodeType(nextType);
      _color = defaultColorForNodeType(nextType);
    });
  }

  void _applySelectedMaterial(GraphProjectMaterial material) {
    setState(() {
      _linkedPath = material.relativePath;
      _errorText = null;
      if (!_isEditing || _labelController.text.trim().isEmpty) {
        _labelController.text = material.title;
      }
      if (!_isEditing) {
        final suggestedType = suggestNodeTypeForRole(material.role);
        _type = suggestedType;
        _customTypeId = null;
        _shape = defaultShapeForNodeType(suggestedType);
        _color = defaultColorForNodeType(suggestedType);
      }
      if (_subtitleController.text.trim().isEmpty &&
          material.aliases.isNotEmpty) {
        _subtitleController.text = material.aliases.join(' / ');
      }
      if (_noteController.text.trim().isEmpty && material.excerpt.isNotEmpty) {
        _noteController.text = material.excerpt;
      }
    });
  }

  Future<void> _promptCreateCustomType() async {
    final name = await askName(
      context,
      'カスタム種別を追加',
      '種別名（例: 魔法・勢力・時代）',
      validator: (trimmed) => trimmed.isEmpty ? '種別名を入力してください。' : null,
    );
    if (!mounted || name == null) return;
    final created = CustomNodeTypeDefinition(
      id: GraphIds.generateCustomTypeId(),
      label: name,
      shape: _shape,
      defaultColor: _color,
      icon: _icon,
    );
    widget.controller.upsertCustomNodeType(created);
    _selectPresetType(GraphNodeType.custom, customId: created.id);
  }

  Future<void> _confirmDelete() async {
    final existing = widget.initialNode;
    if (existing == null) return;
    final confirmed = await confirmAction(
      context,
      title: 'ノードを削除',
      message: '「${existing.label}」を削除しますか？',
      confirmLabel: '削除',
    );
    if (!confirmed || !mounted) return;
    widget.controller.deleteNode(existing.id);
    Navigator.of(context).pop();
  }

  void _submit() {
    final label = _labelController.text.trim();
    if (label.isEmpty) {
      setState(() => _errorText = 'ノードの名前を入力してください。');
      return;
    }

    final effectiveLinkedPath =
        (_linkMaterialMode &&
            _linkedPath != null &&
            _linkedPath!.trim().isNotEmpty)
        ? _linkedPath!.trim()
        : null;

    final existing = widget.initialNode;
    if (existing == null) {
      final created = widget.controller.addNode(
        label: label,
        type: _type,
        customTypeId: _type == GraphNodeType.custom ? _customTypeId : null,
        subtitle: _subtitleController.text.trim(),
        note: _noteController.text.trim(),
        linkedPath: effectiveLinkedPath,
        shape: _shape,
        color: _color,
        icon: _icon,
        x: widget.initialCanvasPosition?.dx,
        y: widget.initialCanvasPosition?.dy,
        pinned: _pinned,
      );
      Navigator.of(context).pop(created);
    } else {
      final updated = existing.copyWith(
        label: label,
        type: _type,
        customTypeId: _type == GraphNodeType.custom ? _customTypeId : null,
        clearCustomTypeId: _type != GraphNodeType.custom,
        subtitle: _subtitleController.text.trim(),
        note: _noteController.text.trim(),
        linkedPath: effectiveLinkedPath,
        clearLinkedPath: effectiveLinkedPath == null,
        shape: _shape,
        color: _color,
        icon: _icon,
        clearIcon: _icon == null,
      );
      widget.controller.updateNode(updated);
      widget.controller.setNodePinned(existing.id, _pinned);
      Navigator.of(context).pop(updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = NovellogTokens.of(context);
    final customTypes = widget.controller.graph.customTypes;
    final filteredMaterials = _roleFilter == null
        ? _materials
        : _materials.where((m) => m.role == _roleFilter).toList();

    const referenceRoles = [
      DirectoryRole.characters,
      DirectoryRole.references,
      DirectoryRole.plots,
      DirectoryRole.ideas,
      DirectoryRole.notes,
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        controller: widget.scrollController,
        padding: EdgeInsets.fromLTRB(
          tokens.spacing.lg,
          tokens.spacing.xs,
          tokens.spacing.lg,
          tokens.spacing.xl,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _isEditing ? 'ノードを編集' : 'ノードを追加',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_isEditing)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: _confirmDelete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('削除'),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.add_box_outlined, size: 18),
                label: Text('独立ノード'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.folder_open_outlined, size: 18),
                label: Text('既存の資料から選択'),
              ),
            ],
            selected: {_linkMaterialMode},
            onSelectionChanged: (selection) {
              setState(() {
                _linkMaterialMode = selection.first;
              });
            },
          ),
          if (_linkMaterialMode) ...[
            SizedBox(height: tokens.spacing.md),
            NovellogSectionCard(
              title: '作品資料と連携',
              subtitle: _linkedPath != null
                  ? '選択中: $_linkedPath'
                  : '登場人物や設定資料を選ぶと名前・概要を取り込みます',
              trailing: _linkedPath != null
                  ? TextButton(
                      onPressed: () => setState(() => _linkedPath = null),
                      child: const Text('解除'),
                    )
                  : null,
              child: _materials.isEmpty
                  ? Text(
                      '連携できる資料ファイル（登場人物・設定資料・プロット・エピソード案・メモ）がまだありません。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Padding(
                                padding: EdgeInsets.only(
                                  right: tokens.spacing.xs,
                                ),
                                child: ChoiceChip(
                                  label: const Text('すべて'),
                                  selected: _roleFilter == null,
                                  onSelected: (selected) {
                                    if (selected) {
                                      setState(() => _roleFilter = null);
                                    }
                                  },
                                ),
                              ),
                              for (final role in referenceRoles)
                                Padding(
                                  padding: EdgeInsets.only(
                                    right: tokens.spacing.xs,
                                  ),
                                  child: ChoiceChip(
                                    label: Text(role.label),
                                    selected: _roleFilter == role,
                                    onSelected: (selected) {
                                      setState(() {
                                        _roleFilter = selected ? role : null;
                                      });
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(height: tokens.spacing.sm),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 170),
                          child: filteredMaterials.isEmpty
                              ? Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: tokens.spacing.md,
                                  ),
                                  child: Text(
                                    'この分類の資料はありません。',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: filteredMaterials.length,
                                  itemBuilder: (context, index) {
                                    final item = filteredMaterials[index];
                                    final isSelected =
                                        _linkedPath == item.relativePath;
                                    return ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      selected: isSelected,
                                      leading: Icon(
                                        isSelected
                                            ? Icons.check_circle
                                            : Icons.description_outlined,
                                        size: 20,
                                      ),
                                      title: Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        '${item.role.label} · ${item.relativePath}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onTap: () => _applySelectedMaterial(item),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
            ),
          ],
          SizedBox(height: tokens.spacing.md),
          TextField(
            controller: _labelController,
            decoration: InputDecoration(
              labelText: '名前・見出し',
              hintText: '例: 朝霧 蓮、古書組合、時計塔',
              errorText: _errorText,
            ),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
          ),
          SizedBox(height: tokens.spacing.md),
          TextField(
            controller: _subtitleController,
            decoration: const InputDecoration(
              labelText: '肩書き・別名・補足（任意）',
              hintText: '例: 主人公 / 古書店員',
            ),
          ),
          SizedBox(height: tokens.spacing.md),
          Text('種別', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            children: [
              for (final preset in GraphNodeType.values.where(
                (t) => t != GraphNodeType.custom,
              ))
                ChoiceChip(
                  label: Text(preset.label),
                  selected: _type == preset,
                  onSelected: (_) => _selectPresetType(preset),
                ),
              for (final custom in customTypes)
                ChoiceChip(
                  label: Text(custom.label),
                  selected:
                      _type == GraphNodeType.custom &&
                      _customTypeId == custom.id,
                  onSelected: (_) => _selectPresetType(
                    GraphNodeType.custom,
                    customId: custom.id,
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: const Text('カスタム種別'),
                onPressed: _promptCreateCustomType,
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          Text('形状', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            children: [
              for (final shapeOption in GraphNodeShape.values)
                ChoiceChip(
                  label: Text(shapeOption.label),
                  selected: _shape == shapeOption,
                  onSelected: (_) => setState(() => _shape = shapeOption),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          Text('テーマカラー', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          _GraphPaletteSelector(
            selectedKey: _color,
            onSelected: (nextColor) => setState(() => _color = nextColor),
          ),
          SizedBox(height: tokens.spacing.md),
          Text('アイコン', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            children: [
              ChoiceChip(
                label: const Text('頭文字'),
                selected: _icon == null,
                onSelected: (_) => setState(() => _icon = null),
              ),
              for (final option in kGraphNodeIconOptions)
                ChoiceChip(
                  avatar: Icon(option.icon, size: 18),
                  label: Text(option.label),
                  selected: _icon == option.key,
                  onSelected: (_) => setState(() => _icon = option.key),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          TextField(
            controller: _noteController,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'メモ・詳細説明（任意）',
              alignLabelWithHint: true,
            ),
          ),
          SizedBox(height: tokens.spacing.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('位置をピン留め固定する'),
            subtitle: const Text('自動レイアウト実行時もこのノードの座標を維持します'),
            value: _pinned,
            onChanged: (value) => setState(() => _pinned = value),
          ),
          SizedBox(height: tokens.spacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('キャンセル'),
              ),
              SizedBox(width: tokens.spacing.sm),
              FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.check, size: 18),
                label: Text(_isEditing ? '更新する' : '追加する'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 相関図エッジ（関係線）の新規作成または編集ボトムシートを表示します。
Future<GraphEdge?> showGraphEdgeEditSheet(
  BuildContext context, {
  required GraphEditorController controller,
  GraphEdge? initialEdge,
  String? initialSourceId,
  String? initialTargetId,
}) {
  return showModalBottomSheet<GraphEdge>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (_, scrollController) => GraphEdgeEditSheet(
        controller: controller,
        initialEdge: initialEdge,
        initialSourceId: initialSourceId,
        initialTargetId: initialTargetId,
        scrollController: scrollController,
      ),
    ),
  );
}

/// エッジの起点・終点・方向・双方向ラベル・色・線種を編集するシートです。
class GraphEdgeEditSheet extends StatefulWidget {
  /// コントローラーと初期エッジ（新規時は `null`）を指定して生成します。
  const GraphEdgeEditSheet({
    super.key,
    required this.controller,
    this.initialEdge,
    this.initialSourceId,
    this.initialTargetId,
    this.scrollController,
  });

  /// 相関図の状態コントローラーです。
  final GraphEditorController controller;

  /// 編集対象の既存エッジです。新規作成時は `null` です。
  final GraphEdge? initialEdge;

  /// 新規作成時の初期起点ノード ID です。
  final String? initialSourceId;

  /// 新規作成時の初期終点ノード ID です。
  final String? initialTargetId;

  /// シート用のスクロールコントローラーです。
  final ScrollController? scrollController;

  @override
  State<GraphEdgeEditSheet> createState() => _GraphEdgeEditSheetState();
}

class _GraphEdgeEditSheetState extends State<GraphEdgeEditSheet> {
  late String _sourceId;
  late String _targetId;
  late GraphEdgeDirection _direction;
  late final TextEditingController _labelController;
  late final TextEditingController _reverseLabelController;
  late final TextEditingController _noteController;
  late String _color;
  late GraphEdgeLineStyle _lineStyle;
  String? _errorText;

  bool get _isEditing => widget.initialEdge != null;

  @override
  void initState() {
    super.initState();
    final nodes = widget.controller.graph.nodes;
    final edge = widget.initialEdge;
    if (edge != null) {
      _sourceId = edge.source;
      _targetId = edge.target;
      _direction = edge.direction;
      _labelController = TextEditingController(text: edge.label);
      _reverseLabelController = TextEditingController(
        text: edge.reverseLabel ?? '',
      );
      _noteController = TextEditingController(text: edge.note);
      _color = edge.color;
      _lineStyle = edge.lineStyle;
    } else {
      final firstId = nodes.isNotEmpty ? nodes.first.id : '';
      _sourceId =
          (widget.initialSourceId != null &&
              nodes.any((n) => n.id == widget.initialSourceId))
          ? widget.initialSourceId!
          : firstId;
      _targetId =
          (widget.initialTargetId != null &&
              widget.initialTargetId != _sourceId &&
              nodes.any((n) => n.id == widget.initialTargetId))
          ? widget.initialTargetId!
          : nodes
                .firstWhere(
                  (n) => n.id != _sourceId,
                  orElse: () => nodes.isNotEmpty
                      ? nodes.last
                      : const GraphNode(id: '', label: ''),
                )
                .id;
      _direction = GraphEdgeDirection.forward;
      _labelController = TextEditingController();
      _reverseLabelController = TextEditingController();
      _noteController = TextEditingController();
      _color = 'slate';
      _lineStyle = GraphEdgeLineStyle.solid;
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _reverseLabelController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _swapEndpoints() {
    setState(() {
      final tmp = _sourceId;
      _sourceId = _targetId;
      _targetId = tmp;
      _errorText = null;
    });
  }

  Future<void> _confirmDelete() async {
    final edge = widget.initialEdge;
    if (edge == null) return;
    final confirmed = await confirmAction(
      context,
      title: '関係を削除',
      message: 'この関係線を削除しますか？',
      confirmLabel: '削除',
    );
    if (!confirmed || !mounted) return;
    widget.controller.deleteEdge(edge.id);
    Navigator.of(context).pop();
  }

  void _submit() {
    if (_sourceId.isEmpty || _targetId.isEmpty || _sourceId == _targetId) {
      setState(() => _errorText = '異なる 2 つのノードを選択してください。');
      return;
    }

    final label = _labelController.text.trim();
    final rawReverse = _reverseLabelController.text.trim();
    final reverseLabel =
        (_direction == GraphEdgeDirection.bidirectional &&
            rawReverse.isNotEmpty)
        ? rawReverse
        : null;
    final note = _noteController.text.trim();

    final existing = widget.initialEdge;
    if (existing == null) {
      final created = widget.controller.addEdge(
        source: _sourceId,
        target: _targetId,
        direction: _direction,
        label: label,
        reverseLabel: reverseLabel,
        color: _color,
        lineStyle: _lineStyle,
        note: note,
      );
      if (created != null) {
        widget.controller.selectEdge(created.id);
      }
      Navigator.of(context).pop(created);
    } else {
      final updated = existing.copyWith(
        source: _sourceId,
        target: _targetId,
        direction: _direction,
        label: label,
        reverseLabel: reverseLabel,
        clearReverseLabel: reverseLabel == null,
        color: _color,
        lineStyle: _lineStyle,
        note: note,
      );
      widget.controller.updateEdge(updated);
      Navigator.of(context).pop(updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = NovellogTokens.of(context);
    final nodes = widget.controller.graph.nodes;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        controller: widget.scrollController,
        padding: EdgeInsets.fromLTRB(
          tokens.spacing.lg,
          tokens.spacing.xs,
          tokens.spacing.lg,
          tokens.spacing.xl,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _isEditing ? '関係を編集' : '関係を追加',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_isEditing)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: _confirmDelete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('削除'),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          Row(
            children: [
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: '起点ノード'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: nodes.any((n) => n.id == _sourceId)
                          ? _sourceId
                          : null,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final node in nodes)
                          DropdownMenuItem(
                            value: node.id,
                            child: Text(
                              node.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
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
              ),
              IconButton(
                tooltip: '起点と相手を入れ替え',
                onPressed: _swapEndpoints,
                icon: const Icon(Icons.swap_horiz),
              ),
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: '相手ノード'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: nodes.any((n) => n.id == _targetId)
                          ? _targetId
                          : null,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final node in nodes)
                          DropdownMenuItem(
                            value: node.id,
                            child: Text(
                              node.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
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
              ),
            ],
          ),
          if (_errorText != null) ...[
            SizedBox(height: tokens.spacing.xs),
            Text(
              _errorText!,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ],
          SizedBox(height: tokens.spacing.md),
          Text('向き', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            children: [
              for (final dir in GraphEdgeDirection.values)
                ChoiceChip(
                  label: Text(switch (dir) {
                    GraphEdgeDirection.none => '方向なし (―)',
                    GraphEdgeDirection.forward => '一方向 (→)',
                    GraphEdgeDirection.bidirectional => '双方向 (↔)',
                  }),
                  selected: _direction == dir,
                  onSelected: (_) => setState(() => _direction = dir),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          TextField(
            controller: _labelController,
            decoration: InputDecoration(
              labelText: _direction == GraphEdgeDirection.bidirectional
                  ? '関係ラベル（起点 → 相手 / 共通）'
                  : '関係ラベル（任意）',
              hintText: '例: 幼馴染、所属、ライバル、師匠',
            ),
          ),
          if (_direction == GraphEdgeDirection.bidirectional) ...[
            SizedBox(height: tokens.spacing.md),
            TextField(
              controller: _reverseLabelController,
              decoration: const InputDecoration(
                labelText: '逆方向ラベル（相手 → 起点・任意）',
                hintText: '非対称な関係の場合に入力（例: 弟子、雇用主）',
              ),
            ),
          ],
          SizedBox(height: tokens.spacing.md),
          Text('線種', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            children: [
              for (final style in GraphEdgeLineStyle.values)
                ChoiceChip(
                  label: Text(style.label),
                  selected: _lineStyle == style,
                  onSelected: (_) => setState(() => _lineStyle = style),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          Text('テーマカラー', style: theme.textTheme.titleSmall),
          SizedBox(height: tokens.spacing.xs),
          _GraphPaletteSelector(
            selectedKey: _color,
            onSelected: (nextColor) => setState(() => _color = nextColor),
          ),
          SizedBox(height: tokens.spacing.md),
          TextField(
            controller: _noteController,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'メモ（任意）',
              alignLabelWithHint: true,
            ),
          ),
          SizedBox(height: tokens.spacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('キャンセル'),
              ),
              SizedBox(width: tokens.spacing.sm),
              FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.check, size: 18),
                label: Text(_isEditing ? '更新する' : '追加する'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GraphPaletteSelector extends StatelessWidget {
  const _GraphPaletteSelector({
    required this.selectedKey,
    required this.onSelected,
  });

  final String selectedKey;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = NovellogTokens.of(context);
    final theme = Theme.of(context);

    return Wrap(
      spacing: tokens.spacing.sm,
      runSpacing: tokens.spacing.xs,
      children: [
        for (final paletteKey in NovellogGraphPaletteKey.values)
          Builder(
            builder: (context) {
              final colorSet = tokens.graphColor(paletteKey);
              final isSelected = selectedKey == paletteKey.name;
              return InkWell(
                borderRadius: tokens.radius.smallBorderRadius,
                onTap: () => onSelected(paletteKey.name),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 38),
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing.sm + 2,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorSet.background,
                    borderRadius: tokens.radius.smallBorderRadius,
                    border: Border.all(
                      color: isSelected ? colorSet.foreground : colorSet.border,
                      width: isSelected ? 2.2 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: colorSet.foreground,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        paletteKey.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colorSet.foreground,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
