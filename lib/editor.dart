import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'editor_controller.dart';
import 'local_library.dart';
import 'ui/export_page.dart';
import 'ui/preview_page.dart';
import 'ui/reference_sheet.dart';
import 'writing/ruby_preview.dart';

/// 原稿の執筆画面です。IME 変換中を保護しながら確定済みテキストを自動保存します。
class DraftEditor extends StatefulWidget {
  const DraftEditor({
    super.key,
    required this.fileName,
    required this.draft,
    required this.save,
    this.library,
    this.project,
  });

  final String fileName;
  final Draft draft;
  final void Function(Draft draft, String text) save;
  final LocalLibrary? library;
  final Directory? project;

  @override
  State<DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<DraftEditor> {
  late final DraftEditorController _editor;
  late final TextEditingController _textController;
  late final UndoHistoryController _undoController;
  late final ScrollController _scrollController;
  late final AppLifecycleListener _lifecycle;
  bool _showingExitDialog = false;

  @override
  void initState() {
    super.initState();
    _editor = DraftEditorController(draft: widget.draft, save: widget.save);
    _textController = TextEditingController(text: _editor.committedText)
      ..addListener(_onTextChanged);
    _undoController = UndoHistoryController();
    _scrollController = ScrollController();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          _editor.flush();
        }
      },
    );
  }

  void _onTextChanged() {
    _editor.handleEditingValue(_textController.value);
  }

  Future<void> _back() async {
    if (_editor.isComposing) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('入力を確定してから戻ってください。')));
      return;
    }
    if (_editor.flush()) {
      _popIfPossible();
      return;
    }
    if (_showingExitDialog || !mounted) return;
    setState(() => _showingExitDialog = true);
    try {
      final action = await showDialog<_ExitAction>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('変更を保存できませんでした'),
          content: Text(
            '${_editor.errorMessage ?? 'ファイルへの保存に失敗しました。'}\n'
            '再試行するか、保存せずに戻るかを選択してください。',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.discard),
              child: const Text('保存せずに戻る'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.keepEditing),
              child: const Text('編集を続ける'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.retry),
              child: const Text('再試行'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      switch (action) {
        case _ExitAction.retry:
          if (_editor.flush()) {
            _popIfPossible();
          }
        case _ExitAction.discard:
          _popIfPossible();
        case _ExitAction.keepEditing || null:
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _showingExitDialog = false);
      }
    }
  }

  void _popIfPossible() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  Future<void> _handleMenuAction(_EditorMenuAction action) async {
    final text = _textController.text;
    switch (action) {
      case _EditorMenuAction.preview:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => PreviewPage(title: widget.fileName, text: text),
          ),
        );
      case _EditorMenuAction.export:
        final exportDir = widget.library != null && widget.project != null
            ? Directory(
                p.join(
                  widget.library!.root.path,
                  'exports',
                  p.basename(widget.project!.path),
                ),
              )
            : null;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ExportPage(
              title: widget.fileName,
              text: text,
              targetDirectory: exportDir,
              suggestedFileName: widget.fileName,
            ),
          ),
        );
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _undoController.dispose();
    _scrollController.dispose();
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _editor,
      builder: (context, _) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            appBar: AppBar(
              leading: BackButton(onPressed: _back),
              title: Text(widget.fileName),
              actions: [
                if (widget.library != null && widget.project != null)
                  IconButton(
                    tooltip: '資料',
                    onPressed: () => showReferenceSheet(
                      context,
                      library: widget.library!,
                      project: widget.project!,
                    ),
                    icon: const Icon(Icons.menu_book_outlined),
                  ),
                ValueListenableBuilder<UndoHistoryValue>(
                  valueListenable: _undoController,
                  builder: (context, value, _) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '元に戻す',
                          onPressed: value.canUndo
                              ? _undoController.undo
                              : null,
                          icon: const Icon(Icons.undo),
                        ),
                        IconButton(
                          tooltip: 'やり直す',
                          onPressed: value.canRedo
                              ? _undoController.redo
                              : null,
                          icon: const Icon(Icons.redo),
                        ),
                      ],
                    );
                  },
                ),
                PopupMenuButton<_EditorMenuAction>(
                  tooltip: '原稿メニュー',
                  onSelected: _handleMenuAction,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _EditorMenuAction.preview,
                      child: Text('プレビュー'),
                    ),
                    PopupMenuItem(
                      value: _EditorMenuAction.export,
                      child: Text('投稿出力'),
                    ),
                  ],
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  if (_editor.hasSaveError && _editor.errorMessage != null)
                    Material(
                      color: colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.error_outline,
                              size: 18,
                              color: colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _editor.errorMessage!,
                                style: TextStyle(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Scrollbar(
                      controller: _scrollController,
                      child: TextField(
                        controller: _textController,
                        undoController: _undoController,
                        scrollController: _scrollController,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 17, height: 1.65),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.fromLTRB(20, 12, 20, 48),
                          hintText: '本文を書く',
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  NovelMarkupToolbar(
                    controller: _textController,
                    initiallyExpanded: false,
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_editor.characterCount} 文字 · ${_editor.lineCount} 行',
                          ),
                        ),
                        if (_editor.hasSaveError && !_showingExitDialog)
                          TextButton(
                            onPressed: _editor.flush,
                            child: const Text('再試行'),
                          ),
                        Flexible(
                          child: Text(
                            _editor.statusLabel,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _ExitAction { retry, keepEditing, discard }

enum _EditorMenuAction { preview, export }
