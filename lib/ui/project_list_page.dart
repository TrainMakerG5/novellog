import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../local_library.dart';
import '../project/project_config.dart';
import 'dialogs.dart';
import 'file_list_page.dart';
import 'github_page.dart';
import 'trash_page.dart';

enum _ProjectAction { rename, trash }

/// 端末内の作品（プロジェクト）一覧を表示・管理する画面です。
class ProjectList extends StatefulWidget {
  const ProjectList({
    super.key,
    required this.library,
    required this.theme,
    required this.onThemeChanged,
  });

  final LocalLibrary library;
  final ThemeMode theme;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  State<ProjectList> createState() => _ProjectListState();
}

class _ProjectListState extends State<ProjectList> {
  List<Directory> _projects = const [];
  Map<String, String?> _projectTitles = const {};
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  String? _readTitle(Directory project) {
    final title = ProjectConfig.loadSafe(project).title?.trim();
    return (title == null || title.isEmpty) ? null : title;
  }

  void _reload() {
    try {
      final loaded = widget.library.projects();
      final titles = <String, String?>{
        for (final project in loaded) project.path: _readTitle(project),
      };
      setState(() {
        _projects = loaded;
        _projectTitles = titles;
        _loadError = null;
      });
    } on LibraryException catch (error) {
      setState(() {
        _projects = const [];
        _projectTitles = const {};
        _loadError = error.message;
      });
    } on FileSystemException {
      setState(() {
        _projects = const [];
        _projectTitles = const {};
        _loadError = 'プロジェクト一覧を読み込めませんでした。';
      });
    }
  }

  Future<void> _open(Directory project) async {
    await showStorageError(context, () async {
      widget.library.markOpened(project);
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => FileList(
            library: widget.library,
            project: project,
            directory: project,
          ),
        ),
      );
      if (mounted) _reload();
    });
  }

  Future<void> _openGitHub() async {
    final project = await Navigator.of(context).push<Directory>(
      MaterialPageRoute(builder: (_) => GitHubPage(library: widget.library)),
    );
    if (!mounted || project == null) return;
    _reload();
    await _open(project);
  }

  Future<void> _openTrash() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => TrashPage(library: widget.library)),
    );
    if (mounted) _reload();
  }

  Future<void> _create() async {
    final name = await askName(
      context,
      'プロジェクトを作成',
      'プロジェクト名',
      validator: (value) => widget.library.validateEntryName(value),
    );
    if (name == null || !mounted) return;
    await showStorageError(context, () async {
      try {
        final created = widget.library.createProject(name);
        await _open(created);
      } finally {
        if (mounted) _reload();
      }
    });
  }

  Future<void> _act(Directory project, _ProjectAction action) async {
    final name = p.basename(project.path);
    await showStorageError(context, () async {
      switch (action) {
        case _ProjectAction.rename:
          final newName = await askName(
            context,
            'プロジェクト名を変更',
            'プロジェクト名',
            initial: name,
            validator: (value) => widget.library.validateEntryName(value),
          );
          if (newName != null && mounted) {
            widget.library.renameProject(project, newName);
          }
        case _ProjectAction.trash:
          final confirmed = await confirmAction(
            context,
            title: 'プロジェクトを削除しますか？',
            message: '「$name」と中のファイルを端末内のごみ箱に移します。',
            confirmLabel: '削除',
          );
          if (confirmed && mounted) {
            widget.library.trashProject(project);
          }
      }
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Novellog'),
        actions: [
          IconButton(
            tooltip: 'GitHub 連携',
            onPressed: _openGitHub,
            icon: const Icon(Icons.link_outlined),
          ),
          IconButton(
            tooltip: 'ごみ箱',
            onPressed: _openTrash,
            icon: const Icon(Icons.delete_outline),
          ),
          PopupMenuButton<ThemeMode>(
            tooltip: 'テーマ',
            icon: const Icon(Icons.brightness_6_outlined),
            initialValue: widget.theme,
            onSelected: (mode) =>
                showStorageError(context, () => widget.onThemeChanged(mode)),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: ThemeMode.system,
                checked: widget.theme == ThemeMode.system,
                child: const Text('端末に合わせる'),
              ),
              CheckedPopupMenuItem(
                value: ThemeMode.light,
                checked: widget.theme == ThemeMode.light,
                child: const Text('ライト'),
              ),
              CheckedPopupMenuItem(
                value: ThemeMode.dark,
                checked: widget.theme == ThemeMode.dark,
                child: const Text('ダーク'),
              ),
            ],
          ),
        ],
      ),
      body: _loadError != null
          ? StorageErrorView(message: _loadError!, onRetry: _reload)
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
              children: [
                Text(
                  'Every word has a history.',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 32),
                Text(
                  'プロジェクト',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                if (_projects.isEmpty) const Text('プロジェクトを作成して執筆を始めましょう。'),
                for (final project in _projects) _buildProjectTile(project),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('プロジェクトを作成'),
      ),
    );
  }

  Widget _buildProjectTile(Directory project) {
    final folderName = p.basename(project.path);
    final title = _projectTitles[project.path];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.auto_stories_outlined),
      title: Text(title ?? folderName),
      subtitle: title != null ? Text(folderName) : null,
      onTap: () => _open(project),
      trailing: PopupMenuButton<_ProjectAction>(
        tooltip: 'プロジェクトの操作',
        onSelected: (action) => _act(project, action),
        itemBuilder: (_) => const [
          PopupMenuItem(value: _ProjectAction.rename, child: Text('名前を変更')),
          PopupMenuItem(value: _ProjectAction.trash, child: Text('削除')),
        ],
      ),
    );
  }
}
