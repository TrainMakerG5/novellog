import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/github/git_history.dart';
import 'package:novellog/github/git_transfer_size.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory project;
  late Directory outside;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('novellog-git-size-test-');
    project = Directory(p.join(temp.path, '星詠みの記録'))..createSync();
    outside = Directory(p.join(temp.path, 'outside'))..createSync();
  });

  tearDown(() => temp.deleteSync(recursive: true));

  File writeProjectFile(String relativePath, List<int> bytes) {
    final segments = relativePath.split('/');
    final file = File(p.joinAll([project.path, ...segments]));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes, flush: true);
    return file;
  }

  test('measureChanges は追加・変更・削除を正確に集計します', () {
    writeProjectFile('第一章/序幕.md', List<int>.filled(420, 65));
    writeProjectFile(
      '.novellog/graphs/main.graph.json',
      List<int>.filled(180, 66),
    );

    final summary = GitTransferSizeCalculator.measureChanges(project, const [
      GitChange('第一章/序幕.md', GitChangeKind.added),
      GitChange('.novellog/graphs/main.graph.json', GitChangeKind.modified),
      GitChange('古いメモ.md', GitChangeKind.deleted),
    ]);

    expect(summary.totalBytes, 600);
    expect(summary.countedFileCount, 2);
    expect(summary.deletedFileCount, 1);
    expect(summary.fileSizes, {
      '第一章/序幕.md': 420,
      '.novellog/graphs/main.graph.json': 180,
    });
  });

  test('measureChanges は重複パスや未存在ファイル・無効なプロジェクトでも安全に処理します', () {
    writeProjectFile('本文.md', List<int>.filled(128, 67));

    final summary = GitTransferSizeCalculator.measureChanges(project, const [
      GitChange('本文.md', GitChangeKind.modified),
      GitChange('本文.md', GitChangeKind.modified),
      GitChange('存在しない章.md', GitChangeKind.added),
    ]);

    expect(summary.totalBytes, 128);
    expect(summary.countedFileCount, 1);
    expect(summary.deletedFileCount, 0);
    expect(summary.fileSizes, {'本文.md': 128});

    final missingProject = Directory(p.join(temp.path, 'missing-project'));
    final emptySummary = GitTransferSizeCalculator.measureChanges(
      missingProject,
      const [GitChange('本文.md', GitChangeKind.added)],
    );
    expect(emptySummary.totalBytes, 0);
    expect(emptySummary.countedFileCount, 0);
    expect(emptySummary.deletedFileCount, 0);
    expect(emptySummary.fileSizes, isEmpty);
  });

  test('measureChanges は親ディレクトリ逸脱や絶対パスを拒否します', () {
    final secret = File(p.join(temp.path, 'secret.txt'))
      ..writeAsBytesSync(List<int>.filled(999, 88));
    writeProjectFile('安全な章.md', List<int>.filled(64, 65));

    final summary = GitTransferSizeCalculator.measureChanges(project, [
      const GitChange('../secret.txt', GitChangeKind.added),
      const GitChange('第一章/../../secret.txt', GitChangeKind.modified),
      const GitChange(r'..\secret.txt', GitChangeKind.added),
      const GitChange('../secret.txt', GitChangeKind.deleted),
      GitChange(secret.absolute.path, GitChangeKind.added),
      const GitChange('/etc/passwd', GitChangeKind.added),
      const GitChange(r'C:\secret.txt', GitChangeKind.added),
      const GitChange('C:secret.txt', GitChangeKind.added),
      const GitChange('./安全な章.md', GitChangeKind.added),
      const GitChange('安全な章.md', GitChangeKind.added),
    ]);

    expect(summary.totalBytes, 64);
    expect(summary.countedFileCount, 1);
    expect(summary.deletedFileCount, 0);
    expect(summary.fileSizes, {'安全な章.md': 64});
  });

  test('measureChanges はシンボリックリンク経由の計測を拒否します', () {
    final outsideFile = File(p.join(outside.path, '秘密設定.md'))
      ..writeAsBytesSync(List<int>.filled(512, 90));
    final outsideDir = Directory(p.join(outside.path, '別作品'))..createSync();
    File(
      p.join(outsideDir.path, '漏洩.md'),
    ).writeAsBytesSync(List<int>.filled(256, 91));

    final fileLink = Link(p.join(project.path, '抜け道.md'));
    if (!_createLink(fileLink, outsideFile.path)) return;
    final dirLink = Link(p.join(project.path, '外部フォルダ'));
    if (!_createLink(dirLink, outsideDir.path)) return;

    writeProjectFile('第一章.md', List<int>.filled(100, 65));

    final summary = GitTransferSizeCalculator.measureChanges(project, const [
      GitChange('抜け道.md', GitChangeKind.added),
      GitChange('外部フォルダ/漏洩.md', GitChangeKind.modified),
      GitChange('外部フォルダ/存在しない.md', GitChangeKind.deleted),
      GitChange('第一章.md', GitChangeKind.added),
    ]);

    expect(summary.totalBytes, 100);
    expect(summary.countedFileCount, 1);
    expect(summary.deletedFileCount, 0);
    expect(summary.fileSizes, {'第一章.md': 100});
  });

  test(
    'captureWorktreeSnapshot と measureSnapshotUpdateBytes が相関図を含め一時領域を除外します',
    () {
      writeProjectFile('序章.md', List<int>.filled(200, 65));
      writeProjectFile('設定/削除予定.md', List<int>.filled(150, 66));
      writeProjectFile(
        '.novellog/graphs/main.graph.json',
        List<int>.filled(300, 67),
      );
      writeProjectFile('.novellog.json', List<int>.filled(50, 68));
      writeProjectFile('.git/objects/pack', List<int>.filled(4096, 69));
      writeProjectFile('.novellog-save-001/序章.md', List<int>.filled(2048, 70));
      writeProjectFile(
        '.novellog-import-001/tmp.md',
        List<int>.filled(1024, 71),
      );

      final before = GitTransferSizeCalculator.captureWorktreeSnapshot(project);

      expect(before.keys.toSet(), {
        '序章.md',
        '設定/削除予定.md',
        '.novellog/graphs/main.graph.json',
        '.novellog.json',
      });
      expect(before['序章.md']?.size, 200);
      expect(before['.novellog/graphs/main.graph.json']?.size, 300);

      // 変更なしの場合は 0 バイトになります。
      expect(
        GitTransferSizeCalculator.measureSnapshotUpdateBytes(before, before),
        0,
      );

      // 既存ファイルの更新・新規相関図の追加・不要ファイルの削除をシミュレートします。
      writeProjectFile('序章.md', List<int>.filled(350, 72));
      writeProjectFile(
        '.novellog/graphs/sub.graph.json',
        List<int>.filled(450, 73),
      );
      File(p.join(project.path, '設定', '削除予定.md')).deleteSync();

      final after = GitTransferSizeCalculator.captureWorktreeSnapshot(project);
      final updatedBytes = GitTransferSizeCalculator.measureSnapshotUpdateBytes(
        before,
        after,
      );

      // 更新された序章 (350 B) + 新規相関図 (450 B) = 800 B になります。
      expect(updatedBytes, 800);
    },
  );

  test('captureWorktreeSnapshot はシンボリックリンクを含めません', () {
    final outsideFile = File(p.join(outside.path, '外部メモ.md'))
      ..writeAsBytesSync(List<int>.filled(300, 75));
    final link = Link(p.join(project.path, '外部リンク.md'));
    if (!_createLink(link, outsideFile.path)) return;

    writeProjectFile('本文.md', List<int>.filled(90, 76));

    final snapshot = GitTransferSizeCalculator.captureWorktreeSnapshot(project);
    expect(snapshot.keys.toSet(), {'本文.md'});
  });

  test('measureSnapshotUpdateBytes は同サイズでも更新時刻が変わったファイルを計測します', () {
    const before = {
      '第一章.md': (size: 120, modifiedMicros: 1000),
      '第二章.md': (size: 240, modifiedMicros: 2000),
    };
    const after = {
      '第一章.md': (size: 120, modifiedMicros: 3000),
      '第二章.md': (size: 240, modifiedMicros: 2000),
      '.novellog/graphs/main.layout.json': (size: 80, modifiedMicros: 4000),
    };

    expect(
      GitTransferSizeCalculator.measureSnapshotUpdateBytes(before, after),
      200,
    );
  });

  test('formatBytes は境界値を含めて読みやすい単位へ整形します', () {
    expect(GitTransferSizeCalculator.formatBytes(-10), '0 B');
    expect(GitTransferSizeCalculator.formatBytes(0), '0 B');
    expect(GitTransferSizeCalculator.formatBytes(840), '840 B');
    expect(GitTransferSizeCalculator.formatBytes(1023), '1023 B');
    expect(GitTransferSizeCalculator.formatBytes(1024), '1.0 KB');
    expect(GitTransferSizeCalculator.formatBytes(1536), '1.5 KB');
    expect(GitTransferSizeCalculator.formatBytes(18842), '18.4 KB');
    expect(GitTransferSizeCalculator.formatBytes(1048576), '1.0 MB');
    expect(GitTransferSizeCalculator.formatBytes(1258291), '1.2 MB');
    expect(GitTransferSizeCalculator.formatBytes(1073741824), '1.0 GB');
  });
}

bool _createLink(Link link, String target) {
  try {
    link.createSync(target);
    return true;
  } on FileSystemException {
    if (!Platform.isWindows) rethrow;
    markTestSkipped('この環境ではシンボリックリンクを作成できません。');
    return false;
  }
}
