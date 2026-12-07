import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../local_library.dart';
import '../project/project_config.dart';

/// 作品のタイトル、フォルダの役割割り当て、コミット書式を編集する画面です。
class ProjectSettingsPage extends StatefulWidget {
  /// ローカルライブラリと設定対象のプロジェクトを指定して生成します。
  const ProjectSettingsPage({
    super.key,
    required this.library,
    required this.project,
  });

  /// ローカルライブラリです。
  final LocalLibrary library;

  /// 設定を編集する作品のディレクトリです。
  final Directory project;

  @override
  State<ProjectSettingsPage> createState() => _ProjectSettingsPageState();
}

class _ProjectSettingsPageState extends State<ProjectSettingsPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _commitFormatController;
  late final Map<DirectoryRole, TextEditingController> _dirControllers;

  ProjectConfig _config = const ProjectConfig();
  String? _loadError;
  Map<DirectoryRole, String> _autoDetectedByRole = const {};
  List<String> _availableFolders = const [];

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _commitFormatController = TextEditingController();
    _dirControllers = {
      for (final role in DirectoryRole.values) role: TextEditingController(),
    };
    _load();
    _titleController.addListener(_onChanged);
    _commitFormatController.addListener(_onChanged);
    for (final controller in _dirControllers.values) {
      controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _commitFormatController.dispose();
    for (final controller in _dirControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _load() {
    ProjectConfig loaded = const ProjectConfig();
    String? loadError;
    try {
      loaded = ProjectConfig.load(widget.project);
    } on ProjectConfigException catch (error) {
      loadError = '${error.message} 既存の設定ファイルを保護するため、このままでは保存できません。';
    } on FileSystemException {
      loadError = '設定ファイルを読み込めませんでした。既存の設定ファイルを保護するため、このままでは保存できません。';
    }

    final folders = _collectFolders();
    final autoDetected = _detectRootFolders();

    _config = loaded;
    _loadError = loadError;
    _availableFolders = folders;
    _autoDetectedByRole = autoDetected;

    _titleController.text = loaded.title ?? '';
    _commitFormatController.text = loaded.sync.commitFormat ?? '';
    for (final role in DirectoryRole.values) {
      _dirControllers[role]!.text = loaded.directories[role] ?? '';
    }
  }

  List<String> _collectFolders() {
    final root = Directory(p.normalize(widget.project.absolute.path));
    final folders = <String>[];

    void walk(Directory current) {
      final List<FileSystemEntity> entries;
      try {
        if (FileSystemEntity.typeSync(current.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        entries = current.listSync(followLinks: false)
          ..sort((a, b) => a.path.compareTo(b.path));
      } on FileSystemException {
        return;
      }

      for (final entry in entries) {
        final name = p.basename(entry.path);
        if (name.startsWith('.')) continue;
        if (FileSystemEntity.typeSync(entry.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          continue;
        }
        if (entry is! Directory) continue;
        final relative = p
            .split(p.relative(entry.path, from: root.path))
            .join('/');
        if (ProjectConfig.validateRelativePath(relative) == null) {
          folders.add(relative);
          walk(entry);
        }
      }
    }

    walk(root);
    return folders;
  }

  Map<DirectoryRole, String> _detectRootFolders() {
    final root = Directory(p.normalize(widget.project.absolute.path));
    final detected = <DirectoryRole, String>{};
    try {
      if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return detected;
      }
      final entries = root.listSync(followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final entry in entries.whereType<Directory>()) {
        final name = p.basename(entry.path);
        if (name.startsWith('.') ||
            FileSystemEntity.typeSync(entry.path, followLinks: false) !=
                FileSystemEntityType.directory) {
          continue;
        }
        final role = ProjectConfig.detectRoleByName(name);
        if (role != null && !detected.containsKey(role)) {
          detected[role] = name;
        }
      }
    } on FileSystemException {
      return detected;
    }
    return detected;
  }

  bool _directoryExists(String relativePath) {
    final normalized = ProjectConfig.normalizeRelativePath(relativePath);
    if (normalized == null) return false;
    var current = p.normalize(widget.project.absolute.path);
    try {
      if (FileSystemEntity.typeSync(current, followLinks: false) !=
          FileSystemEntityType.directory) {
        return false;
      }
      for (final segment in normalized.split('/')) {
        current = p.join(current, segment);
        if (FileSystemEntity.typeSync(current, followLinks: false) !=
            FileSystemEntityType.directory) {
          return false;
        }
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  String? _validateRolePath(DirectoryRole role, String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final error = ProjectConfig.validateRelativePath(trimmed);
    if (error != null) return error;
    for (final entry in _dirControllers.entries) {
      if (entry.key == role) continue;
      if (entry.value.text.trim() == trimmed) {
        return '「${entry.key.label}」と同じフォルダは指定できません。';
      }
    }
    return null;
  }

  Future<void> _pickFolder(DirectoryRole role) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${role.label}のフォルダを選択'),
        content: SizedBox(
          width: 320,
          child: _availableFolders.isEmpty
              ? const Text('プロジェクト内に選択できるフォルダがありません。')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final folder in _availableFolders)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(folder),
                          onTap: () => Navigator.of(dialogContext).pop(folder),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('キャンセル'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      _dirControllers[role]!.text = selected;
    }
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final titleText = _titleController.text.trim();
    final commitFormatText = _commitFormatController.text.trim();
    final directories = <DirectoryRole, String>{};
    for (final role in DirectoryRole.values) {
      final path = _dirControllers[role]!.text.trim();
      if (path.isNotEmpty) {
        directories[role] = path;
      }
    }

    final updated = _config.copyWith(
      title: titleText.isEmpty ? null : titleText,
      clearTitle: titleText.isEmpty,
      directories: directories,
      sync: SyncConfig(
        commitFormat: commitFormatText.isEmpty ? null : commitFormatText,
      ),
    );

    try {
      updated.save(widget.project);
      setState(() {
        _config = updated;
        _loadError = null;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('作品設定を保存しました。')));
      Navigator.of(context).pop(true);
    } on ProjectConfigException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on FileSystemException {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('作品設定の保存に失敗しました。')));
    }
  }

  String _commitPreview() {
    final titleText = _titleController.text.trim();
    final commitFormatText = _commitFormatController.text.trim();
    return ProjectConfig(
      title: titleText.isEmpty ? null : titleText,
      sync: SyncConfig(
        commitFormat: commitFormatText.isEmpty ? null : commitFormatText,
      ),
    ).formatCommitMessage(
      projectFolderName: p.basename(widget.project.path),
      changedFileCount: 2,
      changedFiles: const ['序章.md', '登場人物.txt'],
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final folderName = p.basename(widget.project.path);

    return Scaffold(
      appBar: AppBar(
        title: const Text('作品設定'),
        actions: [
          TextButton(
            onPressed: _loadError == null ? _save : null,
            child: const Text('保存'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
          children: [
            if (_loadError != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_outlined,
                      color: colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _loadError!,
                        style: TextStyle(color: colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text('基本情報', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            TextFormField(
              controller: _titleController,
              decoration: InputDecoration(
                labelText: '作品タイトル',
                hintText: folderName,
                helperText: '空欄の場合はプロジェクト一覧でフォルダ名が表示されます。',
                suffixIcon: _titleController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'タイトルをクリア',
                        onPressed: _titleController.clear,
                        icon: const Icon(Icons.clear),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 24),
            Text('ディレクトリの役割', style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '空欄の役割はプロジェクト直下のフォルダ名から自動検出されます。',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            for (final role in DirectoryRole.values) ...[
              _buildRoleField(role),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 16),
            Text('Git コミット設定', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            TextFormField(
              controller: _commitFormatController,
              decoration: InputDecoration(
                labelText: 'コミットメッセージ書式',
                hintText: ProjectConfig.defaultCommitFormat,
                helperText:
                    '利用可能: {datetime}, {date}, {time}, {title}, {project}, {count}, {files}',
                helperMaxLines: 2,
                suffixIcon: _commitFormatController.text.isNotEmpty
                    ? IconButton(
                        tooltip: '既定に戻す',
                        onPressed: _commitFormatController.clear,
                        icon: const Icon(Icons.restart_alt),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'プレビュー: ${_commitPreview()}',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('設定を保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleField(DirectoryRole role) {
    final controller = _dirControllers[role]!;
    final value = controller.text.trim();
    final autoName = _autoDetectedByRole[role];
    final String helperText;
    if (value.isNotEmpty) {
      if (ProjectConfig.validateRelativePath(value) == null &&
          !_directoryExists(value)) {
        helperText = '指定フォルダはまだ存在しません（設定は保存できます）。';
      } else {
        helperText = '明示設定が自動検出より優先されます。';
      }
    } else if (autoName != null) {
      helperText = '自動検出: $autoName';
    } else {
      helperText = '自動検出対象なし';
    }

    return TextFormField(
      controller: controller,
      validator: (raw) => _validateRolePath(role, raw),
      decoration: InputDecoration(
        labelText: role.label,
        hintText: autoName ?? '相対パス（例: ${role.label}）',
        helperText: helperText,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'フォルダを選択',
              onPressed: () => _pickFolder(role),
              icon: const Icon(Icons.folder_open_outlined),
            ),
            if (value.isNotEmpty)
              IconButton(
                tooltip: '自動検出に戻す',
                onPressed: controller.clear,
                icon: const Icon(Icons.restart_alt),
              ),
          ],
        ),
      ),
    );
  }
}
