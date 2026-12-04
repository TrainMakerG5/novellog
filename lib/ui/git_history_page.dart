import 'dart:io';

import 'package:flutter/material.dart';

import '../github/git_history.dart';

class GitHistoryPage extends StatefulWidget {
  const GitHistoryPage({super.key, required this.project});

  final Directory project;

  @override
  State<GitHistoryPage> createState() => _GitHistoryPageState();
}

class _GitHistoryPageState extends State<GitHistoryPage> {
  final _history = const GitHistory();
  GitAuthor _author = GitAuthor.local;
  GitReview? _review;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload({String? notice}) async {
    setState(() {
      _busy = true;
      _review = null;
      _error = notice;
    });
    try {
      final review = await _history.review(widget.project);
      if (mounted) setState(() => _review = review);
    } on GitHistoryException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commit(GitReview review) async {
    final input = await showDialog<({GitAuthor author, String message})>(
      context: context,
      builder: (_) => _CommitDialog(author: _author),
    );
    if (!mounted || input == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _history.commit(
        widget.project,
        review,
        input.author,
        input.message,
      );
      if (!mounted) return;
      _author = input.author;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('端末にコミットしました。')));
      await _reload();
    } on GitHistoryException catch (error) {
      if (!mounted) return;
      if (error.refresh) {
        await _reload(notice: error.message);
      } else {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final changes = review?.changes ?? const <GitChange>[];
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('変更とコミット'),
          actions: [
            IconButton(
              tooltip: '変更を再確認',
              onPressed: _busy ? null : _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (review != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(review.branch.replaceFirst('refs/heads/', '')),
              ),
            if (review != null && changes.isEmpty)
              const Expanded(child: Center(child: Text('コミットする変更はありません。'))),
            if (changes.isNotEmpty)
              Expanded(
                child: ListView.builder(
                  itemCount: changes.length,
                  itemBuilder: (context, index) {
                    final change = changes[index];
                    return ListTile(
                      title: Text(change.path),
                      subtitle: Text(switch (change.kind) {
                        GitChangeKind.added => '追加',
                        GitChangeKind.modified => '変更',
                        GitChangeKind.deleted => '削除',
                      }),
                    );
                  },
                ),
              ),
          ],
        ),
        bottomNavigationBar: review != null && changes.isNotEmpty
            ? SafeArea(
                minimum: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _busy ? null : () => _commit(review),
                  child: const Text('端末にコミット'),
                ),
              )
            : null,
      ),
    );
  }
}

class _CommitDialog extends StatefulWidget {
  const _CommitDialog({required this.author});

  final GitAuthor author;

  @override
  State<_CommitDialog> createState() => _CommitDialogState();
}

class _CommitDialogState extends State<_CommitDialog> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.author.name;
  late String _email = widget.author.email;
  late String _message = _timestamp(DateTime.now());

  static String _timestamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  void _submit() {
    final form = _form.currentState!;
    if (!form.validate()) return;
    form.save();
    Navigator.pop(context, (
      author: GitAuthor(_name, _email),
      message: _message,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('端末にコミット'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: _message,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'コミットメッセージ'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'メッセージを入力してください。' : null,
              onSaved: (value) => _message = value!.trim(),
            ),
            TextFormField(
              initialValue: _name,
              decoration: const InputDecoration(labelText: '著者名'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ||
                      RegExp(r'[<>\x00-\x1f]').hasMatch(value!)
                  ? '有効な著者名を入力してください。'
                  : null,
              onSaved: (value) => _name = value!.trim(),
            ),
            TextFormField(
              initialValue: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '著者メールアドレス'),
              validator: (value) =>
                  RegExp(
                    r'^[^\s<>@]+@[^\s<>@]+$',
                  ).hasMatch((value ?? '').trim())
                  ? null
                  : '有効なメールアドレスを入力してください。',
              onSaved: (value) => _email = value!.trim(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        FilledButton(onPressed: _submit, child: const Text('コミット')),
      ],
    );
  }
}
