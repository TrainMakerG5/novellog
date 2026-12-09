import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/word_count_log.dart';
import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../editor.dart';
import '../local_library.dart';
import '../project/project_config.dart';
import 'dialogs.dart';
import 'reference_sheet.dart';

/// 第 4 タブ「資料」としてプロット・設定資料・エピソード案・メモを管理する画面です。
class MaterialsTabPage extends StatefulWidget {
  /// ローカルライブラリ、対象プロジェクト、任意の編集遷移コールバックを指定して生成します。
  const MaterialsTabPage({
    super.key,
    required this.library,
    required this.project,
    this.onOpenFile,
    this.onMaterialsChanged,
  });

  /// 資料の読み書きや検証を行うローカルライブラリです。
  final LocalLibrary library;

  /// 対象となる作品のプロジェクトディレクトリです。
  final Directory project;

  /// 資料を「執筆」タブ等で開くためのコールバックです。
  final void Function(File file)? onOpenFile;

  /// 資料の新規作成や編集によって内容が更新されたときの通知コールバックです。
  final VoidCallback? onMaterialsChanged;

  @override
  State<MaterialsTabPage> createState() => MaterialsTabPageState();
}

/// 外部から再読み込みを指示できるよう公開した `MaterialsTabPage` の状態クラスです。
class MaterialsTabPageState extends State<MaterialsTabPage> {
  static const List<DirectoryRole> _materialRoles = [
    DirectoryRole.plots,
    DirectoryRole.references,
    DirectoryRole.ideas,
    DirectoryRole.notes,
  ];

  late final TextEditingController _searchController;
  List<ReferenceMaterialItem> _items = const [];
  DirectoryRole? _selectedRole;
  String _searchQuery = '';
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    reload();
  }

  @override
  void didUpdateWidget(covariant MaterialsTabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (p.normalize(oldWidget.project.absolute.path) !=
        p.normalize(widget.project.absolute.path)) {
      reload();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 資料一覧を再読み込みします。
  void reload() {
    try {
      final collected = ReferenceMaterialRepository.collect(
        library: widget.library,
        project: widget.project,
        roles: _materialRoles,
      );
      if (!mounted) return;
      setState(() {
        _items = collected;
        _loadError = null;
      });
    } on FileSystemException {
      if (!mounted) return;
      setState(() {
        _items = const [];
        _loadError = '資料一覧を読み込めませんでした。';
      });
    }
  }

  List<ReferenceMaterialItem> get _filteredItems {
    return _items.where((item) {
      if (_selectedRole != null && item.role != _selectedRole) return false;
      return ReferenceMaterialRepository.matchesQuery(item, _searchQuery);
    }).toList();
  }

  Future<void> _openInEditor(File file) async {
    final onOpenFile = widget.onOpenFile;
    if (onOpenFile != null) {
      onOpenFile(file);
      return;
    }

    await showStorageError(context, () async {
      final draft = widget.library.read(file);
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => DraftEditor(
            fileName: p.basename(file.path),
            draft: draft,
            save: (currentDraft, text) {
              widget.library.save(file, currentDraft, text);
              try {
                WordCountLog(
                  widget.library.root,
                ).recordDirectorySnapshot(widget.project);
              } on Object {
                // 文字数ログの記録失敗では資料保存を妨げません。
              }
            },
            library: widget.library,
            project: widget.project,
          ),
        ),
      );
      if (mounted) {
        reload();
        widget.onMaterialsChanged?.call();
      }
    });
  }

  Future<void> _previewMaterial(ReferenceMaterialItem item) async {
    String? content;
    String? readError;
    try {
      content = widget.library.read(item.file).text;
    } on LibraryException catch (error) {
      readError = error.message;
    } on FileSystemException {
      readError = '資料を読み込めませんでした。';
    }
    if (!mounted) return;

    final openSelected = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final tokens = NovellogTokens.of(sheetContext);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (context, scrollController) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  tokens.spacing.lg,
                  0,
                  tokens.spacing.lg,
                  tokens.spacing.sm,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: tokens.spacing.xs),
                          Text(
                            '${item.role.label} · ${item.relativePath}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: tokens.spacing.sm),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('執筆タブで開く'),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.hairlineBorder),
              Expanded(
                child: readError != null
                    ? Padding(
                        padding: EdgeInsets.all(tokens.spacing.lg),
                        child: NovellogErrorBanner(message: readError),
                      )
                    : ColoredBox(
                        color: tokens.editorCanvas,
                        child: SingleChildScrollView(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                          child: (content ?? '').isEmpty
                              ? Text(
                                  'この資料にはまだ内容がありません。',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                )
                              : SelectableText(
                                  content!,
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
          ),
        );
      },
    );

    if (openSelected == true && mounted) {
      await _openInEditor(item.file);
    }
  }

  Future<void> _createMaterial() async {
    final initialRole = _selectedRole ?? DirectoryRole.references;
    final createdInput =
        await showDialog<({DirectoryRole role, String fileName})>(
          context: context,
          builder: (_) => _CreateMaterialDialog(
            initialRole: initialRole,
            suggestFileName: (role) => _suggestFileNameForRole(role),
            validateFileName: (name) => widget.library.validateEntryName(
              name,
              requireDraftExtension: true,
            ),
          ),
        );
    if (createdInput == null || !mounted) return;

    await showStorageError(context, () async {
      final targetDir = _ensureRoleDirectory(createdInput.role);
      final file = widget.library.createDraft(targetDir, createdInput.fileName);
      reload();
      widget.onMaterialsChanged?.call();
      await _openInEditor(file);
    });
  }

  String _suggestFileNameForRole(DirectoryRole role) {
    final root = Directory(p.normalize(widget.project.absolute.path));
    final resolved = ProjectConfig.loadSafe(root).resolveDirectories(root);
    final existingDir = resolved[role];
    if (existingDir != null) {
      try {
        return widget.library.suggestDraftName(
          existingDir,
          baseName: '無題',
          extension: '.md',
        );
      } on LibraryException {
        return '無題.md';
      } on FileSystemException {
        return '無題.md';
      }
    }
    return '無題.md';
  }

  Directory _ensureRoleDirectory(DirectoryRole role) {
    final root = Directory(p.normalize(widget.project.absolute.path));
    final config = ProjectConfig.loadSafe(root);
    final resolved = config.resolveDirectories(root);
    final existing = resolved[role];
    if (existing != null) {
      return existing;
    }

    final configuredPath = config.directories[role];
    final segments =
        configuredPath != null &&
            ProjectConfig.validateRelativePath(configuredPath) == null
        ? configuredPath.split('/')
        : <String>[role.label];

    var current = root;
    for (final segment in segments) {
      final candidatePath = p.join(current.path, segment);
      final type = FileSystemEntity.typeSync(candidatePath, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        current = widget.library.createFolder(current, segment);
      } else if (type == FileSystemEntityType.directory) {
        current = Directory(candidatePath);
      } else {
        throw const LibraryException('資料フォルダを作成できませんでした。');
      }
    }
    return current;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final visible = _filteredItems;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.lg,
            tokens.spacing.md,
            tokens.spacing.lg,
            tokens.spacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '資料',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '資料を再読み込み',
                onPressed: reload,
                icon: const Icon(Icons.refresh),
              ),
              SizedBox(width: tokens.spacing.xs),
              FilledButton.tonalIcon(
                onPressed: _createMaterial,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('資料を作成'),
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
            controller: _searchController,
            decoration: InputDecoration(
              hintText: '資料を検索（見出し・本文・パス）',
              prefixIcon: const Icon(Icons.search, size: 20),
              isDense: true,
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: '検索語をクリア',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                      icon: const Icon(Icons.clear, size: 18),
                    )
                  : null,
            ),
            onChanged: (value) => setState(() => _searchQuery = value),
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
                    if (selected) {
                      setState(() => _selectedRole = null);
                    }
                  },
                ),
              ),
              for (final role in _materialRoles)
                Padding(
                  padding: EdgeInsets.only(right: tokens.spacing.sm),
                  child: ChoiceChip(
                    label: Text(role.label),
                    selected: _selectedRole == role,
                    onSelected: (selected) {
                      setState(() => _selectedRole = selected ? role : null);
                    },
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: tokens.hairlineBorder),
        Expanded(
          child: _loadError != null
              ? StorageErrorView(message: _loadError!, onRetry: reload)
              : visible.isEmpty
              ? SingleChildScrollView(
                  padding: EdgeInsets.all(tokens.spacing.xl),
                  child: NovellogEmptyState(
                    icon: Icons.folder_copy_outlined,
                    title: _items.isEmpty
                        ? 'まだ資料がありません。'
                        : '一致する資料が見つかりませんでした。',
                    message: _items.isEmpty
                        ? 'プロット・設定資料・エピソード案・メモを作成して、執筆中にいつでも参照できるようにしましょう。'
                        : '検索キーワードやカテゴリを切り替えて確認してください。',
                    action: _items.isEmpty
                        ? FilledButton.icon(
                            onPressed: _createMaterial,
                            icon: const Icon(Icons.add),
                            label: const Text('資料を作成'),
                          )
                        : null,
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.all(tokens.spacing.lg),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(height: tokens.spacing.sm),
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return ReferenceMaterialCard(
                      item: item,
                      onTap: () => _previewMaterial(item),
                      onOpenInEditor: () => _openInEditor(item.file),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _CreateMaterialDialog extends StatefulWidget {
  const _CreateMaterialDialog({
    required this.initialRole,
    required this.suggestFileName,
    required this.validateFileName,
  });

  final DirectoryRole initialRole;
  final String Function(DirectoryRole role) suggestFileName;
  final String? Function(String name) validateFileName;

  @override
  State<_CreateMaterialDialog> createState() => _CreateMaterialDialogState();
}

class _CreateMaterialDialogState extends State<_CreateMaterialDialog> {
  static const List<DirectoryRole> _materialRoles = [
    DirectoryRole.plots,
    DirectoryRole.references,
    DirectoryRole.ideas,
    DirectoryRole.notes,
  ];

  late DirectoryRole _selectedRole;
  late final TextEditingController _nameController;
  String? _errorText;
  bool _editedManually = false;

  @override
  void initState() {
    super.initState();
    _selectedRole = _materialRoles.contains(widget.initialRole)
        ? widget.initialRole
        : DirectoryRole.references;
    _nameController = TextEditingController(
      text: widget.suggestFileName(_selectedRole),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _selectRole(DirectoryRole role) {
    setState(() {
      _selectedRole = role;
      if (!_editedManually) {
        _nameController.text = widget.suggestFileName(role);
      }
      _errorText = null;
    });
  }

  void _submit() {
    final trimmed = _nameController.text.trim();
    final error = widget.validateFileName(trimmed);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop((role: _selectedRole, fileName: trimmed));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NovellogTokens.of(context);
    return AlertDialog(
      title: const Text('新しい資料を作成'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            children: [
              for (final role in _materialRoles)
                ChoiceChip(
                  label: Text(role.label),
                  selected: _selectedRole == role,
                  onSelected: (selected) {
                    if (selected) _selectRole(role);
                  },
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          TextFormField(
            controller: _nameController,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'ファイル名',
              helperText: '例: 世界観メモ.md / 第一章プロット.txt',
              errorText: _errorText,
            ),
            onChanged: (_) {
              _editedManually = true;
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
            onFieldSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(onPressed: _submit, child: const Text('作成')),
      ],
    );
  }
}
