import 'dart:io';

import 'package:flutter/services.dart';

class GitCloneException implements Exception {
  const GitCloneException(this.message);

  final String message;
}

abstract interface class GitCloner {
  Future<void> clone({
    required Uri url,
    required String branch,
    required Directory destination,
    required String token,
  });
}

class AndroidGitCloner implements GitCloner {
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
