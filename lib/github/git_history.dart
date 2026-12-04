import 'dart:io';

import 'package:flutter/services.dart';

/// 作業ツリーにおけるファイル変更の種類を表します。
enum GitChangeKind {
  /// 新規追加されたファイルです。
  added,

  /// 内容が変更されたファイルです。
  modified,

  /// 削除されたファイルです。
  deleted,
}

/// 変更された 1 つのファイル情報を保持します。
class GitChange {
  /// パスと変更種別を指定して変更情報を生成します。
  const GitChange(this.path, this.kind);

  /// リポジトリルートからの相対パスです。
  final String path;

  /// 変更の種類です。
  final GitChangeKind kind;
}

/// コミット確認時に取得したブランチと変更一覧のスナップショットです。
class GitReview {
  /// ブランチ名、HEAD、ツリー、変更一覧を指定して生成します。
  const GitReview({
    required this.branch,
    required this.head,
    required this.tree,
    required this.changes,
  });

  /// 現在のブランチ名です。
  final String branch;

  /// 確認時点の HEAD コミットハッシュです。
  final String head;

  /// 確認時点の候補ツリーハッシュです。
  final String tree;

  /// 検出された変更の一覧です。
  final List<GitChange> changes;
}

/// コミットの作成者情報を保持します。
class GitAuthor {
  /// 作成者名とメールアドレスを指定して生成します。
  const GitAuthor(this.name, this.email);

  /// 作成者名です。
  final String name;

  /// 作成者のメールアドレスです。
  final String email;

  /// 端末内コミットで使用する既定の作成者情報です。
  static const local = GitAuthor('Novellog', 'novellog@localhost');
}

/// ローカル履歴の確認やコミットで発生する例外を表します。
class GitHistoryException implements Exception {
  /// メッセージと再取得の要否を指定して例外を生成します。
  const GitHistoryException(this.message, {this.refresh = false});

  /// ユーザーへ表示するエラーメッセージです。
  final String message;

  /// 一覧の再取得が必要かどうかを示します。
  final bool refresh;
}

/// ネイティブの Git 実装を用いてローカルの変更確認とコミットを行います。
class GitHistory {
  /// [GitHistory] を生成します。
  const GitHistory();

  static const _channel = MethodChannel('novellog/git');

  /// 指定されたプロジェクトの未コミット変更を確認します。
  Future<GitReview> review(Directory project) async {
    final result = await _invoke<Map<Object?, Object?>>('review', {
      'path': project.path,
    });
    if (result case {
      'branch': final String branch,
      'head': final String head,
      'tree': final String tree,
      'changes': final List<Object?> rawChanges,
    }) {
      final changes = <GitChange>[];
      for (final entry in rawChanges) {
        if (entry case {'path': final String path, 'kind': final String kind}) {
          final changeKind = switch (kind) {
            'added' => GitChangeKind.added,
            'deleted' => GitChangeKind.deleted,
            'modified' => GitChangeKind.modified,
            _ => throw _invalid,
          };
          changes.add(GitChange(path, changeKind));
        } else {
          throw _invalid;
        }
      }
      return GitReview(
        branch: branch,
        head: head,
        tree: tree,
        changes: changes,
      );
    }
    throw _invalid;
  }

  /// 確認済みの変更内容を指定された作成者とメッセージでコミットします。
  Future<void> commit(
    Directory project,
    GitReview review,
    GitAuthor author,
    String message,
  ) => _invoke<void>('commit', {
    'path': project.path,
    'branch': review.branch,
    'head': review.head,
    'tree': review.tree,
    'author': author.name,
    'email': author.email,
    'message': message,
  });

  Future<T?> _invoke<T>(String method, Map<String, String> args) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      throw const GitHistoryException('この環境では Git の履歴を利用できません。');
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'history_stale' => const GitHistoryException(
          '確認後にファイルが変更されました。一覧を確認してから再度コミットしてください。',
          refresh: true,
        ),
        'history_unchanged' => const GitHistoryException(
          'コミットする変更がありません。',
          refresh: true,
        ),
        'history_blocked' => const GitHistoryException(
          'このブランチの Git 操作を完了してから再試行してください。',
        ),
        'git_unavailable' => const GitHistoryException(
          'この端末で Git を起動できませんでした。',
        ),
        _ => GitHistoryException(
          method == 'commit'
              ? '端末にコミットできませんでした。空き容量などを確認してください。'
              : '変更を確認できませんでした。プロジェクトを開き直してください。',
        ),
      };
    }
  }

  static const _invalid = GitHistoryException('変更の情報を読み取れませんでした。');
}
