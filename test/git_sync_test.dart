import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novellog/github/git_sync.dart';
import 'package:novellog/github/github_connection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('novellog/git');
  late DateTime now;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 4, 12, 0);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<GitHubConnection> signedInConnection({
    String accessToken = 'test-token',
    String refreshToken = 'test-refresh',
    Duration expiresIn = const Duration(hours: 1),
    MockClientHandler? onHttp,
  }) async {
    final github = GitHubConnection(
      clientId: 'test-client',
      client: MockClient((request) async {
        if (onHttp != null) {
          return onHttp(request);
        }
        switch (request.url.path) {
          case '/login/device/code':
            return http.Response(
              jsonEncode({
                'device_code': 'dev-1',
                'user_code': 'USER-1',
                'interval': 5,
                'expires_in': 60,
              }),
              200,
            );
          case '/login/oauth/access_token':
            return http.Response(
              jsonEncode({
                'access_token': accessToken,
                'refresh_token': refreshToken,
                'expires_in': expiresIn.inSeconds,
              }),
              200,
            );
          case '/user':
            return http.Response(jsonEncode({'login': 'author-test'}), 200);
          default:
            return http.Response('Not Found', 404);
        }
      }),
      now: () => now,
      delay: (interval) async {
        now = now.add(interval);
      },
    );
    final code = await github.startSignIn();
    await github.finishSignIn(code, cancelled: () => false);
    return github;
  }

  group('GitHubConnection.withAccessToken', () {
    test('有効なトークンをコールバックへ渡し、期限切れ時は自動更新する', () async {
      var refreshCount = 0;
      final github = GitHubConnection(
        clientId: 'test-client',
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/login/device/code':
              return http.Response(
                jsonEncode({
                  'device_code': 'dev-1',
                  'user_code': 'USER-1',
                  'interval': 5,
                  'expires_in': 60,
                }),
                200,
              );
            case '/login/oauth/access_token':
              if (request.bodyFields['grant_type'] == 'refresh_token') {
                refreshCount++;
                expect(request.bodyFields['refresh_token'], 'refresh-1');
                return http.Response(
                  jsonEncode({
                    'access_token': 'token-2',
                    'refresh_token': 'refresh-2',
                    'expires_in': 3600,
                  }),
                  200,
                );
              }
              return http.Response(
                jsonEncode({
                  'access_token': 'token-1',
                  'refresh_token': 'refresh-1',
                  'expires_in': 120,
                }),
                200,
              );
            case '/user':
              return http.Response(jsonEncode({'login': 'author-test'}), 200);
            default:
              return http.Response('Not Found', 404);
          }
        }),
        now: () => now,
        delay: (interval) async {
          now = now.add(interval);
        },
      );

      final code = await github.startSignIn();
      await github.finishSignIn(code, cancelled: () => false);

      final first = await github.withAccessToken((token) async => token);
      expect(first, 'token-1');
      expect(refreshCount, 0);

      now = now.add(const Duration(minutes: 2));
      final second = await github.withAccessToken((token) async => token);
      expect(second, 'token-2');
      expect(refreshCount, 1);
    });
  });

  group('AndroidGitSyncTransport', () {
    test('fetch / push / fastForward の MethodChannel 引数と戻り値を変換する', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'fetch' => <String, Object?>{
                'branch': 'master',
                'head': 'aaa111',
                'remoteHead': 'bbb222',
                'ahead': 1,
                'behind': 2,
              },
              'push' || 'fastForward' => null,
              _ => null,
            };
          });

      const transport = AndroidGitSyncTransport();
      final project = Directory('/tmp/novellog-work');

      final fetched = await transport.fetch(
        project: project,
        branch: 'master',
        token: 'tok-1',
      );
      expect(fetched.branch, 'master');
      expect(fetched.head, 'aaa111');
      expect(fetched.remoteHead, 'bbb222');
      expect(fetched.ahead, 1);
      expect(fetched.behind, 2);

      await transport.push(
        project: project,
        branch: 'master',
        head: 'aaa111',
        token: 'tok-1',
      );
      await transport.fastForward(
        project: project,
        branch: 'master',
        head: 'aaa111',
        target: 'bbb222',
      );

      expect(calls.map((c) => c.method), ['fetch', 'push', 'fastForward']);
      expect(calls[0].arguments, {
        'path': project.path,
        'branch': 'master',
        'token': 'tok-1',
      });
      expect(calls[1].arguments, {
        'path': project.path,
        'branch': 'master',
        'head': 'aaa111',
        'token': 'tok-1',
      });
      expect(calls[2].arguments, {
        'path': project.path,
        'branch': 'master',
        'head': 'aaa111',
        'target': 'bbb222',
      });
    });

    test('PlatformException のエラーコードを GitSyncException へ変換する', () async {
      final cases =
          <String, ({bool offline, bool reconnect, bool conflict, bool dirty})>{
            'sync_auth_failed': (
              offline: false,
              reconnect: true,
              conflict: false,
              dirty: false,
            ),
            'sync_permission_denied': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
            'sync_certificate_failed': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
            'sync_offline': (
              offline: true,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
            'sync_non_fast_forward': (
              offline: false,
              reconnect: false,
              conflict: true,
              dirty: false,
            ),
            'sync_not_fast_forward': (
              offline: false,
              reconnect: false,
              conflict: true,
              dirty: false,
            ),
            'sync_dirty': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: true,
            ),
            'sync_stale': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
            'sync_blocked': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
            'git_unavailable': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
            'sync_failed': (
              offline: false,
              reconnect: false,
              conflict: false,
              dirty: false,
            ),
          };

      const transport = AndroidGitSyncTransport();
      final project = Directory('/tmp/novellog-err');

      for (final entry in cases.entries) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(code: entry.key);
            });

        await expectLater(
          transport.fetch(project: project, branch: 'master', token: 'tok'),
          throwsA(
            isA<GitSyncException>()
                .having((e) => e.isOffline, 'isOffline', entry.value.offline)
                .having(
                  (e) => e.requiresReconnect,
                  'requiresReconnect',
                  entry.value.reconnect,
                )
                .having((e) => e.isConflict, 'isConflict', entry.value.conflict)
                .having((e) => e.isDirty, 'isDirty', entry.value.dirty),
          ),
        );
      }
    });
  });

  group('GitSyncCoordinator', () {
    test('refs/heads/ プレフィックスを除去し、差分なしなら synced を返す', () async {
      final github = await signedInConnection();
      final transport = _FakeSyncTransport(
        onFetch: ({required project, required branch, required token}) async {
          expect(branch, 'master');
          expect(token, 'test-token');
          return const GitFetchResult(
            branch: 'master',
            head: 'h1',
            remoteHead: 'h1',
            ahead: 0,
            behind: 0,
          );
        },
      );
      final coordinator = GitSyncCoordinator(
        connection: github,
        transport: transport,
      );

      final summary = await coordinator.sync(
        Directory('/tmp/book'),
        branch: 'refs/heads/master',
      );
      expect(summary.status, GitSyncStatus.synced);
      expect(summary.branch, 'master');
      expect(summary.ahead, 0);
      expect(summary.behind, 0);
      expect(transport.pushCalls, 0);
      expect(transport.fastForwardCalls, 0);
    });

    test('ahead > 0 && behind == 0 の場合は push して synced を返す', () async {
      final github = await signedInConnection();
      final transport = _FakeSyncTransport(
        onFetch: ({required project, required branch, required token}) async =>
            const GitFetchResult(
              branch: 'master',
              head: 'local-2',
              remoteHead: 'remote-1',
              ahead: 2,
              behind: 0,
            ),
      );
      final coordinator = GitSyncCoordinator(
        connection: github,
        transport: transport,
      );

      final summary = await coordinator.sync(
        Directory('/tmp/book'),
        branch: 'master',
      );
      expect(summary.status, GitSyncStatus.synced);
      expect(transport.pushCalls, 1);
      expect(transport.lastPushHead, 'local-2');
      expect(transport.fastForwardCalls, 0);
    });

    test('ahead == 0 && behind > 0 の場合は fastForward して synced を返す', () async {
      final github = await signedInConnection();
      final transport = _FakeSyncTransport(
        onFetch: ({required project, required branch, required token}) async =>
            const GitFetchResult(
              branch: 'master',
              head: 'local-1',
              remoteHead: 'remote-3',
              ahead: 0,
              behind: 3,
            ),
      );
      final coordinator = GitSyncCoordinator(
        connection: github,
        transport: transport,
      );

      final summary = await coordinator.sync(
        Directory('/tmp/book'),
        branch: 'master',
      );
      expect(summary.status, GitSyncStatus.synced);
      expect(transport.fastForwardCalls, 1);
      expect(transport.lastFastForwardHead, 'local-1');
      expect(transport.lastFastForwardTarget, 'remote-3');
      expect(transport.pushCalls, 0);
    });

    test('ahead > 0 && behind > 0 の場合は停止し conflict と件数案内を返す', () async {
      final github = await signedInConnection();
      final transport = _FakeSyncTransport(
        onFetch: ({required project, required branch, required token}) async =>
            const GitFetchResult(
              branch: 'master',
              head: 'local-2',
              remoteHead: 'remote-3',
              ahead: 2,
              behind: 3,
            ),
      );
      final coordinator = GitSyncCoordinator(
        connection: github,
        transport: transport,
      );

      final summary = await coordinator.sync(
        Directory('/tmp/book'),
        branch: 'master',
      );
      expect(summary.status, GitSyncStatus.conflict);
      expect(summary.ahead, 2);
      expect(summary.behind, 3);
      expect(summary.message, contains('2 件'));
      expect(summary.message, contains('3 件'));
      expect(transport.pushCalls, 0);
      expect(transport.fastForwardCalls, 0);
    });

    test(
      'push が non-fast-forward で失敗したら 1 回だけ再 fetch して conflict を返す',
      () async {
        final github = await signedInConnection();
        var fetchCount = 0;
        final transport = _FakeSyncTransport(
          onFetch: ({required project, required branch, required token}) async {
            fetchCount++;
            if (fetchCount == 1) {
              return const GitFetchResult(
                branch: 'master',
                head: 'local-2',
                remoteHead: 'remote-1',
                ahead: 1,
                behind: 0,
              );
            }
            return const GitFetchResult(
              branch: 'master',
              head: 'local-2',
              remoteHead: 'remote-4',
              ahead: 1,
              behind: 2,
            );
          },
          onPush:
              ({
                required project,
                required branch,
                required head,
                required token,
              }) async {
                throw const GitSyncException(
                  'non-fast-forward',
                  isConflict: true,
                );
              },
        );
        final coordinator = GitSyncCoordinator(
          connection: github,
          transport: transport,
        );

        final summary = await coordinator.sync(
          Directory('/tmp/book'),
          branch: 'master',
        );
        expect(fetchCount, 2);
        expect(transport.pushCalls, 1);
        expect(summary.status, GitSyncStatus.conflict);
        expect(summary.ahead, 1);
        expect(summary.behind, 2);
      },
    );

    test(
      'push が non-fast-forward で失敗後、再 fetch で behind のみなら fastForward する',
      () async {
        final github = await signedInConnection();
        var fetchCount = 0;
        final transport = _FakeSyncTransport(
          onFetch: ({required project, required branch, required token}) async {
            fetchCount++;
            if (fetchCount == 1) {
              return const GitFetchResult(
                branch: 'master',
                head: 'local-1',
                remoteHead: 'remote-1',
                ahead: 1,
                behind: 0,
              );
            }
            return const GitFetchResult(
              branch: 'master',
              head: 'local-1',
              remoteHead: 'remote-2',
              ahead: 0,
              behind: 1,
            );
          },
          onPush:
              ({
                required project,
                required branch,
                required head,
                required token,
              }) async {
                throw const GitSyncException(
                  'non-fast-forward',
                  isConflict: true,
                );
              },
        );
        final coordinator = GitSyncCoordinator(
          connection: github,
          transport: transport,
        );

        final summary = await coordinator.sync(
          Directory('/tmp/book'),
          branch: 'master',
        );
        expect(fetchCount, 2);
        expect(transport.fastForwardCalls, 1);
        expect(transport.lastFastForwardTarget, 'remote-2');
        expect(summary.status, GitSyncStatus.synced);
      },
    );

    test('オフラインと認証・権限・未コミット変更エラーを GitSyncSummary へ変換する', () async {
      final github = await signedInConnection();

      for (final scenario in [
        (
          error: const GitSyncException('offline', isOffline: true),
          expected: GitSyncStatus.offline,
        ),
        (
          error: const GitSyncException('auth', requiresReconnect: true),
          expected: GitSyncStatus.error,
        ),
        (
          error: const GitSyncException('permission'),
          expected: GitSyncStatus.error,
        ),
        (
          error: const GitSyncException('dirty', isDirty: true),
          expected: GitSyncStatus.error,
        ),
      ]) {
        final transport = _FakeSyncTransport(
          onFetch:
              ({required project, required branch, required token}) async =>
                  throw scenario.error,
        );
        final coordinator = GitSyncCoordinator(
          connection: github,
          transport: transport,
        );

        final summary = await coordinator.sync(
          Directory('/tmp/book'),
          branch: 'master',
        );
        expect(summary.status, scenario.expected);
        expect(summary.message, scenario.error.message);
      }

      FlutterSecureStorage.setMockInitialValues({});
      final unlinked = GitHubConnection(
        clientId: 'test-client',
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      final unlinkedCoordinator = GitSyncCoordinator(
        connection: unlinked,
        transport: _FakeSyncTransport(
          onFetch:
              ({required project, required branch, required token}) async =>
                  throw StateError('should not fetch'),
        ),
      );
      final unlinkedSummary = await unlinkedCoordinator.sync(
        Directory('/tmp/book'),
        branch: 'master',
      );
      expect(unlinkedSummary.status, GitSyncStatus.error);
    });

    test('同一プロジェクトへの同期を直列化し、別プロジェクトは並行実行する', () async {
      final github = await signedInConnection();
      final events = <String>[];
      final firstGate = Completer<void>();
      final firstStarted = Completer<void>();

      final transport = _FakeSyncTransport(
        onFetch: ({required project, required branch, required token}) async {
          events.add('start:${project.path}:$branch');
          if (branch == 'first') {
            firstStarted.complete();
            await firstGate.future;
          }
          events.add('end:${project.path}:$branch');
          return GitFetchResult(
            branch: branch,
            head: 'h1',
            remoteHead: 'h1',
            ahead: 0,
            behind: 0,
          );
        },
      );
      final coordinator = GitSyncCoordinator(
        connection: github,
        transport: transport,
      );

      final sameA = coordinator.sync(
        Directory('/tmp/same-book'),
        branch: 'first',
      );
      await firstStarted.future;

      final sameB = coordinator.sync(
        Directory('/tmp/./same-book/'),
        branch: 'second',
      );
      final other = coordinator.sync(
        Directory('/tmp/other-book'),
        branch: 'third',
      );

      await other;
      expect(events, [
        'start:/tmp/same-book:first',
        'start:/tmp/other-book:third',
        'end:/tmp/other-book:third',
      ]);

      firstGate.complete();
      await Future.wait([sameA, sameB]);
      expect(events, [
        'start:/tmp/same-book:first',
        'start:/tmp/other-book:third',
        'end:/tmp/other-book:third',
        'end:/tmp/same-book:first',
        'start:/tmp/./same-book/:second',
        'end:/tmp/./same-book/:second',
      ]);
    });
  });
}

class _FakeSyncTransport implements GitSyncTransport {
  _FakeSyncTransport({required this.onFetch, this.onPush});

  final Future<GitFetchResult> Function({
    required Directory project,
    required String branch,
    required String token,
  })
  onFetch;

  final Future<void> Function({
    required Directory project,
    required String branch,
    required String head,
    required String token,
  })?
  onPush;

  int pushCalls = 0;
  int fastForwardCalls = 0;
  String? lastPushHead;
  String? lastFastForwardHead;
  String? lastFastForwardTarget;

  @override
  Future<GitFetchResult> fetch({
    required Directory project,
    required String branch,
    required String token,
  }) => onFetch(project: project, branch: branch, token: token);

  @override
  Future<void> push({
    required Directory project,
    required String branch,
    required String head,
    required String token,
  }) async {
    pushCalls++;
    lastPushHead = head;
    if (onPush != null) {
      await onPush!(project: project, branch: branch, head: head, token: token);
    }
  }

  @override
  Future<void> fastForward({
    required Directory project,
    required String branch,
    required String head,
    required String target,
  }) async {
    fastForwardCalls++;
    lastFastForwardHead = head;
    lastFastForwardTarget = target;
  }
}
