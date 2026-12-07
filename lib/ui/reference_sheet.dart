import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../local_library.dart';
import '../project/project_config.dart';

/// 執筆中に参照資料を確認するためのボトムシートを表示します。
Future<void> showReferenceSheet(
  BuildContext context, {
  required LocalLibrary library,
  required Directory project,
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
      ),
    ),
  );
}

class _ReferenceItem {
  const _ReferenceItem({
    required this.file,
    required this.fileName,
    required this.relativePath,
    required this.role,
  });

  final File file;
  final String fileName;
  final String relativePath;
  final DirectoryRole role;
}

/// 登場人物・プロット・設定資料・エピソード案・メモを閲覧できるシートです。
class ReferenceSheet extends StatefulWidget {
  /// ローカルライブラリと対象プロジェクトを指定して生成します。
  const ReferenceSheet({
    super.key,
    required this.library,
    required this.project,
    this.scrollController,
  });

  /// 原稿や資料の安全な読み込みを行うローカルライブラリです。
  final LocalLibrary library;

  /// 参照対象となる作品のディレクトリです。
  final Directory project;

  /// ドラッグ可能なスクロールシートと連動するスクロールコントローラーです。
  final ScrollController? scrollController;

  @override
  State<ReferenceSheet> createState() => _ReferenceSheetState();
}

class _ReferenceSheetState extends State<ReferenceSheet> {
  static const _extensions = {'.txt', '.md', '.markdown'};
  static final List<DirectoryRole> _referenceRoles = DirectoryRole.values
      .where((role) => role.isReference)
      .toList();

  List<_ReferenceItem> _items = const [];
  DirectoryRole? _selectedRole;
  _ReferenceItem? _openedItem;
  String? _openedText;
  String? _openedError;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    try {
      final root = Directory(p.normalize(widget.project.absolute.path));
      final config = ProjectConfig.loadSafe(root);
      final resolved = config.resolveDirectories(root);
      final collected = <_ReferenceItem>[];
      final seenPaths = <String>{};

      // ネストした明示的役割フォルダが親フォルダより優先されるよう、深いパスから順に走査します。
      final roleDirs = <(DirectoryRole, Directory)>[
        for (final role in _referenceRoles)
          if (resolved[role] != null) (role, resolved[role]!),
      ]..sort((a, b) => b.$2.path.length.compareTo(a.$2.path.length));

      for (final (role, dir) in roleDirs) {
        _collectFiles(
          root: root,
          directory: dir,
          role: role,
          seenPaths: seenPaths,
          output: collected,
        );
      }

      setState(() {
        _items = collected;
        _loadError = null;
      });
    } on FileSystemException {
      setState(() {
        _items = const [];
        _loadError = '資料一覧を読み込めませんでした。';
      });
    }
  }

  void _collectFiles({
    required Directory root,
    required Directory directory,
    required DirectoryRole role,
    required Set<String> seenPaths,
    required List<_ReferenceItem> output,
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
        if (!seenPaths.add(normalized)) continue;
        final relativePath = p
            .split(p.relative(normalized, from: root.path))
            .join('/');
        output.add(
          _ReferenceItem(
            file: entry,
            fileName: name,
            relativePath: relativePath,
            role: role,
          ),
        );
      }
    }
  }

  void _openItem(_ReferenceItem item) {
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

  List<_ReferenceItem> get _filteredItems {
    if (_selectedRole == null) return _items;
    return _items.where((item) => item.role == _selectedRole).toList();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final opened = _openedItem;

    if (opened != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 16, 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: '一覧に戻る',
                  onPressed: () => setState(() {
                    _openedItem = null;
                    _openedText = null;
                    _openedError = null;
                  }),
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        opened.fileName,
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
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _openedError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, size: 36),
                          const SizedBox(height: 12),
                          Text(_openedError!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton.tonal(
                            onPressed: () => _openItem(opened),
                            child: const Text('再読み込み'),
                          ),
                        ],
                      ),
                    ),
                  )
                : SingleChildScrollView(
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
                            style: const TextStyle(fontSize: 15, height: 1.65),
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
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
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
              for (final role in _referenceRoles)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(role.label),
                    selected: _selectedRole == role,
                    onSelected: (selected) {
                      setState(() {
                        _selectedRole = selected ? role : null;
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loadError != null
              ? Center(child: Text(_loadError!))
              : visible.isEmpty
              ? ListView(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.all(24),
                  children: const [
                    SizedBox(height: 24),
                    Text(
                      '参照できる資料がありません。\n'
                      '「登場人物」「プロット」「設定資料」「エピソード案」「メモ」などのフォルダを作成するか、'
                      '作品設定でフォルダの役割を割り当てると、執筆中にここから閲覧できます。',
                      textAlign: TextAlign.center,
                    ),
                  ],
                )
              : ListView.builder(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(item.fileName),
                      subtitle: Text(
                        '${item.role.label} · ${item.relativePath}',
                      ),
                      onTap: () => _openItem(item),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
