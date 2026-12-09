import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../local_library.dart';
import '../project/project_config.dart';

/// 執筆中に参照資料や相関図を確認するためのボトムシートを表示します。
Future<void> showReferenceSheet(
  BuildContext context, {
  required LocalLibrary library,
  required Directory project,
  WidgetBuilder? graphTabBuilder,
  void Function(File file)? onOpenFile,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.35,
      maxChildSize: 0.95,
      builder: (context, scrollController) => ReferenceSheet(
        library: library,
        project: project,
        scrollController: scrollController,
        graphTabBuilder: graphTabBuilder,
        onOpenFile: onOpenFile,
      ),
    ),
  );
}

/// 読み込んだ資料ファイルの表示用メタデータと抜粋を保持します。
class ReferenceMaterialItem {
  /// ファイル情報、抽出済みタイトル、抜粋、役割などを指定して生成します。
  const ReferenceMaterialItem({
    required this.file,
    required this.fileName,
    required this.title,
    required this.excerpt,
    required this.relativePath,
    required this.role,
    required this.searchText,
    this.readError,
  });

  /// 対象の資料ファイルです。
  final File file;

  /// 拡張子を含む元のファイル名です。
  final String fileName;

  /// 先頭の見出しまたは拡張子を除いた表示用タイトルです。
  final String title;

  /// 本文から抽出した 2 行程度の概要抜粋です。
  final String excerpt;

  /// プロジェクトルートからのスラッシュ区切り相対パスです。
  final String relativePath;

  /// 割り当てられた資料フォルダの役割です。
  final DirectoryRole role;

  /// 検索絞り込み用に小文字化した結合テキストです。
  final String searchText;

  /// 読み込みに失敗した場合のメッセージです。
  final String? readError;
}

/// プロジェクト内の資料ファイルを安全に収集・解析するユーティリティです。
abstract final class ReferenceMaterialRepository {
  static const Set<String> _extensions = {'.txt', '.md', '.markdown'};
  static final RegExp _headingPattern = RegExp(
    r'^\s{0,3}#{1,6}\s+(.+?)\s*#*\s*$',
  );
  static final RegExp _bulletPrefixPattern = RegExp(r'^\s*(?:[-*+]|\d+\.)\s+');
  static final RegExp _ruleLinePattern = RegExp(r'^\s*[-*_]{3,}\s*$');

  /// 指定された役割リストに該当する資料ファイルをプロジェクト配下から収集します。
  static List<ReferenceMaterialItem> collect({
    required LocalLibrary library,
    required Directory project,
    required List<DirectoryRole> roles,
  }) {
    final root = Directory(p.normalize(project.absolute.path));
    final config = ProjectConfig.loadSafe(root);
    final resolved = config.resolveDirectories(root);
    final collected = <ReferenceMaterialItem>[];
    final seenPaths = <String>{};

    // ネストした明示的役割フォルダが親フォルダより優先されるよう、深いパスから順に走査します。
    final roleDirs = <(DirectoryRole, Directory)>[
      for (final role in roles)
        if (resolved[role] != null) (role, resolved[role]!),
    ]..sort((a, b) => b.$2.path.length.compareTo(a.$2.path.length));

    for (final (role, dir) in roleDirs) {
      _collectFiles(
        library: library,
        root: root,
        directory: dir,
        role: role,
        seenPaths: seenPaths,
        output: collected,
      );
    }

    return collected;
  }

  /// ファイル名と本文から見出しタイトルと概要抜粋を抽出します。
  static ({String title, String excerpt}) extractTitleAndExcerpt({
    required String fileName,
    required String content,
  }) {
    final normalized = Draft.normalizeLineEndings(content);
    final lines = normalized.split('\n');

    String? heading;
    var headingLineIndex = -1;
    for (var i = 0; i < lines.length; i++) {
      final match = _headingPattern.firstMatch(lines[i]);
      if (match != null) {
        final candidate = match.group(1)?.trim() ?? '';
        if (candidate.isNotEmpty) {
          heading = candidate;
          headingLineIndex = i;
          break;
        }
      }
    }

    final title = heading ?? stripDraftExtension(fileName);
    final excerptParts = <String>[];
    var totalChars = 0;

    for (var i = 0; i < lines.length; i++) {
      if (i == headingLineIndex) continue;
      final rawLine = lines[i].trim();
      if (rawLine.isEmpty || _ruleLinePattern.hasMatch(rawLine)) continue;

      final headingMatch = _headingPattern.firstMatch(rawLine);
      final cleaned = headingMatch != null
          ? (headingMatch.group(1)?.trim() ?? '')
          : rawLine.replaceFirst(_bulletPrefixPattern, '').trim();
      if (cleaned.isEmpty) continue;

      excerptParts.add(cleaned);
      totalChars += cleaned.characters.length;
      if (excerptParts.length >= 3 || totalChars >= 160) {
        break;
      }
    }

    var excerpt = excerptParts.join(' ');
    if (excerpt.characters.length > 160) {
      excerpt = '${excerpt.characters.take(160)}…';
    }
    return (title: title, excerpt: excerpt);
  }

  /// 既定の原稿拡張子（`.txt`, `.md`, `.markdown`）を除いた表示名を返します。
  static String stripDraftExtension(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    if (_extensions.contains(ext) && fileName.length > ext.length) {
      return fileName.substring(0, fileName.length - ext.length);
    }
    return fileName;
  }

  /// クエリ文字列がタイトル・ファイル名・パス・本文に一致するか判定します。
  static bool matchesQuery(ReferenceMaterialItem item, String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return true;
    return item.searchText.contains(needle);
  }

  static void _collectFiles({
    required LocalLibrary library,
    required Directory root,
    required Directory directory,
    required DirectoryRole role,
    required Set<String> seenPaths,
    required List<ReferenceMaterialItem> output,
  }) {
    final List<FileSystemEntity> entries;
    try {
      if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      entries = directory.listSync(followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      return;
    }

    for (final entry in entries) {
      final name = p.basename(entry.path);
      if (name.startsWith('.')) continue;
      final type = FileSystemEntity.typeSync(entry.path, followLinks: false);
      if (type == FileSystemEntityType.directory && entry is Directory) {
        _collectFiles(
          library: library,
          root: root,
          directory: entry,
          role: role,
          seenPaths: seenPaths,
          output: output,
        );
      } else if (type == FileSystemEntityType.file &&
          entry is File &&
          _extensions.contains(p.extension(name).toLowerCase())) {
        final normalized = p.normalize(entry.absolute.path);
        if (!p.isWithin(root.path, normalized)) continue;
        if (!seenPaths.add(normalized)) continue;
        final relativePath = p
            .split(p.relative(normalized, from: root.path))
            .join('/');

        String title = stripDraftExtension(name);
        String excerpt = '';
        String content = '';
        String? readError;
        try {
          content = library.read(entry).text;
          final parsed = extractTitleAndExcerpt(
            fileName: name,
            content: content,
          );
          title = parsed.title;
          excerpt = parsed.excerpt;
        } on LibraryException catch (error) {
          readError = error.message;
        } on FileSystemException {
          readError = '資料を読み込めませんでした。';
        }

        final searchText = [
          title,
          name,
          relativePath,
          role.label,
          content,
        ].join('\n').toLowerCase();

        output.add(
          ReferenceMaterialItem(
            file: entry,
            fileName: name,
            title: title,
            excerpt: excerpt,
            relativePath: relativePath,
            role: role,
            searchText: searchText,
            readError: readError,
          ),
        );
      }
    }
  }
}

/// 資料カード（タイトル、2 行抜粋、役割バッジ、相対パス）を描画する共通ウィジェットです。
class ReferenceMaterialCard extends StatelessWidget {
  /// 資料項目とタップ時コールバックを指定して生成します。
  const ReferenceMaterialCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onOpenInEditor,
  });

  /// 表示する資料項目です。
  final ReferenceMaterialItem item;

  /// カード本体をタップしたときのコールバックです。
  final VoidCallback onTap;

  /// 執筆タブで開くアイコンを押したときの任意のコールバックです。
  final VoidCallback? onOpenInEditor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);

    return NovellogSectionCard(
      onTap: onTap,
      padding: EdgeInsets.all(tokens.spacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  item.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: tokens.spacing.sm),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: tokens.subtleSurface,
                  borderRadius: tokens.radius.smallBorderRadius,
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                child: Text(
                  item.role.label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (onOpenInEditor != null) ...[
                SizedBox(width: tokens.spacing.xs),
                IconButton(
                  tooltip: '執筆タブで開く',
                  onPressed: onOpenInEditor,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ],
          ),
          SizedBox(height: tokens.spacing.xs),
          if (item.readError != null)
            Text(
              item.readError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.status.error,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            )
          else if (item.excerpt.isNotEmpty)
            Text(
              item.excerpt,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                height: 1.45,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            )
          else
            Text(
              '（まだ内容がありません）',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          SizedBox(height: tokens.spacing.xs + 2),
          Text(
            item.relativePath,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// 登場人物・プロット・設定資料・エピソード案・メモを閲覧できるモーダルシート用ウィジェットです。
class ReferenceSheet extends StatelessWidget {
  /// ローカルライブラリと対象プロジェクトを指定して生成します。
  const ReferenceSheet({
    super.key,
    required this.library,
    required this.project,
    this.scrollController,
    this.graphTabBuilder,
    this.onOpenFile,
  });

  /// 原稿や資料の安全な読み込みを行うローカルライブラリです。
  final LocalLibrary library;

  /// 参照対象となる作品のディレクトリです。
  final Directory project;

  /// ドラッグ可能なスクロールシートと連動するスクロールコントローラーです。
  final ScrollController? scrollController;

  /// 相関図タブを表示するための任意のビルダーです。
  final WidgetBuilder? graphTabBuilder;

  /// 参照中の資料を編集画面で開く場合のコールバックです。
  final void Function(File file)? onOpenFile;

  @override
  Widget build(BuildContext context) {
    return ReferenceBrowser(
      library: library,
      project: project,
      scrollController: scrollController,
      graphTabBuilder: graphTabBuilder,
      onOpenFile: onOpenFile,
    );
  }
}

class _ReferenceMemory {
  _ReferenceMemory({
    this.selectedRole,
    this.openedRelativePath,
    this.filterQuery = '',
    this.activeTabIndex = 0,
  });

  DirectoryRole? selectedRole;
  String? openedRelativePath;
  String filterQuery;
  int activeTabIndex;
}

/// モーダルシートと Split View サイドパネルの両方で再利用できる資料・相関図ブラウザです。
class ReferenceBrowser extends StatefulWidget {
  /// ローカルライブラリと対象プロジェクトを指定して生成します。
  const ReferenceBrowser({
    super.key,
    required this.library,
    required this.project,
    this.scrollController,
    this.graphTabBuilder,
    this.onOpenFile,
    this.isSidePanel = false,
    this.rememberState = true,
  });

  /// 原稿や資料の安全な読み込みを行うローカルライブラリです。
  final LocalLibrary library;

  /// 参照対象となる作品のディレクトリです。
  final Directory project;

  /// ドラッグ可能なスクロールシートと連動するスクロールコントローラーです。
  final ScrollController? scrollController;

  /// 相関図タブを切り替えて表示するための任意のビルダーです。
  final WidgetBuilder? graphTabBuilder;

  /// 資料を執筆画面で開く場合のコールバックです。
  final void Function(File file)? onOpenFile;

  /// 大画面 Split View のサイドパネルとして表示するかどうかです。
  final bool isSidePanel;

  /// プロジェクトごとに選択中の役割と最後に開いた資料を記憶するかどうかです。
  final bool rememberState;

  @override
  State<ReferenceBrowser> createState() => _ReferenceBrowserState();
}

class _ReferenceBrowserState extends State<ReferenceBrowser> {
  static final Map<String, _ReferenceMemory> _memoryByProject = {};
  static final List<DirectoryRole> _referenceRoles = DirectoryRole.values
      .where((role) => role.isReference)
      .toList();

  late final TextEditingController _filterController;
  List<ReferenceMaterialItem> _items = const [];
  DirectoryRole? _selectedRole;
  ReferenceMaterialItem? _openedItem;
  String? _openedText;
  String? _openedError;
  String? _loadError;
  String _filterQuery = '';
  int _activeTabIndex = 0;

  String get _projectKey => p.normalize(widget.project.absolute.path);

  _ReferenceMemory? get _memory {
    if (!widget.rememberState) return null;
    return _memoryByProject.putIfAbsent(_projectKey, _ReferenceMemory.new);
  }

  @override
  void initState() {
    super.initState();
    final memory = _memory;
    _selectedRole = memory?.selectedRole;
    _filterQuery = memory?.filterQuery ?? '';
    _activeTabIndex =
        widget.graphTabBuilder != null && memory?.activeTabIndex == 1 ? 1 : 0;
    _filterController = TextEditingController(text: _filterQuery);
    _reload(restoreOpenedFromMemory: true);
  }

  @override
  void didUpdateWidget(covariant ReferenceBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (p.normalize(oldWidget.project.absolute.path) != _projectKey) {
      final memory = _memory;
      _selectedRole = memory?.selectedRole;
      _filterQuery = memory?.filterQuery ?? '';
      _filterController.text = _filterQuery;
      _activeTabIndex =
          widget.graphTabBuilder != null && memory?.activeTabIndex == 1 ? 1 : 0;
      _openedItem = null;
      _openedText = null;
      _openedError = null;
      _reload(restoreOpenedFromMemory: true);
    } else if (widget.graphTabBuilder == null && _activeTabIndex != 0) {
      _activeTabIndex = 0;
    }
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  void _reload({bool restoreOpenedFromMemory = false}) {
    try {
      final collected = ReferenceMaterialRepository.collect(
        library: widget.library,
        project: widget.project,
        roles: _referenceRoles,
      );

      final targetRelativePath = restoreOpenedFromMemory
          ? _memory?.openedRelativePath
          : _openedItem?.relativePath;

      ReferenceMaterialItem? restoredItem;
      if (targetRelativePath != null) {
        for (final item in collected) {
          if (item.relativePath == targetRelativePath) {
            restoredItem = item;
            break;
          }
        }
      }

      setState(() {
        _items = collected;
        _loadError = null;
        if (restoredItem == null) {
          _openedItem = null;
          _openedText = null;
          _openedError = null;
          if (!restoreOpenedFromMemory) {
            _memory?.openedRelativePath = null;
          }
        }
      });

      if (restoredItem != null) {
        _openItem(restoredItem, updateMemory: false);
      }
    } on FileSystemException {
      setState(() {
        _items = const [];
        _loadError = '資料一覧を読み込めませんでした。';
      });
    }
  }

  void _openItem(ReferenceMaterialItem item, {bool updateMemory = true}) {
    if (updateMemory) {
      _memory?.openedRelativePath = item.relativePath;
    }
    try {
      final draft = widget.library.read(item.file);
      setState(() {
        _openedItem = item;
        _openedText = draft.text;
        _openedError = null;
      });
    } on LibraryException catch (error) {
      setState(() {
        _openedItem = item;
        _openedText = null;
        _openedError = error.message;
      });
    } on FileSystemException {
      setState(() {
        _openedItem = item;
        _openedText = null;
        _openedError = '資料を読み込めませんでした。';
      });
    }
  }

  void _closeOpenedItem() {
    _memory?.openedRelativePath = null;
    setState(() {
      _openedItem = null;
      _openedText = null;
      _openedError = null;
    });
  }

  void _selectRole(DirectoryRole? role) {
    _memory?.selectedRole = role;
    setState(() {
      _selectedRole = role;
    });
  }

  void _updateFilter(String value) {
    _memory?.filterQuery = value;
    setState(() {
      _filterQuery = value;
    });
  }

  void _switchTab(int index) {
    _memory?.activeTabIndex = index;
    setState(() {
      _activeTabIndex = index;
    });
  }

  List<ReferenceMaterialItem> get _filteredItems {
    return _items.where((item) {
      if (_selectedRole != null && item.role != _selectedRole) return false;
      return ReferenceMaterialRepository.matchesQuery(item, _filterQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final graphBuilder = widget.graphTabBuilder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (graphBuilder != null) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.lg,
              widget.isSidePanel ? tokens.spacing.sm : 0,
              tokens.spacing.lg,
              tokens.spacing.sm,
            ),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.menu_book_outlined, size: 18),
                  label: Text('資料'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.hub_outlined, size: 18),
                  label: Text('相関図'),
                ),
              ],
              selected: {_activeTabIndex},
              onSelectionChanged: (selection) {
                if (selection.isNotEmpty) {
                  _switchTab(selection.first);
                }
              },
            ),
          ),
          Divider(height: 1, color: tokens.hairlineBorder),
        ],
        Expanded(
          child: graphBuilder != null && _activeTabIndex == 1
              ? graphBuilder(context)
              : _buildMaterialsView(context, theme, tokens),
        ),
      ],
    );
  }

  Widget _buildMaterialsView(
    BuildContext context,
    ThemeData theme,
    NovellogTokens tokens,
  ) {
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final opened = _openedItem;

    if (opened != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.xs,
              tokens.spacing.xs,
              tokens.spacing.md,
              tokens.spacing.sm,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: '一覧に戻る',
                  onPressed: _closeOpenedItem,
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        opened.title,
                        style: textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${opened.role.label} · ${opened.relativePath}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (widget.onOpenFile != null)
                  IconButton(
                    tooltip: '執筆タブで開く',
                    onPressed: () => widget.onOpenFile!(opened.file),
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairlineBorder),
          Expanded(
            child: _openedError != null
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(tokens.spacing.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 36,
                            color: tokens.status.error,
                          ),
                          SizedBox(height: tokens.spacing.md),
                          Text(_openedError!, textAlign: TextAlign.center),
                          SizedBox(height: tokens.spacing.md),
                          FilledButton.tonal(
                            onPressed: () => _openItem(opened),
                            child: const Text('再読み込み'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ColoredBox(
                    color: tokens.editorCanvas,
                    child: SingleChildScrollView(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                      child: (_openedText ?? '').isEmpty
                          ? Text(
                              'この資料にはまだ内容がありません。',
                              style: textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            )
                          : SelectableText(
                              _openedText!,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.65,
                                color: tokens.editorText,
                              ),
                            ),
                    ),
                  ),
          ),
        ],
      );
    }

    final visible = _filteredItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.lg,
            widget.graphTabBuilder != null ? tokens.spacing.sm : 0,
            tokens.spacing.sm,
            tokens.spacing.xs,
          ),
          child: Row(
            children: [
              Expanded(child: Text('資料を参照', style: textTheme.titleMedium)),
              IconButton(
                tooltip: '再読み込み',
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.lg,
            0,
            tokens.spacing.lg,
            tokens.spacing.sm,
          ),
          child: TextField(
            controller: _filterController,
            decoration: InputDecoration(
              hintText: 'タイトル・本文・パスで絞り込み',
              prefixIcon: const Icon(Icons.search, size: 20),
              isDense: true,
              suffixIcon: _filterQuery.isNotEmpty
                  ? IconButton(
                      tooltip: '検索語をクリア',
                      onPressed: () {
                        _filterController.clear();
                        _updateFilter('');
                      },
                      icon: const Icon(Icons.clear, size: 18),
                    )
                  : null,
            ),
            onChanged: _updateFilter,
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.lg,
            0,
            tokens.spacing.lg,
            tokens.spacing.sm,
          ),
          child: Row(
            children: [
              Padding(
                padding: EdgeInsets.only(right: tokens.spacing.sm),
                child: ChoiceChip(
                  label: const Text('すべて'),
                  selected: _selectedRole == null,
                  onSelected: (selected) {
                    if (selected) _selectRole(null);
                  },
                ),
              ),
              for (final role in _referenceRoles)
                Padding(
                  padding: EdgeInsets.only(right: tokens.spacing.sm),
                  child: ChoiceChip(
                    label: Text(role.label),
                    selected: _selectedRole == role,
                    onSelected: (selected) {
                      _selectRole(selected ? role : null);
                    },
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: tokens.hairlineBorder),
        Expanded(
          child: _loadError != null
              ? Center(child: Text(_loadError!))
              : visible.isEmpty
              ? ListView(
                  controller: widget.scrollController,
                  padding: EdgeInsets.all(tokens.spacing.xl),
                  children: [
                    NovellogEmptyState(
                      icon: Icons.menu_book_outlined,
                      title: _items.isEmpty
                          ? '参照できる資料がありません。'
                          : '条件に一致する資料がありません。',
                      message: _items.isEmpty
                          ? '「登場人物」「プロット」「設定資料」「エピソード案」「メモ」などのフォルダを作成するか、'
                                '作品設定でフォルダの役割を割り当てると、執筆中にここから閲覧できます。'
                          : '検索キーワードやカテゴリを変更して再度お試しください。',
                    ),
                  ],
                )
              : ListView.separated(
                  controller: widget.scrollController,
                  padding: EdgeInsets.all(tokens.spacing.lg),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(height: tokens.spacing.sm),
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return ReferenceMaterialCard(
                      item: item,
                      onTap: () => _openItem(item),
                      onOpenInEditor: widget.onOpenFile != null
                          ? () => widget.onOpenFile!(item.file)
                          : null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}
