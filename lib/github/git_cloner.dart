import 'dart:io';

import 'package:flutter/services.dart';

/// Git クローン処理で発生する例外を表します。
class GitCloneException implements Exception {
  /// 指定されたメッセージで例外を生成します。
  const GitCloneException(this.message);

  /// ユーザーへ表示するエラーメッセージです。
  final String message;
}

/// リモートリポジトリをローカルへクローンするためのインターフェースです。
abstract interface class GitCloner {
  /// 指定されたリポジトリとブランチを保存先ディレクトリへクローンします。
  Future<void> clone({
    required Uri url,
    required String branch,
    required Directory destination,
    required String token,
  });
}

/// Android のネイティブチャネル経由で Git クローンを実行する実装です。
class AndroidGitCloner implements GitCloner {
  /// [AndroidGitCloner] を生成します。
  const AndroidGitCloner();

  static const _channel = MethodChannel('novellog/git');

  @override
  Future<void> clone({
    required Uri url,
    required String branch,
    required Directory destination,
    required String token,
  }) async {
    try {
      await _channel.invokeMethod<void>('clone', {
        'url': url.toString(),
        'branch': branch,
        'path': destination.path,
        'token': token,
      });
    } on MissingPluginException {
      throw const GitCloneException('この環境では Git クローンを利用できません。');
    } on PlatformException catch (error) {
      throw GitCloneException(switch (error.code) {
        'auth_failed' =>
          'クローンの権限を確認できませんでした。GitHub App の Contents 読み取り権限を確認してください。',
        'certificate_failed' => 'GitHub の接続先の証明書を確認できませんでした。',
        'branch_missing' => 'ブランチが見つかりませんでした。リポジトリ一覧から選び直してください。',
        'git_unavailable' => 'この端末で Git を起動できませんでした。',
        _ => 'クローンできませんでした。通信状態と端末の空き容量を確認してください。',
      });
    }
  }
}
