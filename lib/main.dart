import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'editor.dart';
import 'local_library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  runApp(NovellogApp(library: LocalLibrary(documents)));
}

class NovellogApp extends StatefulWidget {
  const NovellogApp({super.key, required this.library});

  final LocalLibrary library;

  @override
  State<NovellogApp> createState() => _NovellogAppState();
}

class _NovellogAppState extends State<NovellogApp> {
  late ThemeMode _theme = ThemeMode.values.firstWhere(
    (mode) => mode.name == widget.library.theme,
    orElse: () => ThemeMode.system,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Novellog',
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff566952)),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff566952),
          brightness: Brightness.dark,
        ),
      ),
      themeMode: _theme,
      home: ProjectList(
        library: widget.library,
        theme: _theme,
        onThemeChanged: (mode) {
          widget.library.setTheme(mode.name);
          setState(() => _theme = mode);
        },
      ),
    );
  }
}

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
      if (mounted) setState(() {});
    });
  }

  Future<void> _create() async {
    final name = await askName(context, 'プロジェクトを作成', 'プロジェクト名');
    if (name == null || !mounted) return;
    await showStorageError(
      context,
      () => _open(widget.library.createProject(name)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final projects = widget.library.projects();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Novellog'),
        actions: [
          PopupMenuButton<ThemeMode>(
            tooltip: 'テーマ',
            icon: const Icon(Icons.brightness_6_outlined),
            initialValue: widget.theme,
            onSelected: (mode) =>
                showStorageError(context, () => widget.onThemeChanged(mode)),
            itemBuilder: (_) => const [
              PopupMenuItem(value: ThemeMode.system, child: Text('端末に合わせる')),
              PopupMenuItem(value: ThemeMode.light, child: Text('ライト')),
              PopupMenuItem(value: ThemeMode.dark, child: Text('ダーク')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
        children: [
          Text(
            'Every word has a history.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 32),
          Text('プロジェクト', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          if (projects.isEmpty) const Text('プロジェクトを作成して執筆を始めましょう。'),
          for (final project in projects)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.auto_stories_outlined),
              title: Text(p.basename(project.path)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(project),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('プロジェクトを作成'),
      ),
    );
  }
}

enum _FileAction { rename, move, trash }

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
  Future<void> _create({required bool folder}) async {
    final name = await askName(
      context,
      folder ? 'フォルダを作成' : 'ファイルを作成',
      folder ? 'フォルダ名' : 'ファイル名',
      initial: folder ? '' : '無題.txt',
    );
    if (name == null || !mounted) return;
    await showStorageError(context, () async {
      if (folder) {
        widget.library.createFolder(widget.directory, name);
      } else {
        final file = widget.library.createDraft(widget.directory, name);
        await _open(file);
      }
      if (mounted) setState(() {});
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
      if (mounted) setState(() {});
    });
  }

  Future<void> _act(FileSystemEntity entry, _FileAction action) async {
    final name = p.basename(entry.path);
    await showStorageError(context, () async {
      switch (action) {
        case _FileAction.rename:
          final newName = await askName(context, '名前を変更', '名前', initial: name);
          if (newName != null && mounted) widget.library.rename(entry, newName);
        case _FileAction.move:
          final target = await showDialog<Directory>(
            context: context,
            builder: (_) => _MoveDialog(
              library: widget.library,
              project: widget.project,
              source: entry,
            ),
          );
          if (target != null && mounted) widget.library.move(entry, target);
        case _FileAction.trash:
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('ファイルを削除しますか？'),
              content: Text('「$name」を端末内のごみ箱に移します。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('キャンセル'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('削除'),
                ),
              ],
            ),
          );
          if (confirmed == true && mounted) widget.library.trash(entry as File);
      }
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.library.entries(widget.directory);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.directory.path)),
        actions: [
          IconButton(
            tooltip: 'フォルダを作成',
            onPressed: () => _create(folder: true),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
        ],
      ),
      body: entries.isEmpty
          ? const Center(child: Text('ファイルやフォルダを作成できます。'))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
              itemCount: entries.length,
              itemBuilder: (_, index) {
                final entry = entries[index];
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
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: _FileAction.rename,
                        child: Text('名前を変更'),
                      ),
                      const PopupMenuItem(
                        value: _FileAction.move,
                        child: Text('移動'),
                      ),
                      if (entry is File)
                        const PopupMenuItem(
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

class _MoveDialog extends StatefulWidget {
  const _MoveDialog({
    required this.library,
    required this.project,
    required this.source,
  });

  final LocalLibrary library;
  final Directory project;
  final FileSystemEntity source;

  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  late Directory _directory = widget.project;

  @override
  Widget build(BuildContext context) {
    final folders = widget.library
        .entries(_directory)
        .whereType<Directory>()
        .where((folder) => !p.equals(folder.path, widget.source.path));
    return AlertDialog(
      title: const Text('移動先のフォルダ'),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(p.basename(_directory.path)),
              if (!p.equals(_directory.path, widget.project.path))
                ListTile(
                  leading: const Icon(Icons.arrow_upward),
                  title: const Text('親フォルダ'),
                  onTap: () => setState(() => _directory = _directory.parent),
                ),
              for (final folder in folders)
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(p.basename(folder.path)),
                  onTap: () => setState(() => _directory = folder),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _directory),
          child: const Text('ここに移動'),
        ),
      ],
    );
  }
}

Future<String?> askName(
  BuildContext context,
  String title,
  String label, {
  String initial = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) {
      var value = initial;
      return AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
          onChanged: (text) => value = text,
          onFieldSubmitted: (_) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: const Text('確定'),
          ),
        ],
      );
    },
  );
}

Future<void> showStorageError(
  BuildContext context,
  FutureOr<void> Function() action,
) async {
  String message;
  try {
    await action();
    return;
  } on LibraryException catch (error) {
    message = error.message;
  } on FileSystemException {
    message = 'ファイル操作に失敗しました。';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
