import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../github/git_history.dart';
import '../github/git_sync.dart';
import '../github/github_connection.dart';
import '../local_library.dart';
import '../project/project_config.dart';

/// 作品のローカル変更確認・コミット・GitHub 同期およびコミット履歴・差分を表示する画面です。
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

class _GitHistoryPageState extends State<GitHistoryPage>
    with SingleTickerProviderStateMixin {
  final _history = const GitHistory();
  final _client = http.Client();
  late final GitHubConnection _connection = GitHubConnection(
    clientId: const String.fromEnvironment('NOVELLOG_GITHUB_CLIENT_ID').trim(),
    client: _client,
  );
  late final GitSyncCoordinator _coordinator =
      widget.syncCoordinator ?? GitSyncCoordinator(connection: _connection);

  late final TabController _tabController;
  late GitAuthor _author;
  GitReview? _review;
  GitSyncSummary? _syncSummary;
  String? _error;
  bool _busy = false;
  bool _syncing = false;

  List<GitCommitEntry>? _commits;
  String? _logError;
  bool _logBusy = false;

  bool get _canSync =>
      widget.syncCoordinator != null || _connection.isConfigured;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this)
      ..addListener(_handleTabChanged);
    final saved = widget.library.gitAuthor;
    _author = saved == null
        ? GitAuthor.local
        : GitAuthor(saved.name, saved.email);
    _reload();
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_handleTabChanged)
      ..dispose();
    _client.close();
    super.dispose();
  }

  void _handleTabChanged() {
    if (!mounted) return;
    setState(() {});
    if (_tabController.index == 1 && _commits == null && !_logBusy) {
      _loadLog();
    }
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

  Future<void> _loadLog() async {
    setState(() {
      _logBusy = true;
      _logError = null;
    });
    try {
      final commits = await _history.log(widget.project);
      if (mounted) setState(() => _commits = commits);
    } on GitHistoryException catch (error) {
      if (mounted) setState(() => _logError = error.message);
    } finally {
      if (mounted) setState(() => _logBusy = false);
    }
  }

  Future<void> _refreshActiveTab() async {
    if (_tabController.index == 1) {
      await _loadLog();
    } else {
      await _reload();
    }
  }

  String _defaultCommitMessage(GitReview review) {
    final now = DateTime.now();
    try {
      final config = ProjectConfig.loadSafe(widget.project);
      final formatted = config
          .formatCommitMessage(
            now: now,
            projectFolderName: p.basename(p.normalize(widget.project.path)),
            changedFileCount: review.changes.length,
            changedFiles: [for (final change in review.changes) change.path],
          )
          .trim();
      if (formatted.isNotEmpty) {
        return formatted;
      }
    } on Object {
      // 設定の読み込みや展開に失敗した場合は既定の日時形式へフォールバックします。
    }
    return const ProjectConfig().formatCommitMessage(now: now);
  }

  Future<bool> _commit(GitReview review) async {
    final input = await showDialog<({GitAuthor author, String message})>(
      context: context,
      builder: (_) => _CommitDialog(
        author: _author,
        initialMessage: _defaultCommitMessage(review),
      ),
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
      // 新しいコミットが作成されたため、次回履歴タブ表示時に再取得できるようにします。
      _commits = null;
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
      setState(() {
        _syncSummary = summary;
        _commits = null;
      });
      await _reload();
      if (mounted && _tabController.index == 1 && !_logBusy) {
        await _loadLog();
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _syncing = false;
        });
      }
    }
  }

  Future<void> _openWorkdirDiff(GitChange change) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GitDiffPage(
          project: widget.project,
          focusPath: change.path,
          history: _history,
        ),
      ),
    );
  }

  Future<void> _openCommitDiff(GitCommitEntry commit) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GitDiffPage(
          project: widget.project,
          commit: commit,
          history: _history,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final changes = review?.changes ?? const <GitChange>[];
    final isChangesTab = _tabController.index == 0;
    final anyBusy = _busy || _logBusy;

    return PopScope(
      canPop: !anyBusy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('変更とコミット'),
          actions: [
            IconButton(
              tooltip: '変更を再確認',
              onPressed: anyBusy ? null : _refreshActiveTab,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(text: '変更と同期'),
              Tab(text: 'コミット履歴'),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildChangesTab(context, review, changes),
            _buildHistoryTab(context),
          ],
        ),
        bottomNavigationBar: isChangesTab && review != null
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

  Widget _buildChangesTab(
    BuildContext context,
    GitReview? review,
    List<GitChange> changes,
  ) {
    return Column(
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
                  subtitle: Text(_changeKindLabel(change.kind)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : () => _openWorkdirDiff(change),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildHistoryTab(BuildContext context) {
    final commits = _commits;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_logBusy) const LinearProgressIndicator(),
        if (_logError case final error?)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _logBusy ? null : _loadLog,
                  child: const Text('再試行'),
                ),
              ],
            ),
          ),
        if (!_logBusy &&
            _logError == null &&
            commits != null &&
            commits.isEmpty)
          const Expanded(child: Center(child: Text('コミット履歴はありません。'))),
        if (commits != null && commits.isNotEmpty)
          Expanded(
            child: ListView.separated(
              itemCount: commits.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final commit = commits[index];
                final summaryText = commit.summary.trim().isEmpty
                    ? '（メッセージなし）'
                    : commit.summary;
                final shortOid = commit.oid.substring(
                  0,
                  math.min(7, commit.oid.length),
                );
                return ListTile(
                  title: Text(
                    summaryText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${commit.author} · ${_formatDateTime(commit.dateTime)} · $shortOid',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openCommitDiff(commit),
                );
              },
            ),
          ),
      ],
    );
  }

  static String _changeKindLabel(GitChangeKind kind) => switch (kind) {
    GitChangeKind.added => '追加',
    GitChangeKind.modified => '変更',
    GitChangeKind.deleted => '削除',
  };

  static String _formatDateTime(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }
}

/// コミットまたは作業ツリーの行単位差分を色分けして表示する画面です。
class GitDiffPage extends StatefulWidget {
  /// プロジェクト、任意のコミット、任意の強調表示対象パスを指定して生成します。
  const GitDiffPage({
    super.key,
    required this.project,
    this.commit,
    this.focusPath,
    this.history = const GitHistory(),
  });

  /// 対象プロジェクトディレクトリです。
  final Directory project;

  /// 表示対象のコミットです。null の場合は HEAD と作業ツリーの差分を表示します。
  final GitCommitEntry? commit;

  /// 変更一覧から特定のファイルをタップした場合の絞り込み対象パスです。
  final String? focusPath;

  /// 差分取得に使用する Git 履歴サービスです。
  final GitHistory history;

  @override
  State<GitDiffPage> createState() => _GitDiffPageState();
}

class _GitDiffPageState extends State<GitDiffPage> {
  GitDiffResult? _result;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.history.diff(
        widget.project,
        commitOid: widget.commit?.oid,
      );
      if (mounted) {
        setState(() => _result = result);
      }
    } on GitHistoryException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final commit = widget.commit;
    final titleText = commit != null
        ? (commit.summary.trim().isEmpty ? 'コミット差分' : commit.summary)
        : (widget.focusPath ?? '作業ツリーの差分');

    final result = _result;
    final files = result == null
        ? const <GitDiffFile>[]
        : (widget.focusPath == null
              ? result.files
              : result.files
                    .where((file) => file.path == widget.focusPath)
                    .toList());

    return Scaffold(
      appBar: AppBar(
        title: Text(titleText, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '再読み込み',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (commit != null) _CommitMetaHeader(commit: commit),
          if (result != null && result.truncated)
            Container(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                '差分が大きいため一部を省略して表示しています。',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onTertiaryContainer,
                ),
              ),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _load,
                    child: const Text('再試行'),
                  ),
                ],
              ),
            ),
          if (!_busy && _error == null && result != null && files.isEmpty)
            const Expanded(child: Center(child: Text('表示できる差分はありません。'))),
          if (files.isNotEmpty)
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: files.length,
                itemBuilder: (context, index) =>
                    _DiffFileCard(file: files[index]),
              ),
            ),
        ],
      ),
    );
  }
}

class _CommitMetaHeader extends StatelessWidget {
  const _CommitMetaHeader({required this.commit});

  final GitCommitEntry commit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shortOid = commit.oid.substring(0, math.min(12, commit.oid.length));
    final dt = commit.dateTime;
    String two(int v) => v.toString().padLeft(2, '0');
    final formatted =
        '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
    return Container(
      color: scheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(
        '${commit.author} · $formatted · $shortOid',
        style: TextStyle(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _DiffFileCard extends StatelessWidget {
  const _DiffFileCard({required this.file});

  final GitDiffFile file;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final kindLabel = switch (file.kind) {
      GitChangeKind.added => '追加',
      GitChangeKind.modified => '変更',
      GitChangeKind.deleted => '削除',
    };
    final badgeColor = switch (file.kind) {
      GitChangeKind.added =>
        isDark ? const Color(0xFF1F4E2D) : const Color(0xFFD9F2DF),
      GitChangeKind.deleted =>
        isDark ? const Color(0xFF5A2224) : const Color(0xFFFADAD9),
      GitChangeKind.modified => scheme.secondaryContainer,
    };
    final badgeTextColor = switch (file.kind) {
      GitChangeKind.added =>
        isDark ? const Color(0xFFB5E8C3) : const Color(0xFF164E27),
      GitChangeKind.deleted =>
        isDark ? const Color(0xFFF5B8B8) : const Color(0xFF6B1A1D),
      GitChangeKind.modified => scheme.onSecondaryContainer,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: scheme.surfaceContainerHigh,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    file.path,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    kindLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: badgeTextColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (file.isBinary)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('バイナリファイルのため差分を表示できません。'),
            )
          else if (file.lines.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('内容の変更はありません。'),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final line in file.lines) _DiffLineRow(line: line),
              ],
            ),
        ],
      ),
    );
  }
}

class _DiffLineRow extends StatelessWidget {
  const _DiffLineRow({required this.line});

  final GitDiffLine line;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final background = switch (line.kind) {
      GitDiffLineKind.added =>
        isDark ? const Color(0xFF163520) : const Color(0xFFE8F8EC),
      GitDiffLineKind.deleted =>
        isDark ? const Color(0xFF3E191B) : const Color(0xFFFDECEC),
      GitDiffLineKind.context => Colors.transparent,
    };
    final textColor = switch (line.kind) {
      GitDiffLineKind.added =>
        isDark ? const Color(0xFFA8E6BA) : const Color(0xFF14532D),
      GitDiffLineKind.deleted =>
        isDark ? const Color(0xFFF3B2B5) : const Color(0xFF7F1D1D),
      GitDiffLineKind.context => scheme.onSurface,
    };
    final prefix = switch (line.kind) {
      GitDiffLineKind.added => '+',
      GitDiffLineKind.deleted => '-',
      GitDiffLineKind.context => ' ',
    };
    final oldLabel = line.oldLineNumber?.toString().padLeft(4) ?? '    ';
    final newLabel = line.newLineNumber?.toString().padLeft(4) ?? '    ';

    return Container(
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$oldLabel $newLabel $prefix ',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: scheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: Text(
              line.content,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                color: textColor,
              ),
            ),
          ),
        ],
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
  const _CommitDialog({required this.author, required this.initialMessage});

  final GitAuthor author;
  final String initialMessage;

  @override
  State<_CommitDialog> createState() => _CommitDialogState();
}

class _CommitDialogState extends State<_CommitDialog> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.author.name;
  late String _email = widget.author.email;
  late String _message = widget.initialMessage;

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
