import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/character_graph.dart';
import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../graph/graph_repository.dart';
import '../local_library.dart';
import '../project/project_config.dart';
import 'dialogs.dart';
import 'graph/relationship_graph_view.dart';

/// 「人物」タブ内の表示モード（相関図キャンバスまたは人物カード一覧）を表します。
enum CharactersTabMode {
  /// 相関図キャンバスを表示します。
  graph,

  /// 登場人物カード一覧を表示します。
  list,
}

class _CharacterCardEntry {
  const _CharacterCardEntry({
    required this.profile,
    required this.mentionCount,
    required this.appearingFiles,
  });

  final CharacterProfile profile;
  final int mentionCount;
  final List<CharacterFileAppearance> appearingFiles;
}

/// ワークスペース第 3 タブ「人物」（`［相関図］ ⇄ ［人物一覧］`）の画面ウィジェットです。
class CharactersTabPage extends StatefulWidget {
  /// ローカルライブラリと対象プロジェクトを指定して人物タブを生成します。
  const CharactersTabPage({
    super.key,
    required this.library,
    required this.project,
    this.repository = const GraphRepository(),
    this.initialMode = CharactersTabMode.graph,
    this.onOpenFileForEdit,
    this.onFilesChanged,
  });

  /// 原稿・登場人物ファイルを安全に操作するローカルライブラリです。
  final LocalLibrary library;

  /// 対象となる作品のディレクトリです。
  final Directory project;

  /// 相関図の永続化を行うリポジトリです。
  final GraphRepository repository;

  /// 初期選択する表示モードです。
  final CharactersTabMode initialMode;

  /// 登場人物ファイルを執筆タブで開いて編集するコールバックです。
  final void Function(File file)? onOpenFileForEdit;

  /// 新規人物ファイルの作成などでプロジェクト内ファイル構成が変化した際の通知です。
  final VoidCallback? onFilesChanged;

  @override
  State<CharactersTabPage> createState() => CharactersTabPageState();
}

/// `CharactersTabPage` の状態を管理し、タブ切替時の `flush()` と `reload()` を提供します。
class CharactersTabPageState extends State<CharactersTabPage> {
  final GlobalKey<RelationshipGraphViewState> _graphViewKey =
      GlobalKey<RelationshipGraphViewState>();
  final TextEditingController _filterController = TextEditingController();

  late CharactersTabMode _mode = widget.initialMode;
  List<_CharacterCardEntry> _entries = const [];
  bool _hasCharactersDir = false;
  String? _charactersDirRelPath;
  String _filterQuery = '';

  @override
  void initState() {
    super.initState();
    _loadCharacters();
  }

  @override
  void didUpdateWidget(covariant CharactersTabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.project.path != widget.project.path) {
      _loadCharacters();
    }
  }

  @override
  void dispose() {
    flush();
    _filterController.dispose();
    super.dispose();
  }

  /// 相関図の未保存変更をただちに保存します。
  bool flush() => _graphViewKey.currentState?.flush() ?? true;

  /// 人物一覧と相関図データの双方を最新状態へ再読み込みします。
  void reload() {
    flush();
    reloadCharacters();
    _graphViewKey.currentState?.reload();
  }

  /// 原稿の変更を人物一覧の登場回数に反映します。
  void reloadCharacters() => setState(_loadCharacters);

  void _loadCharacters() {
    final config = ProjectConfig.loadSafe(widget.project);
    final profiles = CharacterGraphAnalyzer.extractCharacters(
      widget.project,
      config: config,
    );
    final analyzed = CharacterGraphAnalyzer(
      relationStore: CustomRelationStore(widget.library.root),
    ).analyze(widget.project, config: config);

    final nodeById = <String, PositionedCharacterNode>{
      for (final node in analyzed.nodes) node.character.id: node,
    };

    _hasCharactersDir = analyzed.hasCharactersDirectory;
    _charactersDirRelPath = analyzed.charactersDirectoryPath;
    _entries = [
      for (final profile in profiles)
        _CharacterCardEntry(
          profile: profile,
          mentionCount: nodeById[profile.id]?.mentionCount ?? 0,
          appearingFiles: nodeById[profile.id]?.appearingFiles ?? const [],
        ),
    ];
  }

  Directory _ensureCharactersDirectory() {
    final config = ProjectConfig.loadSafe(widget.project);
    final resolved = config.resolveDirectories(widget.project);
    final existing = resolved[DirectoryRole.characters];
    if (existing != null) return existing;

    final configuredRel = config.directories[DirectoryRole.characters];
    final targetRel =
        (configuredRel != null &&
            ProjectConfig.validateRelativePath(configuredRel) == null)
        ? configuredRel
        : '登場人物';

    var current = widget.project;
    for (final segment in targetRel.split('/')) {
      final candidatePath = p.join(current.path, segment);
      final entityType = FileSystemEntity.typeSync(
        candidatePath,
        followLinks: false,
      );
      if (entityType == FileSystemEntityType.directory) {
        current = Directory(candidatePath);
      } else {
        current = widget.library.createFolder(current, segment);
      }
    }
    return current;
  }

  Future<void> _createCharacterFile() async {
    final name = await askName(
      context,
      '登場人物を追加',
      '人物名',
      validator: (trimmed) => trimmed.isEmpty ? '人物名を入力してください。' : null,
    );
    if (!mounted || name == null) return;

    await showStorageError(context, () {
      final charactersDir = _ensureCharactersDirectory();
      final preferredFileName = '$name.md';
      final isValidDirectName =
          widget.library.validateEntryName(
            preferredFileName,
            requireDraftExtension: true,
          ) ==
          null;
      final alreadyExists =
          FileSystemEntity.typeSync(
            p.join(charactersDir.path, preferredFileName),
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound;

      final fileName = (isValidDirectName && !alreadyExists)
          ? preferredFileName
          : widget.library.suggestDraftName(
              charactersDir,
              baseName: '人物',
              extension: '.md',
            );

      final createdFile = widget.library.createDraft(charactersDir, fileName);
      final format = widget.library.read(createdFile);
      widget.library.save(createdFile, format, '# $name\n\n');

      setState(_loadCharacters);
      widget.onFilesChanged?.call();

      if (!mounted) return;
      final openCallback = widget.onOpenFileForEdit;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('「$name」を追加しました。'),
          action: openCallback != null
              ? SnackBarAction(
                  label: '執筆で開く',
                  onPressed: () => openCallback(createdFile),
                )
              : null,
        ),
      );
    });
  }

  void _handleTapCharacter(_CharacterCardEntry entry) {
    final openCallback = widget.onOpenFileForEdit;
    if (openCallback != null) {
      openCallback(entry.profile.file);
      return;
    }
    _showCharacterPreviewSheet(entry);
  }

  Future<void> _showCharacterPreviewSheet(_CharacterCardEntry entry) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.35,
        maxChildSize: 0.9,
        builder: (sheetContext, scrollController) {
          final theme = Theme.of(sheetContext);
          final scheme = theme.colorScheme;
          final tokens = NovellogTokens.of(sheetContext);
          final profile = entry.profile;
          return ListView(
            controller: scrollController,
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.lg,
              tokens.spacing.xs,
              tokens.spacing.lg,
              tokens.spacing.xl,
            ),
            children: [
              Text(
                profile.name,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (profile.aliases.isNotEmpty) ...[
                SizedBox(height: tokens.spacing.xs),
                Text(
                  '別名: ${profile.aliases.join(' / ')}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              SizedBox(height: tokens.spacing.sm),
              Wrap(
                spacing: tokens.spacing.sm,
                runSpacing: tokens.spacing.xs,
                children: [
                  NovellogStatusBadge(
                    label: '登場 ${entry.mentionCount} 回',
                    kind: NovellogStatusKind.info,
                    icon: Icons.format_quote,
                    compact: true,
                  ),
                  NovellogStatusBadge(
                    label: profile.relativePath,
                    kind: NovellogStatusKind.saved,
                    icon: Icons.description_outlined,
                    compact: true,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.lg),
              NovellogSectionCard(
                title: '概要',
                child: SelectableText(
                  profile.summary.isNotEmpty
                      ? profile.summary
                      : '概要の記載はまだありません。',
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
              ),
              if (entry.appearingFiles.isNotEmpty) ...[
                SizedBox(height: tokens.spacing.lg),
                NovellogSectionCard(
                  title: '登場する原稿（${entry.appearingFiles.length} 件）',
                  child: Column(
                    children: [
                      for (final appearance in entry.appearingFiles)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.article_outlined, size: 19),
                          title: Text(appearance.relativePath),
                          trailing: Text('${appearance.mentionCount} 回'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  List<_CharacterCardEntry> get _filteredEntries {
    final query = _filterQuery.trim().toLowerCase();
    if (query.isEmpty) return _entries;
    return [
      for (final entry in _entries)
        if (entry.profile.name.toLowerCase().contains(query) ||
            entry.profile.aliases.any(
              (alias) => alias.toLowerCase().contains(query),
            ) ||
            entry.profile.summary.toLowerCase().contains(query))
          entry,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NovellogTokens.of(context);

    return Scaffold(
      floatingActionButton:
          (_mode == CharactersTabMode.list && _entries.isNotEmpty)
          ? FloatingActionButton.extended(
              onPressed: _createCharacterFile,
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('人物を追加'),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopModeToggleBar(context, tokens),
          Expanded(
            child: IndexedStack(
              index: _mode == CharactersTabMode.graph ? 0 : 1,
              children: [
                RelationshipGraphView(
                  key: _graphViewKey,
                  library: widget.library,
                  project: widget.project,
                  repository: widget.repository,
                  onOpenFileForEdit: widget.onOpenFileForEdit,
                ),
                _buildCharacterListMode(context, tokens),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopModeToggleBar(BuildContext context, NovellogTokens tokens) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.subtleSurface,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.md,
          vertical: tokens.spacing.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: SegmentedButton<CharactersTabMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<CharactersTabMode>(
                    value: CharactersTabMode.graph,
                    icon: Icon(Icons.hub_outlined, size: 18),
                    label: Text('相関図'),
                  ),
                  ButtonSegment<CharactersTabMode>(
                    value: CharactersTabMode.list,
                    icon: Icon(Icons.badge_outlined, size: 18),
                    label: Text('人物一覧'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) {
                  final next = selection.first;
                  if (next == _mode) return;
                  if (_mode == CharactersTabMode.graph) {
                    flush();
                  }
                  setState(() {
                    _mode = next;
                    if (next == CharactersTabMode.list) {
                      _loadCharacters();
                    }
                  });
                },
              ),
            ),
            if (_mode == CharactersTabMode.list) ...[
              SizedBox(width: tokens.spacing.xs),
              IconButton(
                tooltip: '人物一覧を更新',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(_loadCharacters),
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCharacterListMode(BuildContext context, NovellogTokens tokens) {
    if (_entries.isEmpty) {
      final folderHint = _hasCharactersDir
          ? '「${_charactersDirRelPath ?? '登場人物'}」フォルダに人物ファイルを追加すると、カード一覧と本文登場回数が自動集計されます。'
          : '新しく人物を追加すると「登場人物」フォルダが自動作成され、名前・別名・概要を管理できます。';
      return SingleChildScrollView(
        padding: EdgeInsets.all(tokens.spacing.lg),
        child: NovellogEmptyState(
          icon: Icons.person_add_outlined,
          title: '登場人物がまだ登録されていません',
          message: folderHint,
          action: FilledButton.icon(
            onPressed: _createCharacterFile,
            icon: const Icon(Icons.add),
            label: const Text('登場人物を追加'),
          ),
        ),
      );
    }

    final visible = _filteredEntries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_entries.length >= 2)
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.md,
              tokens.spacing.sm,
              tokens.spacing.md,
              0,
            ),
            child: TextField(
              controller: _filterController,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 18),
                hintText: '人物名・別名・概要で絞り込み',
                suffixIcon: _filterQuery.isNotEmpty
                    ? IconButton(
                        tooltip: '検索をクリア',
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _filterController.clear();
                          setState(() => _filterQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (value) => setState(() => _filterQuery = value),
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? const NovellogEmptyState(
                  icon: Icons.search_off_outlined,
                  title: '一致する登場人物がありません',
                  message: '検索語句を変更して再度お試しください。',
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    tokens.spacing.md,
                    tokens.spacing.md,
                    tokens.spacing.md,
                    tokens.spacing.xl * 3,
                  ),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(height: tokens.spacing.sm),
                  itemBuilder: (context, index) => _buildCharacterCard(
                    context: context,
                    entry: visible[index],
                    tokens: tokens,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildCharacterCard({
    required BuildContext context,
    required _CharacterCardEntry entry,
    required NovellogTokens tokens,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = entry.profile;
    final indigoPalette = tokens.graphColor(NovellogGraphPaletteKey.indigo);
    final chars = profile.name.characters;
    final initial = chars.isEmpty ? '?' : chars.first;
    final summaryExcerpt = profile.summary
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return NovellogSectionCard(
      onTap: () => _handleTapCharacter(entry),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: indigoPalette.background,
              shape: BoxShape.circle,
              border: Border.all(color: indigoPalette.border, width: 1.5),
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: theme.textTheme.titleMedium?.copyWith(
                color: indigoPalette.foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(width: tokens.spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        profile.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(width: tokens.spacing.xs),
                    NovellogStatusBadge(
                      label: '登場 ${entry.mentionCount} 回',
                      kind: entry.mentionCount > 0
                          ? NovellogStatusKind.info
                          : NovellogStatusKind.saved,
                      compact: true,
                    ),
                  ],
                ),
                if (profile.aliases.isNotEmpty) ...[
                  SizedBox(height: tokens.spacing.xs),
                  Text(
                    '別名: ${profile.aliases.join(' / ')}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                SizedBox(height: tokens.spacing.xs + 2),
                Text(
                  summaryExcerpt.isNotEmpty
                      ? summaryExcerpt
                      : '概要の記載はまだありません。タップして編集できます。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: summaryExcerpt.isNotEmpty
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: tokens.spacing.xs + 2),
                Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        profile.relativePath,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (widget.onOpenFileForEdit != null)
                      Icon(Icons.edit_note, size: 18, color: scheme.primary),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
