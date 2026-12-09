import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../local_library.dart';

/// 名前を入力するダイアログを表示します。
///
/// [validator] を指定した場合、不正な入力をダイアログ内に表示し、
/// 入力内容を失わずに修正できるようにします。
Future<String?> askName(
  BuildContext context,
  String title,
  String label, {
  String initial = '',
  String? Function(String trimmed)? validator,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _NameInputDialog(
      title: title,
      label: label,
      initial: initial,
      validator: validator,
    ),
  );
}

class _NameInputDialog extends StatefulWidget {
  const _NameInputDialog({
    required this.title,
    required this.label,
    required this.initial,
    this.validator,
  });

  final String title;
  final String label;
  final String initial;
  final String? Function(String trimmed)? validator;

  @override
  State<_NameInputDialog> createState() => _NameInputDialogState();
}

class _NameInputDialogState extends State<_NameInputDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    final error = widget.validator?.call(trimmed);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextFormField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onFieldSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(onPressed: _submit, child: const Text('確定')),
      ],
    );
  }
}

/// 削除などの確認ダイアログを表示します。
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

/// 同一プロジェクト内の移動先フォルダを選択するダイアログです。
class MoveFolderDialog extends StatefulWidget {
  const MoveFolderDialog({
    super.key,
    required this.library,
    required this.project,
    required this.source,
  });

  final LocalLibrary library;
  final Directory project;
  final FileSystemEntity source;

  @override
  State<MoveFolderDialog> createState() => _MoveFolderDialogState();
}

class _MoveFolderDialogState extends State<MoveFolderDialog> {
  late Directory _directory = widget.project;
  List<Directory> _folders = const [];
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadFolders();
  }

  void _loadFolders() {
    try {
      final loaded = widget.library
          .entries(_directory)
          .whereType<Directory>()
          .where((folder) => !p.equals(folder.path, widget.source.path))
          .toList();
      _folders = loaded;
      _loadError = null;
    } on LibraryException catch (error) {
      _folders = const [];
      _loadError = error.message;
    } on FileSystemException {
      _folders = const [];
      _loadError = 'フォルダ一覧を読み込めませんでした。';
    }
  }

  void _navigateTo(Directory next) {
    setState(() {
      _directory = next;
      _loadFolders();
    });
  }

  String _currentLocationLabel() {
    final projectName = p.basename(widget.project.path);
    if (p.equals(_directory.path, widget.project.path)) {
      return projectName;
    }
    final relative = p.relative(_directory.path, from: widget.project.path);
    return '$projectName/${p.split(relative).join('/')}';
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = p.equals(_directory.path, widget.project.path);
    final tokens = NovellogTokens.of(context);
    return AlertDialog(
      title: const Text('移動先のフォルダ'),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _currentLocationLabel(),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              SizedBox(height: tokens.spacing.sm),
              Divider(height: 1, color: tokens.hairlineBorder),
              SizedBox(height: tokens.spacing.xs),
              if (!atRoot)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.arrow_upward),
                  title: const Text('親フォルダ'),
                  onTap: () => _navigateTo(_directory.parent),
                ),
              if (_loadError != null)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: tokens.spacing.sm),
                  child: NovellogErrorBanner(message: _loadError!),
                )
              else ...[
                for (final folder in _folders)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(p.basename(folder.path)),
                    onTap: () => _navigateTo(folder),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: _loadError == null
              ? () => Navigator.of(context).pop(_directory)
              : null,
          child: const Text('ここに移動'),
        ),
      ],
    );
  }
}

/// 一覧の読み込みに失敗した場合に画面全体が落ちないよう表示する共通ビューです。
class StorageErrorView extends StatelessWidget {
  const StorageErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return NovellogEmptyState(
      icon: Icons.error_outline,
      title: message,
      action: FilledButton.tonal(
        onPressed: onRetry,
        child: const Text('再読み込み'),
      ),
    );
  }
}

/// ファイル操作の例外を捕捉してスナックバーで通知します。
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
