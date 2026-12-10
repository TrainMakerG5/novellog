import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'git_cloner.dart';

/// GitHub との通信や認証処理で発生する例外を表します。
class GitHubException implements Exception {
  /// 指定されたメッセージで例外を生成します。
  const GitHubException(this.message);

  /// ユーザーへ表示するエラーメッセージです。
  final String message;
}

/// GitHub デバイスフロー認証で発行されたコード情報を保持します。
class GitHubDeviceCode {
  const GitHubDeviceCode._(
    this.userCode,
    this._code,
    this._expires,
    this._interval,
  );

  /// ユーザーが GitHub の認証画面へ入力するコードです。
  final String userCode;
  final String _code;
  final DateTime _expires;
  final Duration _interval;
}

/// 連携済みの GitHub リポジトリ情報を保持します。
class GitHubRepository {
  /// リポジトリの完全名、公開設定、既定ブランチを指定して生成します。
  const GitHubRepository({
    required this.fullName,
    required this.isPrivate,
    required this.defaultBranch,
  });

  /// `owner/name` 形式のリポジトリ名です。
  final String fullName;

  /// プライベートリポジトリかどうかを示します。
  final bool isPrivate;

  /// リポジトリの既定ブランチ名です。
  final String? defaultBranch;
}

/// GitHub への認証、リポジトリ取得、クローン、トークン提供を管理します。
class GitHubConnection {
  /// クライアント ID と HTTP クライアントなどを指定して接続管理を生成します。
  GitHubConnection({
    required this.clientId,
    required http.Client client,
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
  }) : _client = client,
       _storage = storage,
       _now = now ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed;

  /// GitHub デバイスフローの認証ページ URL です。
  static final devicePage = Uri.https('github.com', '/login/device');
  static final _appSlugPattern = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$',
  );

  /// 指定された GitHub App のスラッグからインストール設定ページの URL を生成します。
  ///
  /// スラッグが空または不正な文字を含む場合は `null` を返します。
  static Uri? installationPage(String slug) {
    final trimmed = slug.trim();
    if (!_appSlugPattern.hasMatch(trimmed)) return null;
    return Uri.https('github.com', '/apps/$trimmed/installations/new');
  }

  static const _grant = 'urn:ietf:params:oauth:grant-type:device_code';
  static const _pageSize = 100;

  /// GitHub App の OAuth クライアント ID です。
  final String clientId;
  final http.Client _client;
  final FlutterSecureStorage _storage;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;
  Future<_Session>? _refreshingSession;
  int _sessionGeneration = 0;

  /// クライアント ID が設定されているかどうかを返します。
  bool get isConfigured => clientId.isNotEmpty;
  String get _key => 'novellog.github.session.$clientId';

  /// 現在連携中の GitHub ログイン名を返します。未連携の場合は `null` です。
  Future<String?> connectedLogin() async => (await _load())?.login;

  /// 保存されている GitHub 連携セッションを削除します。
  Future<void> disconnect() async {
    _sessionGeneration++;
    _refreshingSession = null;
    try {
      await _storage.delete(key: _key);
    } on PlatformException {
      throw const GitHubException('端末の認証情報を削除できませんでした。');
    } on MissingPluginException {
      throw const GitHubException('この環境では認証情報の削除を利用できません。');
    }
  }

  /// デバイスフローによるサインインを開始し、認証コード情報を返します。
  Future<GitHubDeviceCode> startSignIn() async {
    final data = await _oauth('/login/device/code', {
      'client_id': clientId,
      'scope': 'offline_access',
    });
    final expires = _seconds(data, 'expires_in');
    final interval = _seconds(data, 'interval');
    if (expires == null || interval == null) throw _invalidResponse;
    return GitHubDeviceCode._(
      _requiredString(data, 'user_code'),
      _requiredString(data, 'device_code'),
      _now().add(expires),
      interval,
    );
  }

  /// デバイス認証の完了を待機し、成功時はログイン名を返します。
  Future<String?> finishSignIn(
    GitHubDeviceCode code, {
    required bool Function() cancelled,
    void Function()? onAuthorized,
  }) async {
    var interval = code._interval;
    while (!cancelled()) {
      final timeLeft = code._expires.difference(_now());
      if (timeLeft <= Duration.zero) break;
      await _delay(interval < timeLeft ? interval : timeLeft);
      if (cancelled()) return null;
      if (!_now().isBefore(code._expires)) break;
      final data = await _oauth('/login/oauth/access_token', {
        'client_id': clientId,
        'device_code': code._code,
        'grant_type': _grant,
      });
      if (cancelled()) return null;
      switch (data['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          final minimum = _seconds(data, 'interval') ?? Duration.zero;
          interval += const Duration(seconds: 5);
          if (minimum > interval) interval = minimum;
          continue;
        case 'expired_token':
          throw _expiredCode;
        case 'access_denied':
          throw const GitHubException('GitHub で連携がキャンセルされました。');
        case null:
          final token = _requiredString(data, 'access_token');
          final user = await _api('/user', token);
          if (cancelled()) return null;
          final session = _sessionFromToken(
            data,
            _requiredString(user, 'login'),
          );
          _sessionGeneration++;
          _refreshingSession = null;
          onAuthorized?.call();
          await _save(session);
          return session.login;
        default:
          throw const GitHubException('GitHub との連携を完了できませんでした。');
      }
    }
    if (cancelled()) return null;
    throw _expiredCode;
  }

  /// 連携アカウントでアクセス可能なリポジトリ一覧を取得します。
  Future<List<GitHubRepository>> repositories() async {
    final session = await _activeSession();
    final repositories = <String, GitHubRepository>{};
    await for (final installation in _pages(
      '/user/installations',
      'installations',
      session.token,
    )) {
      final id = installation['id'];
      if (id is! int || id <= 0) throw _invalidResponse;
      await for (final data in _pages(
        '/user/installations/$id/repositories',
        'repositories',
        session.token,
      )) {
        final name = _requiredString(data, 'full_name');
        final isPrivate = data['private'];
        if (isPrivate is! bool) throw _invalidResponse;
        repositories[name] = GitHubRepository(
          fullName: name,
          isPrivate: isPrivate,
          defaultBranch: _optionalString(data['default_branch']),
        );
      }
    }
    return repositories.values.toList()..sort(
      (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
    );
  }

  static final _repositoryName = RegExp(r'^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$');

  String _repositoryPath(GitHubRepository repository) {
    final name = repository.fullName;
    final shortName = name.split('/').last;
    if (!_repositoryName.hasMatch(name) ||
        shortName == '.' ||
        shortName == '..') {
      throw _invalidResponse;
    }
    return name;
  }

  /// 指定されたリポジトリのブランチ一覧を取得します。
  Future<List<String>> branches(GitHubRepository repository) async {
    final name = _repositoryPath(repository);
    final session = await _activeSession();
    final branches = <String>[];
    for (var page = 1; ; page++) {
      final request = _apiRequest('/repos/$name/branches', session.token, {
        'per_page': '$_pageSize',
        'page': '$page',
      });
      final response = await _send(request);
      if (response is! List) throw _invalidResponse;
      for (final item in response) {
        branches.add(_requiredString(_object(item), 'name'));
      }
      if (response.length < _pageSize) return branches;
    }
  }

  /// 指定されたリポジトリとブランチをローカルへクローンします。
  Future<void> clone(
    GitHubRepository repository,
    String branch,
    Directory destination,
    GitCloner cloner,
  ) async {
    final name = _repositoryPath(repository);
    final session = await _activeSession();
    await cloner.clone(
      url: Uri.https('github.com', '/$name.git'),
      branch: branch,
      destination: destination,
      token: session.token,
    );
  }

  /// 有効なアクセストークンを取得し、UI 層へトークンを露出せずに処理を実行します。
  Future<T> withAccessToken<T>(Future<T> Function(String token) action) async {
    final session = await _activeSession();
    return action(session.token);
  }

  Stream<Map<String, dynamic>> _pages(
    String path,
    String field,
    String token,
  ) async* {
    for (var page = 1; ; page++) {
      final data = await _api(path, token, {
        'per_page': '$_pageSize',
        'page': '$page',
      });
      final items = data[field];
      if (items is! List) throw _invalidResponse;
      for (final item in items) {
        if (item is! Map<String, dynamic>) throw _invalidResponse;
        yield item;
      }
      if (items.length < _pageSize) return;
    }
  }

  Future<_Session> _activeSession() async {
    final inFlight = _refreshingSession;
    if (inFlight != null) {
      return inFlight;
    }

    final generation = _sessionGeneration;
    final session = await _load();
    if (session == null) throw _reconnect;
    final expires = session.expires;
    if (expires == null ||
        _now().add(const Duration(minutes: 1)).isBefore(expires)) {
      return session;
    }
    final refreshToken = session.refreshToken;
    if (refreshToken == null) throw _reconnect;

    final existing = _refreshingSession;
    if (existing != null) {
      return existing;
    }

    final future = _refreshSession(
      session,
      refreshToken: refreshToken,
      generation: generation,
    );
    _refreshingSession = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshingSession, future)) {
        _refreshingSession = null;
      }
    }
  }

  Future<_Session> _refreshSession(
    _Session session, {
    required String refreshToken,
    required int generation,
  }) async {
    final data = await _oauth('/login/oauth/access_token', {
      'client_id': clientId,
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
    });
    if (data['error'] != null) throw _reconnect;
    final refreshed = _sessionFromToken(
      data,
      session.login,
      fallbackRefreshToken: session.refreshToken,
    );
    if (generation != _sessionGeneration) {
      throw _reconnect;
    }
    await _save(refreshed);
    return refreshed;
  }

  Future<Map<String, dynamic>> _oauth(String path, Map<String, String> body) {
    final request = http.Request('POST', Uri.https('github.com', path))
      ..headers['accept'] = 'application/json'
      ..bodyFields = body;
    return _send(request).then(_object);
  }

  Future<Map<String, dynamic>> _api(
    String path,
    String token, [
    Map<String, String>? query,
  ]) {
    return _send(_apiRequest(path, token, query)).then(_object);
  }

  http.Request _apiRequest(
    String path,
    String token,
    Map<String, String>? query,
  ) =>
      http.Request('GET', Uri.https('api.github.com', path, query))
        ..headers.addAll({
          'accept': 'application/vnd.github+json',
          'authorization': 'Bearer $token',
          'x-github-api-version': '2026-03-10',
        });

  Future<Object?> _send(http.Request request) async {
    request.followRedirects = false;
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw _communicationError;
    } on http.ClientException {
      throw _communicationError;
    } on IOException {
      throw _communicationError;
    }
    if (response.statusCode == 401) throw _reconnect;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 429 ||
          response.headers['x-ratelimit-remaining'] == '0') {
        throw const GitHubException('GitHub の利用上限に達しました。時間をおいて再試行してください。');
      }
      throw const GitHubException('GitHub がリクエストを受け付けませんでした。');
    }
    return _decode(utf8Body: response.bodyBytes);
  }

  _Session _sessionFromToken(
    Map<String, dynamic> data,
    String login, {
    String? fallbackRefreshToken,
  }) {
    final lifetime = _seconds(data, 'expires_in');
    return _Session(
      login: login,
      token: _requiredString(data, 'access_token'),
      refreshToken:
          _optionalString(data['refresh_token']) ?? fallbackRefreshToken,
      expires: lifetime == null ? null : _now().add(lifetime),
    );
  }

  Future<_Session?> _load() async {
    final String? value;
    try {
      value = await _storage.read(key: _key);
    } on PlatformException {
      // 一時的な Keystore 読み取り障害で有効なセッションを消さないよう削除は行いません。
      throw const GitHubException('端末の認証情報を読み込めませんでした。時間をおいて再試行してください。');
    } on MissingPluginException {
      throw const GitHubException('この環境では安全な認証ストレージを利用できません。');
    }
    if (value == null) return null;
    try {
      final data = _object(_decode(utf8Body: utf8.encode(value)));
      return _Session(
        login: _requiredString(data, 'login'),
        token: _requiredString(data, 'token'),
        refreshToken: _optionalString(data['refreshToken']),
        expires: DateTime.tryParse(_optionalString(data['expires']) ?? ''),
      );
    } on GitHubException {
      await _tryDeleteCorruptedSession();
      throw _reconnect;
    }
  }

  Future<void> _tryDeleteCorruptedSession() async {
    try {
      await _storage.delete(key: _key);
    } on PlatformException {
      // 破損エントリの削除失敗では元の再連携案内を優先します。
    } on MissingPluginException {
      // 未実装環境では無視します。
    }
  }

  Future<void> _save(_Session session) async {
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'login': session.login,
          'token': session.token,
          'refreshToken': session.refreshToken,
          'expires': session.expires?.toUtc().toIso8601String(),
        }),
      );
    } on PlatformException {
      throw const GitHubException('端末に認証情報を保存できませんでした。');
    } on MissingPluginException {
      throw const GitHubException('この環境では安全な認証ストレージを利用できません。');
    }
  }

  static Object? _decode({required List<int> utf8Body}) {
    try {
      return jsonDecode(utf8.decode(utf8Body));
    } on FormatException {
      throw _invalidResponse;
    }
  }

  static Map<String, dynamic> _object(Object? data) {
    if (data is Map<String, dynamic>) return data;
    throw _invalidResponse;
  }

  static String _requiredString(Map<String, dynamic> data, String key) =>
      _optionalString(data[key]) ?? (throw _invalidResponse);

  static String? _optionalString(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static Duration? _seconds(Map<String, dynamic> data, String key) {
    final value = data[key];
    return value is int && value > 0 ? Duration(seconds: value) : null;
  }

  static const _invalidResponse = GitHubException('連携情報を読み取れませんでした。');
  static const _communicationError = GitHubException(
    'GitHub に接続できませんでした。通信状態を確認してください。',
  );
  static const _expiredCode = GitHubException('認証コードの期限が切れました。もう一度連携してください。');
  static const _reconnect = GitHubException(
    'GitHub の認証が無効です。この端末の連携情報を削除し、もう一度連携してください。',
  );
}

class _Session {
  const _Session({
    required this.login,
    required this.token,
    this.refreshToken,
    this.expires,
  });

  final String login;
  final String token;
  final String? refreshToken;
  final DateTime? expires;
}
