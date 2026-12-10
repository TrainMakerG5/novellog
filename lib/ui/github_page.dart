import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../github/git_cloner.dart';
import '../github/github_connection.dart';
import '../local_library.dart';
import 'dialogs.dart';

/// GitHub との連携状態の確認やリポジトリのクローンを行う画面です。
class GitHubPage extends StatefulWidget {
  const GitHubPage({
    super.key,
    required this.library,
    this.appSlug = const String.fromEnvironment(
      'NOVELLOG_GITHUB_APP_SLUG',
      defaultValue: 'novellog-android',
    ),
  });

  final LocalLibrary library;
  final String appSlug;

  @override
  State<GitHubPage> createState() => _GitHubPageState();
}

class _GitHubPageState extends State<GitHubPage> {
  final _client = http.Client();
  late final _connection = GitHubConnection(
    clientId: const String.fromEnvironment('NOVELLOG_GITHUB_CLIENT_ID').trim(),
    client: _client,
  );
  bool _loadingSession = true;
  bool _busy = false;
  bool _cloning = false;
  int _signInAttempt = 0;
  String? _login;
  String? _error;
  GitHubDeviceCode? _deviceCode;
  List<GitHubRepository>? _repositories;

  @override
  void initState() {
    super.initState();
    if (_connection.isConfigured) _loadSession();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<void> _loadSession() async {
    await _run(() async {
      final login = await _connection.connectedLogin();
      if (mounted) {
        setState(() {
          _login = login;
          _loadingSession = false;
        });
      }
    });
  }

  Future<void> _signIn() async {
    final attempt = ++_signInAttempt;
    bool cancelled() => !mounted || attempt != _signInAttempt;
    await _run(() async {
      final code = await _connection.startSignIn();
      if (cancelled()) return;
      setState(() => _deviceCode = code);
      final login = await _connection.finishSignIn(
        code,
        cancelled: cancelled,
        onAuthorized: () {
          if (!cancelled()) {
            setState(() => _deviceCode = null);
          }
        },
      );
      if (!cancelled()) setState(() => _login = login);
    }, stillCurrent: () => !cancelled());
    if (!cancelled()) setState(() => _deviceCode = null);
  }

  void _cancelSignIn() {
    setState(() {
      _signInAttempt++;
      _deviceCode = null;
      _busy = false;
      _error = null;
    });
  }

  Future<void> _openGitHub() async {
    try {
      final opened = await launchUrl(
        GitHubConnection.devicePage,
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } on PlatformException {
      // ブラウザーが利用できない場合は、同じ認証ページを手動で開けます。
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ブラウザーで github.com/login/device を開いてください。'),
        ),
      );
    }
  }

  Uri? get _installPage => GitHubConnection.installationPage(widget.appSlug);

  Future<void> _openInstallPage() async {
    final uri = _installPage;
    if (uri == null) return;
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (opened) return;
    } on PlatformException {
      // ブラウザーが利用できない場合は手動で開く URL を案内します。
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ブラウザーで ${uri.host}${uri.path} を開いてください。')),
      );
    }
  }

  Future<void> _loadRepositories() => _run(() async {
    final repositories = await _connection.repositories();
    if (mounted) setState(() => _repositories = repositories);
  });

  Future<void> _disconnect() => _run(() async {
    await _connection.disconnect();
    if (mounted) {
      setState(() {
        _loadingSession = false;
        _login = null;
        _repositories = null;
      });
    }
  });

  Future<void> _importRepository(GitHubRepository repository) => _run(() async {
    final branches = await _connection.branches(repository);
    if (!mounted) return;
    if (branches.isEmpty) {
      throw const GitHubException('クローンできるブランチがありません。');
    }
    final branch = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('ブランチを選択'),
        children: [
          for (final branch in branches)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, branch),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  branch == repository.defaultBranch ? '$branch（既定）' : branch,
                ),
              ),
            ),
        ],
      ),
    );
    if (branch == null || !mounted) return;
    final name = await askName(
      context,
      'クローン先のプロジェクト名',
      'プロジェクト名',
      initial: repository.fullName.split('/').last,
      validator: widget.library.validateEntryName,
    );
    if (name == null || !mounted) return;

    setState(() => _cloning = true);
    try {
      final project = await widget.library.importProject(
        name,
        (checkout) => _connection.clone(
          repository,
          branch,
          checkout,
          const AndroidGitCloner(),
        ),
      );
      if (mounted) Navigator.of(context).pop(project);
    } finally {
      if (mounted) setState(() => _cloning = false);
    }
  });

  Future<void> _run(
    Future<void> Function() operation, {
    bool Function()? stillCurrent,
  }) async {
    if (_busy) return;
    bool current() => mounted && (stillCurrent?.call() ?? true);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } on GitHubException catch (error) {
      if (current()) setState(() => _error = error.message);
    } on GitCloneException catch (error) {
      if (current()) setState(() => _error = error.message);
    } on LibraryException catch (error) {
      if (current()) setState(() => _error = error.message);
    } on FileSystemException {
      if (current()) setState(() => _error = 'クローン先のフォルダに保存できませんでした。');
    } on PlatformException {
      if (current()) setState(() => _error = '端末の安全なストレージを利用できませんでした。');
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _deviceCode;
    final repositories = _repositories;
    final tokens = NovellogTokens.of(context);
    return PopScope<Directory>(
      canPop: !_cloning,
      child: Scaffold(
        appBar: AppBar(title: const Text('GitHub 連携')),
        body: ListView(
          padding: EdgeInsets.all(tokens.spacing.lg),
          children: [
            if (!_connection.isConfigured)
              const NovellogSectionCard(
                child: Text('このビルドでは GitHub App のクライアント ID が設定されていません。'),
              )
            else if (_loadingSession)
              NovellogSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : _loadSession,
                      child: const Text('連携情報を読み込む'),
                    ),
                    if (_error != null)
                      TextButton(
                        onPressed: _busy ? null : _disconnect,
                        child: const Text('この端末の連携情報を削除'),
                      ),
                  ],
                ),
              )
            else if (code != null)
              NovellogSectionCard(
                title: 'デバイス認証',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('ブラウザーで GitHub を開き、次のコードを入力してください。'),
                    SizedBox(height: tokens.spacing.md),
                    Container(
                      padding: EdgeInsets.symmetric(
                        vertical: tokens.spacing.md,
                        horizontal: tokens.spacing.lg,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.subtleSurface,
                        borderRadius: tokens.radius.mediumBorderRadius,
                        border: Border.all(
                          color: tokens.hairlineBorder,
                          width: 1,
                        ),
                      ),
                      child: SelectableText(
                        code.userCode,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                    SizedBox(height: tokens.spacing.md),
                    FilledButton(
                      onPressed: _openGitHub,
                      child: const Text('GitHub を開く'),
                    ),
                    SizedBox(height: tokens.spacing.xs),
                    TextButton(
                      onPressed: _cancelSignIn,
                      child: const Text('キャンセル'),
                    ),
                  ],
                ),
              )
            else if (_login != null)
              NovellogSectionCard(
                trailing: const NovellogStatusBadge(
                  label: '連携済み',
                  kind: NovellogStatusKind.saved,
                  compact: true,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.account_circle_outlined),
                      title: Text('@$_login'),
                      subtitle: const Text('この端末の連携アカウント'),
                    ),
                    SizedBox(height: tokens.spacing.sm),
                    FilledButton(
                      onPressed: _busy ? null : _loadRepositories,
                      child: Text(repositories == null ? 'リポジトリを表示' : '一覧を更新'),
                    ),
                    if (_installPage != null) ...[
                      SizedBox(height: tokens.spacing.sm),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _openInstallPage,
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('GitHub で許可するリポジトリを設定'),
                      ),
                    ],
                    SizedBox(height: tokens.spacing.xs),
                    TextButton(
                      onPressed: _busy ? null : _disconnect,
                      child: const Text('この端末の連携情報を削除'),
                    ),
                  ],
                ),
              )
            else
              NovellogSectionCard(
                child: FilledButton(
                  onPressed: _busy ? null : _signIn,
                  child: const Text('GitHub アカウントと連携'),
                ),
              ),
            if (_cloning)
              Padding(
                padding: EdgeInsets.only(top: tokens.spacing.md),
                child: const NovellogSectionCard(
                  child: Text('リポジトリをクローンしています。'),
                ),
              ),
            if (_busy)
              Padding(
                padding: EdgeInsets.symmetric(vertical: tokens.spacing.md),
                child: const LinearProgressIndicator(),
              ),
            if (_error case final error?)
              Padding(
                padding: EdgeInsets.symmetric(vertical: tokens.spacing.md),
                child: NovellogErrorBanner(message: error),
              ),
            if (repositories != null && repositories.isEmpty)
              Padding(
                padding: EdgeInsets.only(top: tokens.spacing.md),
                child: NovellogEmptyState(
                  icon: Icons.folder_off_outlined,
                  title: '表示できるリポジトリがありません',
                  message: _installPage != null
                      ? '表示できるリポジトリがありません。「GitHub で許可するリポジトリを設定」から小説用リポジトリを許可したあと、「一覧を更新」を押してください。'
                      : '表示できるリポジトリがありません。GitHub App のインストール先とアクセス権を確認してください。',
                ),
              ),
            if (repositories != null && repositories.isNotEmpty) ...[
              SizedBox(height: tokens.spacing.lg),
              for (final repository in repositories)
                Padding(
                  padding: EdgeInsets.only(bottom: tokens.spacing.sm),
                  child: NovellogSectionCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(
                        repository.isPrivate
                            ? Icons.lock_outline
                            : Icons.public,
                      ),
                      title: Text(repository.fullName),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy ? null : () => _importRepository(repository),
                      subtitle: Text(
                        [
                          repository.isPrivate ? '非公開' : '公開',
                          if (repository.defaultBranch case final branch?)
                            branch,
                        ].join(' · '),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
