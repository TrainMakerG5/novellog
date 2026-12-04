import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../editor.dart';
import '../local_library.dart';
import 'dialogs.dart';
import 'git_history_page.dart';

enum _FileAction { rename, move, trash }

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
    try {
      final loaded = widget.library.entries(widget.directory);
      setState(() {
        _entries = loaded;
        _hasGit = hasGit;
        _loadError = null;
      });
    } on LibraryException catch (error) {
      setState(() {
        _entries = const [];
        _hasGit = hasGit;
        _loadError = error.message;
      });
    } on FileSystemException {
      setState(() {
        _entries = const [];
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
          save: (draft, text) => widget.library.save(file, draft, text),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.directory.path)),
        actions: [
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
                return ListTile(
                  leading: Icon(
                    entry is Directory
                        ? Icons.folder_outlined
                        : Icons.description_outlined,
                  ),
                  title: Text(p.basename(entry.path)),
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
