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
  });

  final LocalLibrary library;
  final Directory project;
  final Directory directory;

  @override
  State<FileList> createState() => _FileListState();
}

class _FileListState extends State<FileList> {
  List<FileSystemEntity> _entries = const [];
  Map<String, DirectoryRole> _rootRoles = const {};
  bool _hasGit = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _cleanupAndReload();
  }

  void _cleanupAndReload() {
    try {
      widget.library.cleanupStaleStaging(widget.directory);
    } on LibraryException {
      // 読み込み側でエラーを表示するため、ここでは中断しません。
    } on FileSystemException {
      // 一時ディレクトリの掃除失敗では一覧表示を妨げません。
    }
    _reload();
  }

  void _reload() {
    final hasGit = widget.library.hasGitDirectory(widget.project);
    final atProjectRoot = p.equals(
      p.normalize(widget.directory.absolute.path),
      p.normalize(widget.project.absolute.path),
    );
    try {
      final loaded = widget.library.entries(widget.directory);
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

  Future<void> _create({required bool folder}) async {
    var initial = '';
    if (!folder) {
      try {
        initial = widget.library.suggestDraftName(widget.directory);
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
          widget.library.createFolder(widget.directory, name);
        } else {
          final file = widget.library.createDraft(widget.directory, name);
          await _open(file);
        }
      } finally {
        if (mounted) _reload();
      }
    });
  }

  Future<void> _open(FileSystemEntity entry) async {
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
      if (mounted) _reload();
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
          if (newName != null && mounted) {
            widget.library.rename(entry, newName);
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
          if (target != null && mounted) {
            widget.library.move(entry, target);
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
          if (confirmed && mounted) {
            widget.library.trash(entry);
          }
      }
      if (mounted) _reload();
    });
  }

  String _resolveProjectTitle() {
    final title = ProjectConfig.loadSafe(widget.project).title?.trim();
    return (title != null && title.isNotEmpty)
        ? title
        : p.basename(widget.project.path);
  }

  List<ExportChapter> _collectExportChapters() {
    final root = Directory(p.normalize(widget.project.absolute.path));
    final config = ProjectConfig.loadSafe(root);
    final resolved = config.resolveDirectories(root);
    final manuscriptsDir = resolved[DirectoryRole.manuscripts];
    final scanRoot = manuscriptsDir ?? root;
    final excludedDirs = <String>{
      for (final entry in resolved.entries)
        if (entry.key != DirectoryRole.manuscripts)
          p.normalize(entry.value.absolute.path),
    };

    final files = <File>[];
    void walk(Directory directory) {
      final normalizedDir = p.normalize(directory.absolute.path);
      if (excludedDirs.contains(normalizedDir)) return;
      final List<FileSystemEntity> entries;
      try {
        if (FileSystemEntity.typeSync(normalizedDir, followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        entries = Directory(normalizedDir).listSync(followLinks: false)
          ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
      } on FileSystemException {
        return;
      }

      for (final entry in entries) {
        final name = p.basename(entry.path);
        if (name.startsWith('.')) continue;
        final FileSystemEntityType type;
        try {
          type = FileSystemEntity.typeSync(entry.path, followLinks: false);
        } on FileSystemException {
          continue;
        }
        if (type == FileSystemEntityType.directory) {
          walk(Directory(entry.path));
        } else if (type == FileSystemEntityType.file && _isDraftFile(name)) {
          files.add(File(entry.path));
        }
      }
    }

    walk(scanRoot);

    final chapters = <ExportChapter>[];
    for (final file in files) {
      try {
        final draft = widget.library.read(file);
        chapters.add(
          ExportChapter(
            title: p.basenameWithoutExtension(file.path),
            content: draft.text,
          ),
        );
      } on LibraryException {
        // 読み込めないファイルはスキップして他の章の出力を継続します。
      } on FileSystemException {
        // 読み込み失敗時はスキップして他の章の出力を継続します。
      }
    }
    return chapters;
  }

  static bool _isDraftFile(String name) => const {
    '.txt',
    '.md',
    '.markdown',
  }.contains(p.extension(name).toLowerCase());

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
    if (mounted) _reload();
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
    if (mounted) _reload();
  }

  Future<void> _openExport() async {
    final chapters = _collectExportChapters();
    final exportDir = Directory(
      p.join(
        widget.library.root.path,
        'exports',
        p.basename(widget.project.path),
      ),
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExportPage(
          title: _resolveProjectTitle(),
          chapters: chapters,
          targetDirectory: exportDir,
          validateFileName: (name) => widget.library.validateEntryName(name),
        ),
      ),
    );
    if (mounted) _reload();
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
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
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
              if (mounted) _reload();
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
                if (mounted) _reload();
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
      body: _loadError != null
          ? StorageErrorView(message: _loadError!, onRetry: _reload)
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
                  title: Text(name),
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
                      PopupMenuItem(
                        value: _FileAction.trash,
                        child: Text('削除'),
                      ),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(folder: false),
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('ファイルを作成'),
      ),
    );
  }
}
