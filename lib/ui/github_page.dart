import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../github/github_connection.dart';

class GitHubPage extends StatefulWidget {
  const GitHubPage({super.key});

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
        onAuthorized: () => setState(() => _deviceCode = null),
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

  Future<void> _loadRepositories() => _run(() async {
    final repositories = await _connection.repositories();
    if (mounted) setState(() => _repositories = repositories);
  });

  Future<void> _disconnect() => _run(() async {
    await _connection.disconnect();
    if (mounted) {
      setState(() {
        _login = null;
        _repositories = null;
      });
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
    return Scaffold(
      appBar: AppBar(title: const Text('GitHub 連携')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (!_connection.isConfigured)
            const Text('このビルドでは GitHub App のクライアント ID が設定されていません。')
          else if (_loadingSession)
            TextButton(
              onPressed: _busy ? null : _loadSession,
              child: const Text('連携情報を読み込む'),
            )
          else if (code != null) ...[
            const Text('ブラウザーで GitHub を開き、次のコードを入力してください。'),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: SelectableText(
                code.userCode,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            FilledButton(
              onPressed: _openGitHub,
              child: const Text('GitHub を開く'),
            ),
            TextButton(onPressed: _cancelSignIn, child: const Text('キャンセル')),
          ] else if (_login != null) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_circle_outlined),
              title: Text('@$_login'),
              subtitle: const Text('この端末の連携アカウント'),
            ),
            FilledButton(
              onPressed: _busy ? null : _loadRepositories,
              child: Text(repositories == null ? 'リポジトリを表示' : '一覧を更新'),
            ),
            TextButton(
              onPressed: _busy ? null : _disconnect,
              child: const Text('この端末の連携情報を削除'),
            ),
          ] else
            FilledButton(
              onPressed: _busy ? null : _signIn,
              child: const Text('GitHub アカウントと連携'),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: LinearProgressIndicator(),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (repositories != null && repositories.isEmpty)
            const Text('表示できるリポジトリがありません。GitHub App のインストール先とアクセス権を確認してください。'),
          if (repositories != null)
            for (final repository in repositories)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  repository.isPrivate ? Icons.lock_outline : Icons.public,
                ),
                title: Text(repository.fullName),
                subtitle: Text(
                  [
                    repository.isPrivate ? '非公開' : '公開',
                    if (repository.defaultBranch case final branch?) branch,
                  ].join(' · '),
                ),
              ),
        ],
      ),
    );
  }
}
