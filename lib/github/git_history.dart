import 'dart:io';

import 'package:flutter/services.dart';

enum GitChangeKind { added, modified, deleted }

class GitChange {
  const GitChange(this.path, this.kind);

  final String path;
  final GitChangeKind kind;
}

class GitReview {
  const GitReview({
    required this.branch,
    required this.head,
    required this.tree,
    required this.changes,
  });

  final String branch;
  final String head;
  final String tree;
  final List<GitChange> changes;
}

class GitAuthor {
  const GitAuthor(this.name, this.email);

  final String name;
  final String email;

  static const local = GitAuthor('Novellog', 'novellog@localhost');
}

class GitHistoryException implements Exception {
  const GitHistoryException(this.message, {this.refresh = false});

  final String message;
  final bool refresh;
}

class GitHistory {
  const GitHistory();

  static const _channel = MethodChannel('novellog/git');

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
