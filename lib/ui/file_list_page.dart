import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/word_count_log.dart';
import '../editor.dart';
import '../local_library.dart';
import '../project/project_config.dart';
import '../writing/novel_markup.dart';
import 'character_graph_page.dart';
import 'dialogs.dart';
import 'export_page.dart';
import 'git_history_page.dart';
import 'project_settings_page.dart';
import 'search_page.dart';
import 'word_count_chart_page.dart';

enum _FileAction { rename, move, trash }

enum _ProjectMenuAction { wordCountChart, characterGraph, export, settings }

/// プロジェクト内のフォルダおよび原稿ファイルの一覧画面です。
class FileList extends StatefulWidget {
  const FileList({
    super.key,
    required this.library,
    required this.project,
    required this.directory,
    this.embedded = false,
    this.onOpenDraft,
    this.onEntityMovedOrRenamed,
    this.onEntityTrashed,
    this.onFilesChanged,
    this.beforeFileMutation,
  });

  final LocalLibrary library;
  final Directory project;
  final Directory directory;
  final bool embedded;
  final void Function(File file)? onOpenDraft;
  final void Function(
    FileSystemEntity oldEntity,
    FileSystemEntity newEntity,
    bool isDirectory,
  )?
  onEntityMovedOrRenamed;
  final void Function(FileSystemEntity trashed, bool isDirectory)?
  onEntityTrashed;
  final VoidCallback? onFilesChanged;
  final bool Function()? beforeFileMutation;

  @override
  FileListState createState() => FileListState();
}

class FileListState extends State<FileList> {
  List<FileSystemEntity> _entries = const [];
  Map<String, DirectoryRole> _rootRoles = const {};
  bool _hasGit = false;
  late Directory _directory = widget.directory;
  late bool _workView =
      widget.embedded && p.equals(widget.directory.path, widget.project.path);
  Directory get _manuscriptDirectory =>
      ProjectConfig.loadSafe(
        widget.project,
      ).resolveDirectories(widget.project)[DirectoryRole.manuscripts] ??
      widget.project;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _cleanupAndReload();
  }

  void _cleanupAndReload() {
    try {
      widget.library.cleanupStaleStaging(_directory);
    } on LibraryException {
      // 読み込み側でエラーを表示するため、ここでは中断しません。
    } on FileSystemException {
      // 一時ディレクトリの掃除失敗では一覧表示を妨げません。
    }
    reload();
  }

  void reload() {
    if (widget.embedded && !_directory.existsSync()) {
      _directory = widget.project;
    }
    final hasGit = widget.library.hasGitDirectory(widget.project);
    final atProjectRoot = p.equals(
      p.normalize(_directory.absolute.path),
      p.normalize(widget.project.absolute.path),
    );
    try {
      final loaded = _workView
          ? _collectManuscriptFiles(widget.library, widget.project)
          : widget.library.entries(_directory);
      final rootRoles = atProjectRoot
          ? ProjectConfig.loadSafe(
              widget.project,
            ).resolveRootFolderRoles(widget.project)
          : const <String, DirectoryRole>{};
      setState(() {
        _entries = loaded;
        _rootRoles = rootRoles;
        _hasGit = hasGit;
        _loadError = null;
      });
    } on LibraryException catch (error) {
      setState(() {
        _entries = const [];
        _rootRoles = const {};
        _hasGit = hasGit;
        _loadError = error.message;
      });
    } on FileSystemException {
      setState(() {
        _entries = const [];
        _rootRoles = const {};
        _hasGit = hasGit;
        _loadError = 'ファイル一覧を読み込めませんでした。';
      });
    }
  }

  Future<void> createDraft() => _create(folder: false);

  Future<void> _create({required bool folder}) async {
    final target = !folder && _workView ? _manuscriptDirectory : _directory;
    var initial = '';
    if (!folder) {
      try {
        initial = widget.library.suggestDraftName(target);
      } on LibraryException {
        initial = '無題.txt';
      } on FileSystemException {
        initial = '無題.txt';
      }
    }
    final name = await askName(
      context,
      folder ? 'フォルダを作成' : 'ファイルを作成',
      folder ? 'フォルダ名' : 'ファイル名',
      initial: initial,
      validator: (value) => widget.library.validateEntryName(
        value,
        requireDraftExtension: !folder,
      ),
    );
    if (name == null || !mounted) return;
    await showStorageError(context, () async {
      try {
        if (folder) {
          widget.library.createFolder(target, name);
          widget.onFilesChanged?.call();
        } else {
          final file = widget.library.createDraft(target, name);
          widget.onFilesChanged?.call();
          await _open(file);
        }
      } finally {
        if (mounted) reload();
      }
    });
  }

  Future<void> _open(FileSystemEntity entry) async {
    if (widget.embedded) {
      if (entry is Directory) {
        _directory = entry;
        _workView = false;
        reload();
      } else {
        widget.onOpenDraft?.call(entry as File);
      }
      return;
    }
    await showStorageError(context, () async {
      final Widget page;
      if (entry is Directory) {
        page = FileList(
          library: widget.library,
          project: widget.project,
          directory: entry,
        );
      } else {
        final file = entry as File;
        page = DraftEditor(
          fileName: p.basename(file.path),
          draft: widget.library.read(file),
          save: (draft, text) {
            widget.library.save(file, draft, text);
            try {
              WordCountLog(
                widget.library.root,
              ).recordDirectorySnapshot(widget.project);
            } on Object {
              // 文字数ログの記録失敗では原稿の保存を妨げません。
            }
          },
          library: widget.library,
          project: widget.project,
        );
      }
      await Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => page));
      if (mounted) reload();
    });
  }

  Future<void> _act(FileSystemEntity entry, _FileAction action) async {
    final name = p.basename(entry.path);
    final isDirectory = entry is Directory;
    await showStorageError(context, () async {
      switch (action) {
        case _FileAction.rename:
          final newName = await askName(
            context,
            '名前を変更',
            '名前',
            initial: name,
            validator: (value) => widget.library.validateEntryName(
              value,
              requireDraftExtension: !isDirectory,
            ),
          );
          if (newName != null &&
              mounted &&
              (widget.beforeFileMutation?.call() ?? true)) {
            _notifyMove(
              entry,
              widget.library.rename(entry, newName),
              isDirectory,
            );
          }
        case _FileAction.move:
          final target = await showDialog<Directory>(
            context: context,
            builder: (_) => MoveFolderDialog(
              library: widget.library,
              project: widget.project,
              source: entry,
            ),
          );
          if (target != null &&
              mounted &&
              (widget.beforeFileMutation?.call() ?? true)) {
            _notifyMove(entry, widget.library.move(entry, target), isDirectory);
          }
        case _FileAction.trash:
          final confirmed = await confirmAction(
            context,
            title: isDirectory ? 'フォルダを削除しますか？' : 'ファイルを削除しますか？',
            message: isDirectory
                ? '「$name」と中の項目を端末内のごみ箱に移します。'
                : '「$name」を端末内のごみ箱に移します。',
            confirmLabel: '削除',
          );
          if (confirmed &&
              mounted &&
              (widget.beforeFileMutation?.call() ?? true)) {
            widget.library.trash(entry);
            widget.onEntityTrashed?.call(entry, isDirectory);
            widget.onFilesChanged?.call();
          }
      }
      if (mounted) reload();
    });
  }

  void _notifyMove(
    FileSystemEntity oldEntry,
    FileSystemEntity newEntry,
    bool isDirectory,
  ) {
    if (p.equals(oldEntry.path, newEntry.path)) return;
    try {
      widget.onEntityMovedOrRenamed?.call(oldEntry, newEntry, isDirectory);
    } finally {
      widget.onFilesChanged?.call();
      reload();
    }
  }

  String _resolveProjectTitle() {
    final title = ProjectConfig.loadSafe(widget.project).title?.trim();
    return (title != null && title.isNotEmpty)
        ? title
        : p.basename(widget.project.path);
  }

  Future<void> _openWordCountChart() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WordCountChartPage(
          wordCountLog: WordCountLog(widget.library.root),
          project: widget.project,
          projectTitle: _resolveProjectTitle(),
        ),
      ),
    );
    if (mounted) reload();
  }

  Future<void> _openCharacterGraph() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CharacterGraphPage(
          library: widget.library,
          project: widget.project,
          projectTitle: _resolveProjectTitle(),
        ),
      ),
    );
    if (mounted) reload();
  }

  Future<void> _openExport() async {
    final page = buildProjectExportPage(
      widget.library,
      widget.project,
      _resolveProjectTitle(),
    );
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (mounted) reload();
  }

  Future<void> _openProjectSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProjectSettingsPage(
          library: widget.library,
          project: widget.project,
        ),
      ),
    );
    if (mounted) reload();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildEmbedded();
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.directory.path)),
        actions: [
          IconButton(
            tooltip: '検索',
            onPressed: () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => SearchPage(
                    library: widget.library,
                    project: widget.project,
                  ),
                ),
              );
              if (mounted) reload();
            },
            icon: const Icon(Icons.search),
          ),
          if (_hasGit)
            IconButton(
              tooltip: '変更とコミット',
              onPressed: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => GitHistoryPage(
                      library: widget.library,
                      project: widget.project,
                    ),
                  ),
                );
                if (mounted) reload();
              },
              icon: const Icon(Icons.history),
            ),
          IconButton(
            tooltip: 'フォルダを作成',
            onPressed: () => _create(folder: true),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          PopupMenuButton<_ProjectMenuAction>(
            tooltip: '作品メニュー',
            onSelected: (action) {
              switch (action) {
                case _ProjectMenuAction.wordCountChart:
                  _openWordCountChart();
                case _ProjectMenuAction.characterGraph:
                  _openCharacterGraph();
                case _ProjectMenuAction.export:
                  _openExport();
                case _ProjectMenuAction.settings:
                  _openProjectSettings();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _ProjectMenuAction.wordCountChart,
                child: Row(
                  children: [
                    Icon(Icons.show_chart),
                    SizedBox(width: 12),
                    Text('文字数推移'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: _ProjectMenuAction.characterGraph,
                child: Row(
                  children: [
                    Icon(Icons.group_outlined),
                    SizedBox(width: 12),
                    Text('人物相関図'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: _ProjectMenuAction.export,
                child: Row(
                  children: [
                    Icon(Icons.save_alt),
                    SizedBox(width: 12),
                    Text('投稿出力'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: _ProjectMenuAction.settings,
                child: Row(
                  children: [
                    Icon(Icons.settings_outlined),
                    SizedBox(width: 12),
                    Text('作品設定'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _buildEntries(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(folder: false),
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('ファイルを作成'),
      ),
    );
  }

  Widget _buildEntries() => _loadError != null
      ? StorageErrorView(message: _loadError!, onRetry: reload)
      : _entries.isEmpty
      ? const Center(child: Text('ファイルやフォルダを作成できます。'))
      : ListView.builder(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
          itemCount: _entries.length,
          itemBuilder: (_, index) {
            final entry = _entries[index];
            final name = p.basename(entry.path);
            final role = entry is Directory ? _rootRoles[name] : null;
            final colorScheme = Theme.of(context).colorScheme;
            final textTheme = Theme.of(context).textTheme;
            return ListTile(
              leading: Icon(
                entry is Directory
                    ? Icons.folder_outlined
                    : Icons.description_outlined,
              ),
              title: Text(_workView ? p.basenameWithoutExtension(name) : name),
              subtitle: role != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            role.label,
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ),
                    )
                  : _workView
                  ? Text(p.relative(entry.path, from: widget.project.path))
                  : null,
              onTap: () => _open(entry),
              trailing: PopupMenuButton<_FileAction>(
                tooltip: '項目の操作',
                onSelected: (action) => _act(entry, action),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _FileAction.rename,
                    child: Text('名前を変更'),
                  ),
                  PopupMenuItem(value: _FileAction.move, child: Text('移動')),
                  PopupMenuItem(value: _FileAction.trash, child: Text('削除')),
                ],
              ),
            );
          },
        );

  Widget _buildEmbedded() {
    final segments = p.equals(_directory.path, widget.project.path)
        ? const <String>[]
        : p.split(p.relative(_directory.path, from: widget.project.path));
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('作品ビュー'),
                  selected: _workView,
                  onSelected: (_) {
                    _workView = true;
                    reload();
                  },
                ),
                ChoiceChip(
                  label: const Text('フォルダ構造'),
                  selected: !_workView,
                  onSelected: (_) {
                    _workView = false;
                    reload();
                  },
                ),
                if (!_workView)
                  IconButton(
                    tooltip: 'フォルダを作成',
                    onPressed: () => _create(folder: true),
                    icon: const Icon(Icons.create_new_folder_outlined),
                  ),
              ],
            ),
          ),
          if (!_workView)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  for (var depth = 0; depth <= segments.length; depth++) ...[
                    if (depth > 0) const Icon(Icons.chevron_right, size: 18),
                    TextButton(
                      onPressed: () => _open(
                        Directory(
                          p.joinAll([
                            widget.project.path,
                            ...segments.take(depth),
                          ]),
                        ),
                      ),
                      child: Text(depth == 0 ? '作品ルート' : segments[depth - 1]),
                    ),
                  ],
                ],
              ),
            ),
          Expanded(child: _buildEntries()),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: createDraft,
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('ファイルを作成'),
      ),
    );
  }
}

/// 役割設定を反映して、作品ビューおよび投稿出力用の原稿を列挙します。
List<File> _collectManuscriptFiles(LocalLibrary library, Directory project) {
  final resolved = ProjectConfig.loadSafe(project).resolveDirectories(project);
  final excluded = resolved.entries
      .where((entry) => entry.key != DirectoryRole.manuscripts)
      .map((entry) => entry.value.path);
  final files = <File>[];
  void walk(Directory directory) {
    if (excluded.any((path) => p.equals(path, directory.path))) return;
    final entries = library.entries(directory)
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    for (final entry in entries) {
      if (entry is File) {
        files.add(entry);
        continue;
      }
      try {
        walk(entry as Directory);
      } on LibraryException {
        // 読み取れないサブフォルダは飛ばします。
      } on FileSystemException {
        // 読み取れないサブフォルダは飛ばします。
      }
    }
  }

  walk(resolved[DirectoryRole.manuscripts] ?? project);
  return files;
}

List<ExportChapter> _collectExportChapters(
  LocalLibrary library,
  Directory project,
) {
  final chapters = <ExportChapter>[];
  for (final file in _collectManuscriptFiles(library, project)) {
    try {
      chapters.add(
        ExportChapter(
          title: p.basenameWithoutExtension(file.path),
          content: library.read(file).text,
        ),
      );
    } on LibraryException {
      // 読み込めないファイルは飛ばします。
    } on FileSystemException {
      // 読み込めないファイルは飛ばします。
    }
  }
  return chapters;
}

ExportPage buildProjectExportPage(
  LocalLibrary library,
  Directory project,
  String title,
) => ExportPage(
  title: title,
  chapters: _collectExportChapters(library, project),
  targetDirectory: Directory(
    p.join(library.root.path, 'exports', p.basename(project.path)),
  ),
  validateFileName: (name) => library.validateEntryName(name),
);
