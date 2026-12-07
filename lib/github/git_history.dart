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

/// コミット履歴の 1 件分の情報を保持します。
class GitCommitEntry {
  /// OID、UNIX タイムスタンプ、著者名、1 行目サマリーを指定して生成します。
  const GitCommitEntry({
    required this.oid,
    required this.timestamp,
    required this.author,
    required this.summary,
  });

  /// コミットのオブジェクト ID（16 進文字列）です。
  final String oid;

  /// コミット日時の UNIX タイムスタンプ（秒）です。
  final int timestamp;

  /// コミットの著者名です。
  final String author;

  /// コミットメッセージの 1 行目サマリーです。
  final String summary;

  /// ローカル時刻へ変換したコミット日時を返します。
  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
}

/// 差分表示における 1 行の種類を表します。
enum GitDiffLineKind {
  /// 追加された行です。
  added,

  /// 削除された行です。
  deleted,

  /// 変更前後の文脈行です。
  context,
}

/// ファイル単位の差分に含まれる 1 行分の情報を保持します。
class GitDiffLine {
  /// 行種別、旧行番号、新行番号、行本文を指定して生成します。
  const GitDiffLine({
    required this.kind,
    required this.oldLineNumber,
    required this.newLineNumber,
    required this.content,
  });

  /// 行の種別です。
  final GitDiffLineKind kind;

  /// 変更前の行番号です（追加行の場合は null）。
  final int? oldLineNumber;

  /// 変更後の行番号です（削除行の場合は null）。
  final int? newLineNumber;

  /// 行の本文テキストです。
  final String content;
}

/// 1 つのファイルに対する差分情報を保持します。
class GitDiffFile {
  /// ファイルパス、変更種別、バイナリ判定、行リストを指定して生成します。
  const GitDiffFile({
    required this.path,
    required this.kind,
    required this.isBinary,
    required this.lines,
  });

  /// リポジトリルートからの相対パスです。
  final String path;

  /// 変更の種類です。
  final GitChangeKind kind;

  /// バイナリファイルとして扱われたかどうかを示します。
  final bool isBinary;

  /// 行単位の差分一覧です（バイナリファイルの場合は空です）。
  final List<GitDiffLine> lines;
}

/// 差分取得の結果（ファイル一覧と省略有無）を保持します。
class GitDiffResult {
  /// 差分ファイル一覧と省略フラグを指定して生成します。
  const GitDiffResult({required this.files, this.truncated = false});

  /// 差分ファイルの一覧です。
  final List<GitDiffFile> files;

  /// 巨大差分により一部が省略されたかどうかを示します。
  final bool truncated;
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

/// ネイティブの Git 実装を用いてローカルの変更確認、履歴取得、差分取得、コミットを行います。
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
          changes.add(GitChange(path, _parseChangeKind(kind)));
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

  /// 指定されたプロジェクトのコミット履歴を新しい順で取得します。
  Future<List<GitCommitEntry>> log(Directory project, {int limit = 50}) async {
    final result = await _invoke<List<Object?>>('log', {
      'path': project.path,
      'limit': limit,
    });
    if (result == null) {
      throw _invalid;
    }
    final entries = <GitCommitEntry>[];
    for (final raw in result) {
      if (raw case {
        'oid': final String oid,
        'timestamp': final int timestamp,
        'author': final String author,
        'summary': final String summary,
      }) {
        entries.add(
          GitCommitEntry(
            oid: oid,
            timestamp: timestamp,
            author: author,
            summary: summary,
          ),
        );
      } else {
        throw _invalid;
      }
    }
    return entries;
  }

  /// 指定コミットと親コミットの差分、または作業ツリーの未コミット差分を取得します。
  ///
  /// [commitOid] を省略または空文字にすると、HEAD と作業ツリーの差分を返します。
  Future<GitDiffResult> diff(Directory project, {String? commitOid}) async {
    final trimmedOid = commitOid?.trim();
    final result = await _invoke<Map<Object?, Object?>>('diff', {
      'path': project.path,
      if (trimmedOid != null && trimmedOid.isNotEmpty) 'commitOid': trimmedOid,
    });
    if (result case {
      'truncated': final bool truncated,
      'files': final List<Object?> rawFiles,
    }) {
      final files = <GitDiffFile>[];
      for (final rawFile in rawFiles) {
        if (rawFile case {
          'path': final String path,
          'kind': final String kind,
          'isBinary': final bool isBinary,
          'lines': final List<Object?> rawLines,
        }) {
          final lines = <GitDiffLine>[];
          for (final rawLine in rawLines) {
            if (rawLine case {
              'kind': final String lineKind,
              'oldLineNumber': final int? oldNo,
              'newLineNumber': final int? newNo,
              'content': final String content,
            }) {
              lines.add(
                GitDiffLine(
                  kind: _parseLineKind(lineKind),
                  oldLineNumber: oldNo != null && oldNo > 0 ? oldNo : null,
                  newLineNumber: newNo != null && newNo > 0 ? newNo : null,
                  content: content,
                ),
              );
            } else {
              throw _invalid;
            }
          }
          files.add(
            GitDiffFile(
              path: path,
              kind: _parseChangeKind(kind),
              isBinary: isBinary,
              lines: lines,
            ),
          );
        } else {
          throw _invalid;
        }
      }
      return GitDiffResult(files: files, truncated: truncated);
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

  static GitChangeKind _parseChangeKind(String kind) => switch (kind) {
    'added' => GitChangeKind.added,
    'deleted' => GitChangeKind.deleted,
    'modified' => GitChangeKind.modified,
    _ => throw _invalid,
  };

  static GitDiffLineKind _parseLineKind(String kind) => switch (kind) {
    'added' => GitDiffLineKind.added,
    'deleted' => GitDiffLineKind.deleted,
    'context' => GitDiffLineKind.context,
    _ => throw _invalid,
  };

  Future<T?> _invoke<T>(String method, Map<String, Object?> args) async {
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
        _ => GitHistoryException(switch (method) {
          'commit' => '端末にコミットできませんでした。空き容量などを確認してください。',
          'log' => 'コミット履歴を読み込めませんでした。プロジェクトを開き直してください。',
          'diff' => '差分を読み込めませんでした。プロジェクトを開き直してください。',
          _ => '変更を確認できませんでした。プロジェクトを開き直してください。',
        }),
      };
    }
  }

  static const _invalid = GitHistoryException('変更の情報を読み取れませんでした。');
}
