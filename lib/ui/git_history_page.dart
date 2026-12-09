import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../github/git_history.dart';
import '../github/git_sync.dart';
import '../github/git_transfer_size.dart';
import '../github/github_connection.dart';
import '../local_library.dart';
import '../project/project_config.dart';

/// 作品のローカル変更確認・コミット・GitHub 同期およびコミット履歴・差分を表示する画面です。
class GitHistoryPage extends StatefulWidget {
  /// ライブラリ、対象プロジェクト、任意の同期コーディネーターやコールバックを指定して生成します。
  const GitHistoryPage({
    super.key,
    required this.library,
    required this.project,
    this.syncCoordinator,
    this.onFastForwardCompleted,
  });

  /// 設定や著者情報を保持するローカルライブラリです。
  final LocalLibrary library;

  /// 対象となる作品のプロジェクトディレクトリです。
  final Directory project;

  /// テストや外部注入用の同期コーディネーターです。
  final GitSyncCoordinator? syncCoordinator;

  /// fast-forward 同期によってローカル作業ツリーが更新された際に呼ばれるコールバックです。
  final VoidCallback? onFastForwardCompleted;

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
  GitChangeSizeSummary _changeSizeSummary = GitChangeSizeSummary.empty;
  GitSyncSummary? _syncSummary;
  int _lastCommittedBytes = 0;
  int _lastSyncedTransferBytes = 0;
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
      _changeSizeSummary = GitChangeSizeSummary.empty;
      _error = notice;
    });
    try {
      final review = await _history.review(widget.project);
      final sizeSummary = GitTransferSizeCalculator.measureChanges(
        widget.project,
        review.changes,
      );
      if (mounted) {
        setState(() {
          _review = review;
          _changeSizeSummary = sizeSummary;
        });
      }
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
    final committedBytes = GitTransferSizeCalculator.measureChanges(
      widget.project,
      review.changes,
    ).totalBytes;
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
      _lastCommittedBytes = committedBytes;
      _lastSyncedTransferBytes = 0;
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
    var pendingChangeBytes = 0;
    if (review.changes.isNotEmpty) {
      pendingChangeBytes = GitTransferSizeCalculator.measureChanges(
        widget.project,
        review.changes,
      ).totalBytes;
      final committed = await _commit(review);
      if (!committed || !mounted) return;
    }

    final currentReview = _review ?? review;
    final beforeSyncSnapshot =
        GitTransferSizeCalculator.captureWorktreeSnapshot(widget.project);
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
      final afterSyncSnapshot =
          GitTransferSizeCalculator.captureWorktreeSnapshot(widget.project);
      final fastForwardBytes =
          GitTransferSizeCalculator.measureSnapshotUpdateBytes(
            beforeSyncSnapshot,
            afterSyncSnapshot,
          );
      final didFastForward =
          summary.status == GitSyncStatus.synced &&
          (fastForwardBytes > 0 || summary.message.contains('取り込み'));

      var transferBytes = 0;
      if (summary.status == GitSyncStatus.synced) {
        if (fastForwardBytes > 0) {
          transferBytes = fastForwardBytes;
        } else if (pendingChangeBytes > 0) {
          transferBytes = pendingChangeBytes;
        } else if (_lastCommittedBytes > 0) {
          transferBytes = _lastCommittedBytes;
        }
        _lastCommittedBytes = 0;
      }

      setState(() {
        _syncSummary = summary;
        _lastSyncedTransferBytes = transferBytes;
        _commits = null;
      });
      if (didFastForward) {
        widget.onFastForwardCompleted?.call();
      }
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
    final tokens = NovellogTokens.of(context);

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
            _buildChangesTab(context, review, changes, tokens),
            _buildHistoryTab(context, tokens),
          ],
        ),
        bottomNavigationBar: isChangesTab && review != null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: tokens.hairlineBorder, width: 1),
                  ),
                ),
                child: SafeArea(
                  minimum: EdgeInsets.all(tokens.spacing.lg),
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
                        if (changes.isNotEmpty)
                          SizedBox(height: tokens.spacing.sm),
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _syncWithGitHub(review),
                          child: const Text('GitHub と同期'),
                        ),
                      ],
                    ],
                  ),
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
    NovellogTokens tokens,
  ) {
    final theme = Theme.of(context);
    return CustomScrollView(
      slivers: [
        if (_busy) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.lg,
              tokens.spacing.md,
              tokens.spacing.lg,
              tokens.spacing.sm,
            ),
            child: _ThreeStageStatusCard(
              review: review,
              changeCount: changes.length,
              pendingBytes: _changeSizeSummary.totalBytes,
              syncing: _syncing,
              summary: _syncSummary,
              syncedTransferBytes: _lastSyncedTransferBytes,
              canSync: _canSync,
            ),
          ),
        ),
        if (_error case final error?)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.spacing.lg,
                0,
                tokens.spacing.lg,
                tokens.spacing.sm,
              ),
              child: NovellogErrorBanner(message: error),
            ),
          ),
        if (review != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.spacing.lg,
                tokens.spacing.xs,
                tokens.spacing.lg,
                tokens.spacing.xs,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.call_split_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  SizedBox(width: tokens.spacing.xs),
                  Expanded(
                    child: Text(
                      review.branch.replaceFirst('refs/heads/', ''),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (review != null && changes.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.all(tokens.spacing.xl),
              child: const NovellogEmptyState(
                icon: Icons.check_circle_outline,
                title: 'コミットする変更はありません。',
              ),
            ),
          ),
        if (changes.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.lg,
              tokens.spacing.xs,
              tokens.spacing.lg,
              tokens.spacing.lg,
            ),
            sliver: SliverList.separated(
              itemCount: changes.length,
              separatorBuilder: (_, _) => SizedBox(height: tokens.spacing.xs),
              itemBuilder: (context, index) {
                final change = changes[index];
                final fileBytes = change.kind == GitChangeKind.deleted
                    ? null
                    : _changeSizeSummary.fileSizes[change.path];
                final subtitleText = fileBytes != null
                    ? '${_changeKindLabel(change.kind)} · ${GitTransferSizeCalculator.formatBytes(fileBytes)}'
                    : _changeKindLabel(change.kind);
                return NovellogSectionCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(change.path),
                    subtitle: Text(subtitleText),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : () => _openWorkdirDiff(change),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildHistoryTab(BuildContext context, NovellogTokens tokens) {
    final commits = _commits;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_logBusy) const LinearProgressIndicator(),
        if (_logError case final error?)
          Padding(
            padding: EdgeInsets.all(tokens.spacing.lg),
            child: NovellogErrorBanner(
              message: error,
              actionLabel: '再試行',
              onAction: _logBusy ? null : _loadLog,
            ),
          ),
        if (!_logBusy &&
            _logError == null &&
            commits != null &&
            commits.isEmpty)
          const Expanded(
            child: NovellogEmptyState(
              icon: Icons.history_outlined,
              title: 'コミット履歴はありません。',
            ),
          ),
        if (commits != null && commits.isNotEmpty)
          Expanded(
            child: ListView.separated(
              itemCount: commits.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: tokens.hairlineBorder),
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

class _ThreeStageStatusCard extends StatelessWidget {
  const _ThreeStageStatusCard({
    required this.review,
    required this.changeCount,
    required this.pendingBytes,
    required this.syncing,
    required this.summary,
    required this.syncedTransferBytes,
    required this.canSync,
  });

  final GitReview? review;
  final int changeCount;
  final int pendingBytes;
  final bool syncing;
  final GitSyncSummary? summary;
  final int syncedTransferBytes;
  final bool canSync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final status = syncing
        ? GitSyncStatus.syncing
        : (summary?.status ?? GitSyncStatus.unsynced);
    final syncLabel = switch (status) {
      GitSyncStatus.unsynced => '未同期',
      GitSyncStatus.offline => 'オフライン',
      GitSyncStatus.syncing => '同期中',
      GitSyncStatus.conflict => '競合',
      GitSyncStatus.error => 'エラー',
      GitSyncStatus.synced => '同期済み',
    };
    final syncColor = switch (status) {
      GitSyncStatus.conflict || GitSyncStatus.error => tokens.status.conflict,
      GitSyncStatus.synced => tokens.status.saved,
      GitSyncStatus.syncing => tokens.status.editing,
      _ => tokens.status.unsynced,
    };

    final ahead = summary?.ahead ?? 0;
    final behind = summary?.behind ?? 0;
    final hasCounts = !syncing && (ahead > 0 || behind > 0);
    final detail = !canSync
        ? 'GitHub 同期の設定がこのビルドに含まれていません。端末内での編集とコミットは利用できます。'
        : syncing
        ? 'GitHub と同期しています。'
        : summary?.message;

    final pendingColor = changeCount > 0
        ? tokens.status.unsynced
        : tokens.status.saved;

    return NovellogSectionCard(
      title: '保存と同期の状態',
      padding: EdgeInsets.all(tokens.spacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusRow(dotColor: tokens.status.saved, text: '端末に自動保存済み'),
          SizedBox(height: tokens.spacing.xs + 2),
          if (review == null)
            _StatusRow(
              dotColor: theme.colorScheme.onSurfaceVariant,
              text: '未記録の変更を確認中…',
            )
          else ...[
            _StatusRow(dotColor: pendingColor, text: '未記録の変更: $changeCount 件'),
            if (changeCount > 0) ...[
              SizedBox(height: tokens.spacing.xs),
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Text(
                  '更新ファイル容量: ${GitTransferSizeCalculator.formatBytes(pendingBytes)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
          SizedBox(height: tokens.spacing.xs + 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: syncColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              SizedBox(width: tokens.spacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: tokens.spacing.md,
                      runSpacing: tokens.spacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '同期状態: $syncLabel',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color:
                                status == GitSyncStatus.conflict ||
                                    status == GitSyncStatus.error
                                ? syncColor
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                        if (hasCounts)
                          Text(
                            '先行 $ahead 件 / 遅延 $behind 件',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    if (detail != null) ...[
                      SizedBox(height: tokens.spacing.xs),
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (!syncing &&
                        status == GitSyncStatus.synced &&
                        syncedTransferBytes > 0) ...[
                      SizedBox(height: tokens.spacing.xs),
                      Text(
                        '更新ファイル容量: ${GitTransferSizeCalculator.formatBytes(syncedTransferBytes)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.status.saved,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (!syncing && status == GitSyncStatus.conflict) ...[
                      SizedBox(height: tokens.spacing.xs),
                      Text(
                        '競合を解消するため自動同期を停止しました。PC や GitHub 上で変更を統合してから再同期してください。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.status.conflict,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.dotColor, required this.text});

  final Color dotColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NovellogTokens.of(context);
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        SizedBox(width: tokens.spacing.sm),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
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
    final tokens = NovellogTokens.of(context);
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
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacing.lg,
                vertical: tokens.spacing.sm,
              ),
              child: Text(
                '差分が大きいため一部を省略して表示しています。',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onTertiaryContainer,
                ),
              ),
            ),
          if (_error case final error?)
            Padding(
              padding: EdgeInsets.all(tokens.spacing.lg),
              child: NovellogErrorBanner(
                message: error,
                actionLabel: '再試行',
                onAction: _busy ? null : _load,
              ),
            ),
          if (!_busy && _error == null && result != null && files.isEmpty)
            const Expanded(
              child: NovellogEmptyState(
                icon: Icons.difference_outlined,
                title: '表示できる差分はありません。',
              ),
            ),
          if (files.isNotEmpty)
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.all(tokens.spacing.md),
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
    final tokens = NovellogTokens.of(context);
    final shortOid = commit.oid.substring(0, math.min(12, commit.oid.length));
    final dt = commit.dateTime;
    String two(int v) => v.toString().padLeft(2, '0');
    final formatted =
        '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
    return Container(
      decoration: BoxDecoration(
        color: tokens.subtleSurface,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.lg,
        vertical: tokens.spacing.sm,
      ),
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
    final tokens = NovellogTokens.of(context);
    final kindLabel = switch (file.kind) {
      GitChangeKind.added => '追加',
      GitChangeKind.modified => '変更',
      GitChangeKind.deleted => '削除',
    };
    final badgeColor = switch (file.kind) {
      GitChangeKind.added => tokens.diff.addedBackground,
      GitChangeKind.deleted => tokens.diff.deletedBackground,
      GitChangeKind.modified => scheme.secondaryContainer,
    };
    final badgeTextColor = switch (file.kind) {
      GitChangeKind.added => tokens.diff.addedForeground,
      GitChangeKind.deleted => tokens.diff.deletedForeground,
      GitChangeKind.modified => scheme.onSecondaryContainer,
    };

    return Padding(
      padding: EdgeInsets.only(bottom: tokens.spacing.md),
      child: NovellogSectionCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                color: tokens.subtleSurface,
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
                ),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacing.md,
                vertical: tokens.spacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      file.path,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  SizedBox(width: tokens.spacing.sm),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.spacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: tokens.radius.smallBorderRadius,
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
              Padding(
                padding: EdgeInsets.all(tokens.spacing.md),
                child: const Text('バイナリファイルのため差分を表示できません。'),
              )
            else if (file.lines.isEmpty)
              Padding(
                padding: EdgeInsets.all(tokens.spacing.md),
                child: const Text('内容の変更はありません。'),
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
      ),
    );
  }
}

class _DiffLineRow extends StatelessWidget {
  const _DiffLineRow({required this.line});

  final GitDiffLine line;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NovellogTokens.of(context);
    final background = switch (line.kind) {
      GitDiffLineKind.added => tokens.diff.addedBackground,
      GitDiffLineKind.deleted => tokens.diff.deletedBackground,
      GitDiffLineKind.context => Colors.transparent,
    };
    final textColor = switch (line.kind) {
      GitDiffLineKind.added => tokens.diff.addedForeground,
      GitDiffLineKind.deleted => tokens.diff.deletedForeground,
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
      padding: EdgeInsets.symmetric(horizontal: tokens.spacing.sm, vertical: 2),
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
    final tokens = NovellogTokens.of(context);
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
            SizedBox(height: tokens.spacing.md),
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
            SizedBox(height: tokens.spacing.md),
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
