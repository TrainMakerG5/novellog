import 'dart:io';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novellog/github/git_cloner.dart';
import 'package:novellog/github/github_connection.dart';

void main() {
  late DateTime now;
  late List<Duration> intervals;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 4);
    intervals = [];
  });

  GitHubConnection connection(MockClientHandler handler) => GitHubConnection(
    clientId: 'test-client',
    client: MockClient(handler),
    now: () => now,
    delay: (interval) async {
      intervals.add(interval);
      now = now.add(interval);
    },
  );

  http.Response json(Map<String, Object?> data, {int status = 200}) =>
      http.Response(jsonEncode(data), status);

  final deviceResponse = {
    'device_code': 'test-device',
    'user_code': 'TEST-CODE',
    'interval': 5,
    'expires_in': 45,
  };
  final tokenResponse = {
    'access_token': 'test-token',
    'refresh_token': 'test-refresh',
    'expires_in': 3600,
  };

  test('ポーリング間隔を守り、許可されたリポジトリを一覧にする', () async {
    var polls = 0;
    final github = connection((request) async {
      expect(request.followRedirects, isFalse);
      switch (request.url.path) {
        case '/login/device/code':
          expect(request.url.host, 'github.com');
          expect(request.bodyFields['client_id'], 'test-client');
          expect(request.bodyFields['scope'], 'offline_access');
          return json(deviceResponse);
        case '/login/oauth/access_token':
          expect(request.bodyFields['device_code'], 'test-device');
          return json(switch (polls++) {
            0 => {'error': 'authorization_pending'},
            1 => {'error': 'slow_down', 'interval': 12},
            _ => tokenResponse,
          });
        case '/user':
          expect(request.url.host, 'api.github.com');
          expect(request.headers['authorization'], 'Bearer test-token');
          return json({'login': 'author-test'});
        case '/user/installations':
          return json({
            'installations': [
              {'id': 42},
            ],
          });
        case '/user/installations/42/repositories':
          expect(request.url.queryParameters['page'], '1');
          return json({
            'repositories': [
              {
                'full_name': 'author-test/notes',
                'private': true,
                'default_branch': 'master',
              },
              {
                'full_name': 'author-test/drafts',
                'private': false,
                'default_branch': 'main',
              },
            ],
          });
        default:
          fail('想定外のリクエストです。');
      }
    });
    final code = await github.startSignIn();
    expect(code.userCode, 'TEST-CODE');
    expect(
      await github.finishSignIn(code, cancelled: () => false),
      'author-test',
    );
    expect(intervals.map((value) => value.inSeconds), [5, 5, 12]);
    expect(await github.connectedLogin(), 'author-test');
    final repositories = await github.repositories();
    expect(repositories.map((item) => item.fullName), [
      'author-test/drafts',
      'author-test/notes',
    ]);
    expect(repositories.last.isPrivate, isTrue);
    expect(repositories.last.defaultBranch, 'master');
    await github.disconnect();
    expect(await github.connectedLogin(), isNull);
  });

  test('ブランチを複数ページから取得し、選んだブランチをクローンに渡す', () async {
    final github = connection((request) async {
      switch (request.url.path) {
        case '/login/device/code':
          return json(deviceResponse);
        case '/login/oauth/access_token':
          return json(tokenResponse);
        case '/user':
          return json({'login': 'author-test'});
        case '/repos/author-test/drafts/branches':
          expect(request.headers['authorization'], 'Bearer test-token');
          final branches = request.url.queryParameters['page'] == '1'
              ? List.generate(100, (index) => {'name': 'draft-$index'})
              : [
                  {'name': '原稿/改稿'},
                ];
          return http.Response.bytes(utf8.encode(jsonEncode(branches)), 200);
        default:
          fail('想定外のリクエストです。');
      }
    });
    await github.finishSignIn(
      await github.startSignIn(),
      cancelled: () => false,
    );
    const repository = GitHubRepository(
      fullName: 'author-test/drafts',
      isPrivate: true,
      defaultBranch: 'master',
    );
    final branches = await github.branches(repository);
    expect(branches, hasLength(101));
    final cloner = _RecordingCloner();
    await github.clone(
      repository,
      branches.last,
      Directory('/tmp/test-clone'),
      cloner,
    );
    expect(cloner.url.toString(), 'https://github.com/author-test/drafts.git');
    expect(cloner.branch, '原稿/改稿');
    expect(cloner.token, 'test-token');
  });

  test('キャンセル後に到着した認証結果を保存しない', () async {
    var cancelled = false;
    final github = connection((request) async {
      if (request.url.path == '/login/device/code') return json(deviceResponse);
      expect(request.url.path, '/login/oauth/access_token');
      cancelled = true;
      return json(tokenResponse);
    });
    final code = await github.startSignIn();
    expect(await github.finishSignIn(code, cancelled: () => cancelled), isNull);
    expect(await github.connectedLogin(), isNull);
  });

  test('間隔が認証コードの有効期限を超える場合はポーリングしない', () async {
    final github = connection((request) async {
      expect(request.url.path, '/login/device/code');
      return json({...deviceResponse, 'expires_in': 2});
    });
    final code = await github.startSignIn();
    await expectLater(
      github.finishSignIn(code, cancelled: () => false),
      throwsA(
        isA<GitHubException>().having(
          (error) => error.message,
          'message',
          contains('期限が切れました'),
        ),
      ),
    );
    expect(intervals, [const Duration(seconds: 2)]);
  });

  test('期限切れトークンを更新してから API に渡し、新しい資格情報を保存する', () async {
    final github = connection((request) async {
      switch (request.url.path) {
        case '/login/device/code':
          return json(deviceResponse);
        case '/login/oauth/access_token':
          if (request.bodyFields['grant_type'] == 'refresh_token') {
            expect(request.bodyFields['refresh_token'], 'test-refresh');
            return json({
              ...tokenResponse,
              'access_token': 'test-token-renewed',
              'refresh_token': 'test-refresh-renewed',
            });
          }
          return json(tokenResponse);
        case '/user':
          return json({'login': 'author-test'});
        case '/user/installations':
          expect(request.headers['authorization'], 'Bearer test-token-renewed');
          return json({'installations': []});
        default:
          fail('想定外のリクエストです。');
      }
    });
    await github.finishSignIn(
      await github.startSignIn(),
      cancelled: () => false,
    );
    now = now.add(const Duration(hours: 1));
    expect(await github.repositories(), isEmpty);
    final storage = await const FlutterSecureStorage().readAll();
    expect(storage.values.single, contains('test-refresh-renewed'));
  });

  test('更新応答に refresh_token が無い場合は既存の更新トークンを維持する', () async {
    final github = connection((request) async {
      switch (request.url.path) {
        case '/login/device/code':
          return json(deviceResponse);
        case '/login/oauth/access_token':
          if (request.bodyFields['grant_type'] == 'refresh_token') {
            return json({
              'access_token': 'test-token-renewed',
              'expires_in': 3600,
            });
          }
          return json(tokenResponse);
        case '/user':
          return json({'login': 'author-test'});
        case '/user/installations':
          expect(request.headers['authorization'], 'Bearer test-token-renewed');
          return json({'installations': []});
        default:
          fail('想定外のリクエストです。');
      }
    });
    await github.finishSignIn(
      await github.startSignIn(),
      cancelled: () => false,
    );
    now = now.add(const Duration(hours: 1));
    expect(await github.repositories(), isEmpty);
    final storage = await const FlutterSecureStorage().readAll();
    expect(storage.values.single, contains('test-refresh'));
  });

  test('サーバー応答の本文をエラーメッセージに含めない', () async {
    final github = connection(
      (request) async =>
          json({'error_description': 'credential-in-response'}, status: 403),
    );
    await expectLater(
      github.startSignIn(),
      throwsA(
        isA<GitHubException>().having(
          (error) => error.message,
          'message',
          isNot(contains('credential-in-response')),
        ),
      ),
    );
  });

  test('GitHub App スラッグから安全なインストール URL のみを生成する', () {
    expect(
      GitHubConnection.installationPage('novellog-android').toString(),
      'https://github.com/apps/novellog-android/installations/new',
    );
    expect(
      GitHubConnection.installationPage(' novellog-android ').toString(),
      'https://github.com/apps/novellog-android/installations/new',
    );
    expect(GitHubConnection.installationPage(''), isNull);
    expect(GitHubConnection.installationPage('../evil'), isNull);
    expect(GitHubConnection.installationPage('novellog/extra'), isNull);
    expect(GitHubConnection.installationPage('-invalid'), isNull);
  });

  test('期限切れ付近の並列呼び出しでもトークン更新は 1 回に集約される', () async {
    var refreshRequests = 0;
    final github = connection((request) async {
      if (request.url.path == '/login/oauth/access_token') {
        refreshRequests++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return json({
          'access_token': 'refreshed-token-$refreshRequests',
          'expires_in': 3600,
          'refresh_token': 'rotated-refresh-$refreshRequests',
        });
      }
      fail('unexpected request: ${request.url}');
    });

    await const FlutterSecureStorage().write(
      key: 'novellog.github.session.test-client',
      value: jsonEncode({
        'login': 'writer',
        'token': 'expiring-token',
        'refreshToken': 'old-refresh',
        'expires': now
            .add(const Duration(seconds: 30))
            .toUtc()
            .toIso8601String(),
      }),
    );

    final tokens = await Future.wait([
      github.withAccessToken((token) async => token),
      github.withAccessToken((token) async => token),
    ]);

    expect(refreshRequests, 1);
    expect(tokens, ['refreshed-token-1', 'refreshed-token-1']);
  });

  test('保存済みセッション JSON が破損している場合は削除して再連携例外へ変換する', () async {
    await const FlutterSecureStorage().write(
      key: 'novellog.github.session.test-client',
      value: '{corrupted-session',
    );
    final github = connection((_) async => json({}));

    await expectLater(github.connectedLogin(), throwsA(isA<GitHubException>()));
    expect(
      await const FlutterSecureStorage().read(
        key: 'novellog.github.session.test-client',
      ),
      isNull,
    );
  });
}

class _RecordingCloner implements GitCloner {
  late Uri url;
  late String branch;
  late String token;

  @override
  Future<void> clone({
    required Uri url,
    required String branch,
    required Directory destination,
    required String token,
  }) async {
    this.url = url;
    this.branch = branch;
    this.token = token;
  }
}
