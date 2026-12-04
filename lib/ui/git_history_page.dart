import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import '../github/git_history.dart';
import '../github/git_sync.dart';
import '../github/github_connection.dart';
import '../local_library.dart';

/// 作品のローカル変更の確認・コミットおよび GitHub との同期を行う画面です。
class GitHistoryPage extends StatefulWidget {
  /// ライブラリ、対象プロジェクト、任意の同期コーディネーターを指定して生成します。
  const GitHistoryPage({
    super.key,
    required this.library,
    required this.project,
    this.syncCoordinator,
  });

  /// 設定や著者情報を保持するローカルライブラリです。
  final LocalLibrary library;

  /// 対象となる作品のプロジェクトディレクトリです。
  final Directory project;

  /// テストや外部注入用の同期コーディネーターです。
  final GitSyncCoordinator? syncCoordinator;

  @override
  State<GitHistoryPage> createState() => _GitHistoryPageState();
}

class _GitHistoryPageState extends State<GitHistoryPage> {
  final _history = const GitHistory();
  final _client = http.Client();
  late final GitHubConnection _connection = GitHubConnection(
    clientId: const String.fromEnvironment('NOVELLOG_GITHUB_CLIENT_ID').trim(),
    client: _client,
  );
  late final GitSyncCoordinator _coordinator =
      widget.syncCoordinator ?? GitSyncCoordinator(connection: _connection);

  late GitAuthor _author;
  GitReview? _review;
  GitSyncSummary? _syncSummary;
  String? _error;
  bool _busy = false;
  bool _syncing = false;

  bool get _canSync =>
      widget.syncCoordinator != null || _connection.isConfigured;

  @override
  void initState() {
    super.initState();
    final saved = widget.library.gitAuthor;
    _author = saved == null
        ? GitAuthor.local
        : GitAuthor(saved.name, saved.email);
    _reload();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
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

  Future<bool> _commit(GitReview review) async {
    final input = await showDialog<({GitAuthor author, String message})>(
      context: context,
      builder: (_) => _CommitDialog(author: _author),
    );
    if (!mounted || input == null) return false;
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
      if (!mounted) return false;
      _author = input.author;
      widget.library.setGitAuthor(
        name: input.author.name,
        email: input.author.email,
      );
      _syncSummary = null;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('端末にコミットしました。')));
      await _reload();
      return true;
    } on GitHistoryException catch (error) {
      if (!mounted) return false;
      if (error.refresh) {
        await _reload(notice: error.message);
      } else {
        setState(() => _error = error.message);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncWithGitHub(GitReview review) async {
    if (review.changes.isNotEmpty) {
      final committed = await _commit(review);
      if (!committed || !mounted) return;
    }

    final currentReview = _review ?? review;
    setState(() {
      _busy = true;
      _syncing = true;
      _error = null;
    });
    try {
      final summary = await _coordinator.sync(
        widget.project,
        branch: currentReview.branch,
      );
      if (!mounted) return;
      setState(() => _syncSummary = summary);
      await _reload();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _syncing = false;
        });
      }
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
            _SyncStatusBanner(
              syncing: _syncing,
              summary: _syncSummary,
              canSync: _canSync,
            ),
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
        bottomNavigationBar: review != null
            ? SafeArea(
                minimum: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (changes.isNotEmpty)
                      FilledButton(
                        onPressed: _busy ? null : () => _commit(review),
                        child: const Text('端末にコミット'),
                      ),
                    if (_canSync) ...[
                      if (changes.isNotEmpty) const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _syncWithGitHub(review),
                        child: const Text('GitHub と同期'),
                      ),
                    ],
                  ],
                ),
              )
            : null,
      ),
    );
  }
}

class _SyncStatusBanner extends StatelessWidget {
  const _SyncStatusBanner({
    required this.syncing,
    required this.summary,
    required this.canSync,
  });

  final bool syncing;
  final GitSyncSummary? summary;
  final bool canSync;

  @override
  Widget build(BuildContext context) {
    final status = syncing
        ? GitSyncStatus.syncing
        : (summary?.status ?? GitSyncStatus.unsynced);
    final label = switch (status) {
      GitSyncStatus.unsynced => '未同期',
      GitSyncStatus.offline => 'オフライン',
      GitSyncStatus.syncing => '同期中',
      GitSyncStatus.conflict => '競合',
      GitSyncStatus.error => 'エラー',
      GitSyncStatus.synced => '同期済み',
    };
    final scheme = Theme.of(context).colorScheme;
    final background = switch (status) {
      GitSyncStatus.conflict || GitSyncStatus.error => scheme.errorContainer,
      GitSyncStatus.synced => scheme.primaryContainer,
      _ => scheme.surfaceContainerHighest,
    };
    final foreground = switch (status) {
      GitSyncStatus.conflict || GitSyncStatus.error => scheme.onErrorContainer,
      GitSyncStatus.synced => scheme.onPrimaryContainer,
      _ => scheme.onSurface,
    };

    final ahead = summary?.ahead ?? 0;
    final behind = summary?.behind ?? 0;
    final hasCounts = !syncing && (ahead > 0 || behind > 0);
    final detail = !canSync
        ? 'GitHub 同期の設定がこのビルドに含まれていません。端末内での編集とコミットは利用できます。'
        : syncing
        ? 'GitHub と同期しています。'
        : summary?.message;

    return Container(
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '同期状態: $label',
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (hasCounts) ...[
                const SizedBox(width: 12),
                Text(
                  '先行 $ahead 件 / 遅延 $behind 件',
                  style: TextStyle(color: foreground),
                ),
              ],
            ],
          ),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(detail, style: TextStyle(color: foreground)),
          ],
          if (!syncing && status == GitSyncStatus.conflict) ...[
            const SizedBox(height: 4),
            Text(
              '競合を解消するため自動同期を停止しました。PC や GitHub 上で変更を統合してから再同期してください。',
              style: TextStyle(color: foreground),
            ),
          ],
        ],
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
              validator: (value) {
                final trimmed = (value ?? '').trim();
                if (RegExp(r'[\x00-\x1f]').hasMatch(trimmed) ||
                    !RegExp(r'^[^\s<>@]+@[^\s<>@]+$').hasMatch(trimmed)) {
                  return '有効なメールアドレスを入力してください。';
                }
                return null;
              },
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
