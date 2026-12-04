import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'local_library.dart';

class DraftEditor extends StatefulWidget {
  const DraftEditor({
    super.key,
    required this.fileName,
    required this.draft,
    required this.save,
  });

  final String fileName;
  final Draft draft;
  final void Function(Draft draft, String text) save;

  @override
  State<DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<DraftEditor> {
  late final TextEditingController _controller;
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  late String _savedText;
  late String _committedText;
  bool _failed = false;
  bool _composing = false;

  @override
  void initState() {
    super.initState();
    _savedText = _committedText = widget.draft.text;
    _controller = TextEditingController(text: _savedText)
      ..addListener(_changed);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused) {
          _flush();
        }
      },
    );
  }

  void _changed() {
    final value = _controller.value;
    final composing =
        value.isComposingRangeValid && !value.composing.isCollapsed;
    if (_composing != composing) setState(() => _composing = composing);
    if (composing || value.text == _committedText) return;
    _committedText = value.text;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), _flush);
    setState(() {});
  }

  bool _flush() {
    _timer?.cancel();
    if (_savedText == _committedText) {
      if (_failed && mounted) setState(() => _failed = false);
      return true;
    }
    try {
      widget.save(widget.draft, _committedText);
      _savedText = _committedText;
      if (mounted) setState(() => _failed = false);
      return true;
    } on FileSystemException {
      if (mounted) setState(() => _failed = true);
    } on LibraryException {
      if (mounted) setState(() => _failed = true);
    }
    return false;
  }

  void _back() {
    if (_composing) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('入力を確定してから戻ってください。')));
      return;
    }
    if (_flush()) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pending = _savedText != _committedText;
    final lines = '\n'.allMatches(_committedText).length + 1;
    final characters = _committedText.characters.length - lines + 1;
    final status = _failed
        ? '保存に失敗しました'
        : _composing || pending
        ? '編集中'
        : '端末に保存済み';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _back),
          title: Text(widget.fileName),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  keyboardType: TextInputType.multiline,
                  style: const TextStyle(fontSize: 17, height: 1.65),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    hintText: '本文を書く',
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('$characters 文字 · $lines 行')),
                    if (_failed)
                      TextButton(onPressed: _flush, child: const Text('再試行')),
                    Flexible(child: Text(status, textAlign: TextAlign.end)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
