import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novellog/design/app_preferences.dart';
import 'package:novellog/editor.dart';
import 'package:novellog/github/git_sync.dart';
import 'package:novellog/github/github_connection.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/main.dart';
import 'package:novellog/project/project_config.dart';
import 'package:novellog/ui/git_history_page.dart';
import 'package:novellog/ui/project_settings_page.dart';
import 'package:novellog/ui/workspace_session.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets('作品と原稿を作成し、保存後に開き直す', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-');
    addTearDown(() => root.deleteSync(recursive: true));
    await tester.pumpWidget(NovellogApp(library: LocalLibrary(root)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('プロジェクトを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '夜明けの記録');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ファイルを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '序章.md');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '庭に霧が降りた。');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('端末に保存済み'), findsOneWidget);
    expect(find.text('8 文字 · 1 行'), findsOneWidget);
    await tester.tap(find.text('原稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('序章'));
    await tester.pumpAndSettle();
    expect(find.text('庭に霧が降りた。'), findsOneWidget);
  });

  testWidgets('クローンした作品で変更を確認し、日時のメッセージでコミットする', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-git-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    Directory(p.join(project.path, '.git')).createSync();

    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var committed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['path'], project.path);
      switch (call.method) {
        case 'review':
          return {
            'branch': 'refs/heads/master',
            'head': 'base',
            'tree': 'reviewed-tree',
            'changes': [
              if (!committed) {'kind': 'modified', 'path': '原稿/序章.md'},
            ],
          };
        case 'commit':
          expect(call.arguments['head'], 'base');
          expect(call.arguments['tree'], 'reviewed-tree');
          expect(
            call.arguments['message'],
            matches(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$'),
          );
          expect(call.arguments['email'], 'novellog@localhost');
          committed = true;
          return null;
        default:
          fail('想定外の Git 操作です。');
      }
    });

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('夜明けの記録'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('履歴と同期'));
    await tester.pumpAndSettle();
    expect(find.text('原稿/序章.md'), findsOneWidget);
    await tester.tap(find.text('端末にコミット'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'コミット'));
    await tester.pumpAndSettle();
    expect(committed, isTrue);
    expect(find.text('コミットする変更はありません。'), findsOneWidget);
    expect(find.text('端末にコミットしました。'), findsOneWidget);
  });

  testWidgets('フォルダ作成・名前変更・移動・ごみ箱への削除と復元を行える', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-ops-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    library.createDraft(project, '冒頭.md').writeAsStringSync('霧が晴れる。');

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('夜明けの記録'));
    await tester.pumpAndSettle();

    // フォルダを作成します。
    await tester.tap(find.text('フォルダ構造'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('フォルダを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '原稿');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    final manuscriptFolder = find.widgetWithText(ListTile, '原稿');
    expect(manuscriptFolder, findsOneWidget);

    // ファイルを名前変更します。
    final draftTile = find.ancestor(
      of: find.text('冒頭.md'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: draftTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('名前を変更'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '第一章.md');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    // ファイルを「原稿」フォルダへ移動します。
    final renamedTile = find.ancestor(
      of: find.text('第一章.md'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: renamedTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('移動'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('原稿')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ここに移動'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsNothing);

    // 「原稿」フォルダを開き、削除キャンセルと削除確定を確認します。
    await tester.tap(manuscriptFolder);
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    final movedTile = find.ancestor(
      of: find.text('第一章.md'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: movedTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    await tester.tap(
      find.descendant(of: movedTile, matching: find.byTooltip('項目の操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除').last);
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsNothing);

    // プロジェクト一覧へ戻り、ごみ箱画面から復元します。
    await tester.tap(find.text('作品ルート'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('ごみ箱'));
    await tester.pumpAndSettle();
    expect(find.text('第一章.md'), findsOneWidget);

    await tester.tap(find.byTooltip('項目の操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('復元'));
    await tester.pumpAndSettle();
    expect(find.text('ごみ箱は空です。'), findsOneWidget);
    expect(
      File(p.join(project.path, '原稿', '第一章.md')).readAsStringSync(),
      '霧が晴れる。',
    );
  });

  testWidgets('テーマ切り替えとプロジェクトの名前変更・削除を行える', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-proj-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    library.createProject('夜明けの記録');

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('テーマ'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('ダーク'),
        matching: find.byType(CheckedPopupMenuItem<ThemeMode>),
      ),
    );
    await tester.pumpAndSettle();
    expect(library.theme, 'dark');

    await tester.tap(find.byTooltip('プロジェクトの操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('名前を変更'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '霧の記録');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(find.text('霧の記録'), findsOneWidget);

    await tester.tap(find.byTooltip('プロジェクトの操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除').last);
    await tester.pumpAndSettle();
    expect(find.text('霧の記録'), findsNothing);
    expect(library.trashItems(), hasLength(1));
  });

  testWidgets('不正な UTF-8 や混在改行ファイルは開かずにエラーを表示する', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-bad-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('検証用作品');
    File(
      p.join(project.path, '混在.txt'),
    ).writeAsBytesSync(utf8.encode('朝\n昼\r\n夜'));

    await tester.pumpWidget(NovellogApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('検証用作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('混在'));
    await tester.pumpAndSettle();

    expect(find.text('複数の改行コードが混在しています。'), findsOneWidget);
    expect(find.byType(DraftEditor), findsNothing);
  });

  testWidgets('IME の未確定文字を保存せず、選択範囲を保持し戻る操作を抑止する', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '本文.txt',
          draft: const Draft('', '\n', false),
          save: (_, text) => saved.add(text),
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    const composing = TextEditingValue(
      text: 'あさ',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump(const Duration(seconds: 1));
    expect(saved, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(find.text('入力を確定してから戻ってください。'), findsOneWidget);

    final committed = composing.copyWith(
      text: '朝',
      selection: const TextSelection.collapsed(offset: 1),
      composing: TextRange.empty,
    );
    tester.testTextInput.updateEditingValue(committed);
    await tester.pump(const Duration(milliseconds: 400));
    expect(saved, ['朝']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.value,
      committed,
    );
  });

  testWidgets('バックグラウンド移行時は待機中の編集を保存する', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '本文.txt',
          draft: const Draft('', '\n', false),
          save: (_, text) => saved.add(text),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '朝の光');
    expect(saved, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(saved, ['朝の光']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('保存に失敗した内容は画面に残り再試行できる', (tester) async {
    var fail = true;
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '本文.txt',
          draft: const Draft('', '\n', false),
          save: (_, text) {
            if (fail) throw const FileSystemException('書き込めません。');
            saved.add(text);
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '霧の庭');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(find.text('保存に失敗しました'), findsOneWidget);
    expect(find.text('霧の庭'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('再試行'));
    await tester.pump();
    expect(saved, ['霧の庭']);
  });

  testWidgets('保存失敗が続く場合も確認のうえで保存せずに戻れる', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => DraftEditor(
                      fileName: '本文.txt',
                      draft: const Draft('', '\n', false),
                      save: (_, _) => throw const FileSystemException('容量不足'),
                    ),
                  ),
                );
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '未保存の文');
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('変更を保存できませんでした'), findsOneWidget);
    await tester.tap(find.text('保存せずに戻る'));
    await tester.pumpAndSettle();
    expect(find.text('開く'), findsOneWidget);
  });

  testWidgets('コミット著者情報を永続化し、再表示時に引き継ぐ', (tester) async {
    final root = Directory.systemTemp.createTempSync('novellog-widget-author-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    Directory(p.join(project.path, '.git')).createSync();

    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final recordedAuthors = <({String name, String email})>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'review':
          return {
            'branch': 'refs/heads/master',
            'head': 'base',
            'tree': 'reviewed-tree',
            'changes': [
              {'kind': 'modified', 'path': '本文.txt'},
            ],
          };
        case 'commit':
          recordedAuthors.add((
            name: call.arguments['author'] as String,
            email: call.arguments['email'] as String,
          ));
          return null;
        default:
          fail('想定外の Git 操作です: ${call.method}');
      }
    });

    await tester.pumpWidget(
      MaterialApp(
        home: GitHistoryPage(library: library, project: project),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('端末にコミット'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Novellog'),
      '綾乃',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'novellog@localhost'),
      'ayano@example.com',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'コミット'));
    await tester.pumpAndSettle();

    expect(recordedAuthors, [(name: '綾乃', email: 'ayano@example.com')]);
    expect(library.gitAuthor, (name: '綾乃', email: 'ayano@example.com'));

    // 画面を開き直すと、保存した著者情報が初期値として表示されます。
    await tester.pumpWidget(
      MaterialApp(
        home: GitHistoryPage(
          key: UniqueKey(),
          library: library,
          project: project,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('端末にコミット'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '綾乃'), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'ayano@example.com'),
      findsOneWidget,
    );
  });

  testWidgets('GitHub と同期で未コミット変更のコミット後に Push する', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('novellog-widget-push-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    Directory(p.join(project.path, '.git')).createSync();

    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var committed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'review':
          return {
            'branch': 'refs/heads/master',
            'head': committed ? 'local-1' : 'base',
            'tree': 'reviewed-tree',
            'changes': [
              if (!committed) {'kind': 'added', 'path': '序章.md'},
            ],
          };
        case 'commit':
          committed = true;
          return null;
        default:
          fail('想定外の Git 操作です: ${call.method}');
      }
    });

    final transport = _FakeSyncTransport(
      onFetch: (_) async => const GitFetchResult(
        branch: 'master',
        head: 'local-1',
        remoteHead: 'base',
        ahead: 1,
        behind: 0,
      ),
    );
    final coordinator = await _buildSignedInCoordinator(transport);

    await tester.pumpWidget(
      MaterialApp(
        home: GitHistoryPage(
          library: library,
          project: project,
          syncCoordinator: coordinator,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('同期状態: 未同期'), findsOneWidget);

    await tester.tap(find.text('GitHub と同期'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('端末にコミット'),
      ),
      findsOneWidget,
    );

    // キャンセルすると同期は実行されません。
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(transport.pushCount, 0);

    // コミットを確定するとそのまま Push まで完了します。
    await tester.tap(find.text('GitHub と同期'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'コミット'));
    await tester.pumpAndSettle();

    expect(committed, isTrue);
    expect(transport.pushCount, 1);
    expect(find.text('同期状態: 同期済み'), findsOneWidget);
    expect(find.text('ローカルの変更をリモートへ送信しました。'), findsOneWidget);
  });

  testWidgets('fast-forward 完了後に新しい原稿が取り込まれ、開いている原稿も更新される', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('novellog-widget-ff-');
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    Directory(p.join(project.path, '.git')).createSync();
    final active = library.createDraft(project, '序章.md')
      ..writeAsStringSync('同期前');
    final prefs = AppPreferencesController(library);
    final session = WorkspaceSession(
      library: library,
      project: project,
      preferences: prefs,
    );
    addTearDown(prefs.dispose);
    addTearDown(session.dispose);
    expect(session.openDraft(active), isTrue);

    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'review');
      return {
        'branch': 'refs/heads/master',
        'head': 'base',
        'tree': 'reviewed-tree',
        'changes': const <Map<String, String>>[],
      };
    });

    final transport = _FakeSyncTransport(
      onFetch: (_) async => const GitFetchResult(
        branch: 'master',
        head: 'base',
        remoteHead: 'remote-1',
        ahead: 0,
        behind: 1,
      ),
      onFastForward: (projectDir) async {
        File(p.join(projectDir.path, '新章.md')).writeAsStringSync('新しい朝');
        active.writeAsStringSync('同期後');
      },
    );
    final coordinator = await _buildSignedInCoordinator(transport);

    await tester.pumpWidget(
      MaterialApp(
        home: GitHistoryPage(
          library: library,
          project: project,
          syncCoordinator: coordinator,
          onFastForwardCompleted: session.reloadAfterFastForward,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('GitHub と同期'));
    await tester.pumpAndSettle();

    expect(transport.fastForwardCount, 1);
    expect(session.activeDraft?.text, '同期後');
    expect(find.text('同期状態: 同期済み'), findsOneWidget);
    expect(find.text('リモートの変更を取り込みました。'), findsOneWidget);
    expect(File(p.join(project.path, '新章.md')).existsSync(), isTrue);
  });

  testWidgets('競合時は安全に停止し、先行・遅延件数と案内を表示する', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync(
      'novellog-widget-conflict-',
    );
    addTearDown(() => root.deleteSync(recursive: true));
    final library = LocalLibrary(root);
    final project = library.createProject('夜明けの記録');
    Directory(p.join(project.path, '.git')).createSync();

    const channel = MethodChannel('novellog/git');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'review');
      return {
        'branch': 'refs/heads/master',
        'head': 'local-2',
        'tree': 'reviewed-tree',
        'changes': const <Map<String, String>>[],
      };
    });

    final transport = _FakeSyncTransport(
      onFetch: (_) async => const GitFetchResult(
        branch: 'master',
        head: 'local-2',
        remoteHead: 'remote-1',
        ahead: 2,
        behind: 1,
      ),
    );
    final coordinator = await _buildSignedInCoordinator(transport);

    await tester.pumpWidget(
      MaterialApp(
        home: GitHistoryPage(
          library: library,
          project: project,
          syncCoordinator: coordinator,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('GitHub と同期'));
    await tester.pumpAndSettle();

    expect(transport.pushCount, 0);
    expect(transport.fastForwardCount, 0);
    expect(find.text('同期状態: 競合'), findsOneWidget);
    expect(find.text('先行 2 件 / 遅延 1 件'), findsOneWidget);
    expect(
      find.textContaining('PC や GitHub 上で変更を統合してから再同期してください。'),
      findsOneWidget,
    );
  });

  testWidgets('非埋め込み DraftEditor は保存失敗時にファイル切替を保留し、再試行成功後に遷移する', (
    tester,
  ) async {
    var shouldFailFirst = true;
    final savedFirst = <String>[];
    final savedSecond = <String>[];
    final blockedReasons = <String>[];
    var activeFile = '第一章.md';

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            final targetFile = activeFile;
            return Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => activeFile = '第二章.md'),
                  child: const Text('切替'),
                ),
                Expanded(
                  child: DraftEditor(
                    fileName: targetFile,
                    draft: targetFile == '第一章.md'
                        ? const Draft('第一章の本文', '\n', false)
                        : const Draft('第二章の本文', '\n', false),
                    save: (_, text) {
                      if (targetFile == '第一章.md') {
                        if (shouldFailFirst) {
                          throw const FileSystemException('容量不足');
                        }
                        savedFirst.add(text);
                      } else {
                        savedSecond.add(text);
                      }
                    },
                    onFileSwitchBlocked: blockedReasons.add,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 第一章を未保存のまま変更し、ファイル切替を試みます。
    await tester.enterText(find.byType(TextField), '第一章の未保存追記');
    await tester.pump();
    await tester.tap(find.text('切替'));
    await tester.pumpAndSettle();

    // 保存失敗により旧原稿と旧タイトルが保持され、切替保留が通知されます。
    expect(blockedReasons, hasLength(1));
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('第二章'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '第一章の未保存追記',
    );
    expect(find.text('再試行'), findsOneWidget);

    // 書き込みエラー解消後に再試行すると、旧原稿が保存されてから第二章へ遷移します。
    shouldFailFirst = false;
    await tester.tap(find.text('再試行'));
    await tester.pumpAndSettle();

    expect(savedFirst, ['第一章の未保存追記']);
    expect(savedSecond, isEmpty);
    expect(find.text('第二章'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '第二章の本文',
    );
  });

  testWidgets('DraftEditor の文字入力で Split View サイドパネルが再ビルドされない', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var sidePanelBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DraftEditor(
          fileName: '序章.md',
          draft: const Draft('初期', '\n', false),
          save: (_, _) {},
          sidePanelBuilder: (_) {
            sidePanelBuilds++;
            return const Center(child: Text('参照パネル本体'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 大画面の参照パネルを開きます。
    await tester.tap(find.byTooltip('資料'));
    await tester.pumpAndSettle();
    expect(find.text('参照パネル本体'), findsOneWidget);
    final buildsAfterOpen = sidePanelBuilds;

    // 本文を複数回入力してもサイドパネルは再ビルドされず、文字数表示だけ更新されます。
    await tester.enterText(find.byType(TextField), '初期の文章を追記');
    await tester.pump();
    await tester.enterText(find.byType(TextField), '初期の文章を追記さらに追加');
    await tester.pump(const Duration(milliseconds: 400));

    expect(sidePanelBuilds, buildsAfterOpen);
    expect(find.textContaining('13 文字'), findsOneWidget);
  });

  testWidgets(
    'ProjectSettingsPage は .novellog.json 読込失敗時に下部保存ボタンも無効化して上書きを防ぐ',
    (tester) async {
      final root = Directory.systemTemp.createTempSync(
        'novellog-settings-broken-',
      );
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('壊れた設定テスト');
      final configFile = File(p.join(project.path, ProjectConfig.fileName))
        ..writeAsStringSync('{broken-json');

      await tester.pumpWidget(
        MaterialApp(
          home: ProjectSettingsPage(library: library, project: project),
        ),
      );
      await tester.pumpAndSettle();

      // 上部の保存ボタンだけでなく、下部の「設定を保存」ボタンも無効化されています。
      final topSave = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '保存'),
      );
      expect(topSave.onPressed, isNull);

      final bottomSaveFinder = find.widgetWithText(FilledButton, '設定を保存');
      await tester.scrollUntilVisible(
        bottomSaveFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final bottomSave = tester.widget<FilledButton>(bottomSaveFinder);
      expect(bottomSave.onPressed, isNull);

      await tester.tap(bottomSaveFinder);
      await tester.pumpAndSettle();
      expect(configFile.readAsStringSync(), '{broken-json');
    },
  );

  testWidgets('非埋め込み DraftEditor は IME 変換中の保留切替を非アクティブ化で誤発火しない', (
    tester,
  ) async {
    var activeFile = '第一章.md';
    final blockedReasons = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            final targetFile = activeFile;
            return Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => activeFile = '第二章.md'),
                  child: const Text('切替'),
                ),
                Expanded(
                  child: DraftEditor(
                    fileName: targetFile,
                    draft: targetFile == '第一章.md'
                        ? const Draft('第一章', '\n', false)
                        : const Draft('第二章', '\n', false),
                    save: (_, _) {},
                    onFileSwitchBlocked: blockedReasons.add,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // IME 変換中状態を作り、その状態でファイル切替を要求します。
    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.value = const TextEditingValue(
      text: '第一章よあけ',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 3, end: 6),
    );
    await tester.pump();
    await tester.tap(find.text('切替'));
    await tester.pumpAndSettle();
    expect(blockedReasons, hasLength(1));
    expect(find.text('第一章'), findsOneWidget);

    // アプリが非アクティブになっても IME 変換中なら新バッファへ切り替わりません。
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('第一章'), findsOneWidget);
    expect(field.controller!.text, '第一章よあけ');
    expect(
      field.controller!.value.composing,
      const TextRange(start: 3, end: 6),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}

Future<GitSyncCoordinator> _buildSignedInCoordinator(
  GitSyncTransport transport,
) async {
  var now = DateTime.utc(2026, 12, 4, 12, 0);
  final connection = GitHubConnection(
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
          return http.Response(
            jsonEncode({
              'access_token': 'token-1',
              'refresh_token': 'refresh-1',
              'expires_in': 3600,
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
  final code = await connection.startSignIn();
  await connection.finishSignIn(code, cancelled: () => false);
  return GitSyncCoordinator(connection: connection, transport: transport);
}

class _FakeSyncTransport implements GitSyncTransport {
  _FakeSyncTransport({required this.onFetch, this.onFastForward});

  final Future<GitFetchResult> Function(Directory project) onFetch;
  final Future<void> Function(Directory project)? onFastForward;
  int pushCount = 0;
  int fastForwardCount = 0;

  @override
  Future<GitFetchResult> fetch({
    required Directory project,
    required String branch,
    required String token,
  }) => onFetch(project);

  @override
  Future<void> push({
    required Directory project,
    required String branch,
    required String head,
    required String token,
  }) async {
    pushCount++;
  }

  @override
  Future<void> fastForward({
    required Directory project,
    required String branch,
    required String head,
    required String target,
  }) async {
    fastForwardCount++;
    await onFastForward?.call(project);
  }
}
