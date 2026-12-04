import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'github_connection.dart';

/// リモートとの同期状態を表します。
enum GitSyncStatus {
  /// 未同期の変更や未送信のコミットがある状態です。
  unsynced,

  /// オフラインまたは通信不可のため同期できない状態です。
  offline,

  /// 同期処理を実行中の状態です。
  syncing,

  /// ローカルとリモートの双方に未同期の変更があり競合している状態です。
  conflict,

  /// 認証エラーや作業ツリーの未コミット変更などで停止した状態です。
  error,

  /// ローカルとリモートが一致している状態です。
  synced,
}

/// フェッチ結果として取得したブランチと履歴の差分情報です。
class GitFetchResult {
  /// ブランチ名、ローカル HEAD、リモート HEAD、先行・遅延コミット数を指定して生成します。
  const GitFetchResult({
    required this.branch,
    required this.head,
    this.remoteHead,
    required this.ahead,
    required this.behind,
  });

  /// 対象ブランチ名です。
  final String branch;

  /// ローカルブランチの HEAD コミットハッシュです。
  final String head;

  /// リモート追跡ブランチの HEAD コミットハッシュです。
  final String? remoteHead;

  /// リモートより先行しているローカルコミット数です。
  final int ahead;

  /// リモートより遅れているコミット数です。
  final int behind;
}

/// 同期処理の最終結果とユーザー向けメッセージを保持します。
class GitSyncSummary {
  /// 同期状態、ブランチ名、差分コミット数、メッセージを指定して生成します。
  const GitSyncSummary({
    required this.status,
    required this.branch,
    this.ahead = 0,
    this.behind = 0,
    required this.message,
  });

  /// 同期の最終状態です。
  final GitSyncStatus status;

  /// 同期対象のブランチ名です。
  final String branch;

  /// ローカルが先行しているコミット数です。
  final int ahead;

  /// ローカルが遅れているコミット数です。
  final int behind;

  /// ユーザーへ表示する結果メッセージです。
  final String message;
}

/// Git 同期処理で発生する例外を表します。
class GitSyncException implements Exception {
  /// メッセージと失敗種別フラグを指定して例外を生成します。
  const GitSyncException(
    this.message, {
    this.isOffline = false,
    this.requiresReconnect = false,
    this.isConflict = false,
    this.isDirty = false,
  });

  /// ユーザーへ表示するエラーメッセージです。
  final String message;

  /// オフラインや通信障害による失敗かどうかを示します。
  final bool isOffline;

  /// 再認証・再連携が必要かどうかを示します。
  final bool requiresReconnect;

  /// fast-forward 不可や競合による失敗かどうかを示します。
  final bool isConflict;

  /// 未コミットの変更が存在するため停止したかどうかを示します。
  final bool isDirty;

  @override
  String toString() => 'GitSyncException: $message';
}

/// リモートとのフェッチ・プッシュ・fast-forward を抽象化するトランスポートです。
abstract interface class GitSyncTransport {
  /// リモートブランチを取得し、ローカルとの先行・遅延コミット数を返します。
  Future<GitFetchResult> fetch({
    required Directory project,
    required String branch,
    required String token,
  });

  /// ローカルのコミットを非強制プッシュでリモートへ送信します。
  Future<void> push({
    required Directory project,
    required String branch,
    required String head,
    required String token,
  });

  /// ローカルブランチを指定されたターゲットコミットへ fast-forward 更新します。
  Future<void> fastForward({
    required Directory project,
    required String branch,
    required String head,
    required String target,
  });
}

/// Android の MethodChannel (`novellog/git`) を用いた同期トランスポート実装です。
class AndroidGitSyncTransport implements GitSyncTransport {
  /// [AndroidGitSyncTransport] を生成します。
  const AndroidGitSyncTransport();

  static const _channel = MethodChannel('novellog/git');

  @override
  Future<GitFetchResult> fetch({
    required Directory project,
    required String branch,
    required String token,
  }) async {
    final result = await _invoke<Map<Object?, Object?>>('fetch', {
      'path': project.path,
      'branch': branch,
      'token': token,
    });
    if (result case {
      'branch': final String resultBranch,
      'head': final String head,
      'remoteHead': final String? remoteHead,
      'ahead': final int ahead,
      'behind': final int behind,
    } when ahead >= 0 && behind >= 0) {
      return GitFetchResult(
        branch: resultBranch,
        head: head,
        remoteHead: remoteHead,
        ahead: ahead,
        behind: behind,
      );
    }
    throw const GitSyncException('同期状態を読み取れませんでした。');
  }

  @override
  Future<void> push({
    required Directory project,
    required String branch,
    required String head,
    required String token,
  }) => _invoke<void>('push', {
    'path': project.path,
    'branch': branch,
    'head': head,
    'token': token,
  });

  @override
  Future<void> fastForward({
    required Directory project,
    required String branch,
    required String head,
    required String target,
  }) => _invoke<void>('fastForward', {
    'path': project.path,
    'branch': branch,
    'head': head,
    'target': target,
  });

  Future<T?> _invoke<T>(String method, Map<String, String> args) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      throw const GitSyncException('この環境では Git 同期を利用できません。');
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'sync_auth_failed' => const GitSyncException(
          'GitHub の認証が無効です。この端末の連携情報を削除し、もう一度連携してください。',
          requiresReconnect: true,
        ),
        'sync_permission_denied' => const GitSyncException(
          'リポジトリへのアクセス権限がありません。GitHub App の権限設定を確認してください。',
        ),
        'sync_certificate_failed' => const GitSyncException(
          'GitHub の接続先の証明書を確認できませんでした。',
        ),
        'sync_offline' => const GitSyncException(
          'オフラインのため同期できませんでした。通信状態を確認してください。',
          isOffline: true,
        ),
        'sync_non_fast_forward' => const GitSyncException(
          'リモートに新しい変更があるためプッシュできませんでした。',
          isConflict: true,
        ),
        'sync_not_fast_forward' => const GitSyncException(
          'ローカルとリモートの履歴が分岐しているため自動更新できませんでした。',
          isConflict: true,
        ),
        'sync_dirty' => const GitSyncException(
          '未コミットの変更があるため同期を続けられません。変更をコミットしてから再試行してください。',
          isDirty: true,
        ),
        'sync_stale' => const GitSyncException(
          '同期中にローカルの状態が変化しました。もう一度同期してください。',
        ),
        'sync_blocked' => const GitSyncException(
          '進行中の Git 操作または未解決の競合があるため同期できません。',
        ),
        'git_unavailable' => const GitSyncException('この端末で Git を起動できませんでした。'),
        'sync_failed' ||
        _ => const GitSyncException('同期を完了できませんでした。通信状態とリポジトリの状態を確認してください。'),
      };
    }
  }
}

/// 作品ごとの同期処理を直列化し、安全なフェッチ・プッシュ・fast-forward を制御します。
class GitSyncCoordinator {
  /// GitHub 接続情報と同期トランスポートを指定してコーディネーターを生成します。
  GitSyncCoordinator({
    required GitHubConnection connection,
    GitSyncTransport transport = const AndroidGitSyncTransport(),
  }) : _connection = connection,
       _transport = transport;

  final GitHubConnection _connection;
  final GitSyncTransport _transport;
  final Map<String, Future<void>> _locks = {};

  /// 指定されたプロジェクトとブランチを安全に同期します。
  ///
  /// 同一プロジェクトに対する同時実行は直列化され、双方に未同期コミットがある場合は
  /// 自動マージを行わずに [GitSyncStatus.conflict] を返します。
  Future<GitSyncSummary> sync(Directory project, {required String branch}) {
    final normalizedBranch = branch.startsWith('refs/heads/')
        ? branch.substring('refs/heads/'.length)
        : branch;
    if (normalizedBranch.isEmpty) {
      return Future.value(
        const GitSyncSummary(
          status: GitSyncStatus.error,
          branch: '',
          message: '同期対象のブランチ名が指定されていません。',
        ),
      );
    }
    final key = p.canonicalize(project.path);
    return _serialized(key, () => _sync(project, normalizedBranch));
  }

  Future<T> _serialized<T>(String key, Future<T> Function() task) {
    final previous = _locks[key] ?? Future<void>.value();
    final completer = Completer<void>();
    final next = previous.whenComplete(() => completer.future);
    _locks[key] = next;

    Future<T> run() async {
      try {
        await previous;
        return await task();
      } finally {
        completer.complete();
        if (identical(_locks[key], next)) {
          _locks.remove(key);
        }
      }
    }

    return run();
  }

  Future<GitSyncSummary> _sync(Directory project, String branch) async {
    GitFetchResult? latestFetch;
    try {
      return await _connection.withAccessToken((token) async {
        final fetched = await _transport.fetch(
          project: project,
          branch: branch,
          token: token,
        );
        latestFetch = fetched;
        return _evaluateAndApply(
          project: project,
          branch: branch,
          token: token,
          fetched: fetched,
          onFetch: (updated) => latestFetch = updated,
          allowPushRetry: true,
        );
      });
    } on GitSyncException catch (error) {
      final status = error.isOffline
          ? GitSyncStatus.offline
          : error.isConflict
          ? GitSyncStatus.conflict
          : GitSyncStatus.error;
      return GitSyncSummary(
        status: status,
        branch: latestFetch?.branch ?? branch,
        ahead: latestFetch?.ahead ?? 0,
        behind: latestFetch?.behind ?? 0,
        message: error.message,
      );
    } on GitHubException catch (error) {
      final isOffline = error.message.contains('接続できませんでした');
      return GitSyncSummary(
        status: isOffline ? GitSyncStatus.offline : GitSyncStatus.error,
        branch: latestFetch?.branch ?? branch,
        ahead: latestFetch?.ahead ?? 0,
        behind: latestFetch?.behind ?? 0,
        message: error.message,
      );
    }
  }

  Future<GitSyncSummary> _evaluateAndApply({
    required Directory project,
    required String branch,
    required String token,
    required GitFetchResult fetched,
    required void Function(GitFetchResult) onFetch,
    required bool allowPushRetry,
  }) async {
    if (fetched.ahead == 0 && fetched.behind == 0) {
      return GitSyncSummary(
        status: GitSyncStatus.synced,
        branch: fetched.branch,
        ahead: 0,
        behind: 0,
        message: 'リモートと同期済みです。',
      );
    }

    if (fetched.ahead > 0 && fetched.behind > 0) {
      return GitSyncSummary(
        status: GitSyncStatus.conflict,
        branch: fetched.branch,
        ahead: fetched.ahead,
        behind: fetched.behind,
        message:
            'ローカル（${fetched.ahead} 件）とリモート（${fetched.behind} 件）の'
            '双方に未同期のコミットがあるため、自動同期を停止しました。'
            'PC 等で変更を統合してから再同期してください。',
      );
    }

    if (fetched.ahead == 0 && fetched.behind > 0) {
      final target = fetched.remoteHead;
      if (target == null || target.isEmpty) {
        return GitSyncSummary(
          status: GitSyncStatus.error,
          branch: fetched.branch,
          ahead: fetched.ahead,
          behind: fetched.behind,
          message: 'リモートの最新コミットを取得できませんでした。',
        );
      }
      await _transport.fastForward(
        project: project,
        branch: fetched.branch,
        head: fetched.head,
        target: target,
      );
      return GitSyncSummary(
        status: GitSyncStatus.synced,
        branch: fetched.branch,
        ahead: 0,
        behind: 0,
        message: 'リモートの変更を取り込みました。',
      );
    }

    try {
      await _transport.push(
        project: project,
        branch: fetched.branch,
        head: fetched.head,
        token: token,
      );
      return GitSyncSummary(
        status: GitSyncStatus.synced,
        branch: fetched.branch,
        ahead: 0,
        behind: 0,
        message: 'ローカルの変更をリモートへ送信しました。',
      );
    } on GitSyncException catch (error) {
      if (error.isConflict && allowPushRetry) {
        final refetched = await _transport.fetch(
          project: project,
          branch: branch,
          token: token,
        );
        onFetch(refetched);
        return _evaluateAndApply(
          project: project,
          branch: branch,
          token: token,
          fetched: refetched,
          onFetch: onFetch,
          allowPushRetry: false,
        );
      }
      rethrow;
    }
  }
}
