import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novellog/analytics/word_count_log.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/ui/git_history_page.dart';
import 'package:novellog/ui/word_count_chart_page.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WordCountLog', () {
    test('プロジェクト外に JSON を保存し、書記素単位で文字数を集計する', () {
      final root = Directory.systemTemp.createTempSync('novellog-wc-root-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('夜明けの記録');
      final chapterDir = library.createFolder(project, '第一章');

      // BOM 付き CRLF、Markdown、絵文字（書記素 1 文字）を含めます。
      File(
        p.join(project.path, '序章.txt'),
      ).writeAsBytesSync([239, 187, 191, ...utf8.encode('朝\r\n昼🇯🇵')]);
      File(p.join(chapterDir.path, '本文.md')).writeAsStringSync('霧が晴れる。');
      File(p.join(project.path, '補足.markdown')).writeAsStringSync('メモ');
      // 隠しフォルダ・非原稿・不正 UTF-8 は除外・無視されます。
      Directory(p.join(project.path, '.git')).createSync();
      File(p.join(project.path, '.git', 'HEAD.txt')).writeAsStringSync('無視');
      File(p.join(project.path, '.hidden.md')).writeAsStringSync('隠し');
      File(p.join(project.path, '図版.png')).writeAsBytesSync([0, 1, 2, 3]);
      File(p.join(project.path, '破損.txt')).writeAsBytesSync([0xFF, 0xFE]);

      final log = WordCountLog(root, now: () => DateTime(2026, 12, 7, 9, 0));
      final total = log.recordDirectorySnapshot(project);

      // 「朝」「昼」「🇯🇵」=3、「霧が晴れる。」=6、「メモ」=2 -> 合計 11 文字です。
      expect(total, 11);
      expect(
        File(p.join(root.path, 'word_count_log.json')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(project.path, 'word_count_log.json')).existsSync(),
        isFalse,
      );
      expect(log.snapshots(project), {'2026-12-07': 11});
    });

    test('日別増減と 7 日・30 日・全期間の推移および破損 JSON 復旧を扱う', () {
      final root = Directory.systemTemp.createTempSync('novellog-wc-series-');
      addTearDown(() => root.deleteSync(recursive: true));
      final project = Directory(p.join(root.path, 'projects', '星灯り'))
        ..createSync(recursive: true);

      final log = WordCountLog(root);
      // 11月30日に 1000 文字、12月5日に 1500 文字、12月7日に 2200 文字を記録します。
      log.recordSnapshot(project, 1000, date: DateTime(2026, 11, 30));
      log.recordSnapshot(project, 1500, date: DateTime(2026, 12, 5));
      log.recordSnapshot(project, 2100, date: DateTime(2026, 12, 7));
      log.recordSnapshot(project, 2200, date: DateTime(2026, 12, 7));

      final asOf = DateTime(2026, 12, 7);
      final seven = log.series(project, WordCountPeriod.sevenDays, asOf: asOf);
      expect(seven, hasLength(7));
      expect(seven.first.date, DateTime(2026, 12, 1));
      expect(seven.first.totalCharacters, 1000);
      expect(seven.first.delta, 0);
      // 12月5日の増減は +500、12月7日の増減は +700 です。
      expect(seven[4].date, DateTime(2026, 12, 5));
      expect(seven[4].delta, 500);
      expect(seven.last.date, DateTime(2026, 12, 7));
      expect(seven.last.totalCharacters, 2200);
      expect(seven.last.delta, 700);

      final thirty = log.series(
        project,
        WordCountPeriod.thirtyDays,
        asOf: asOf,
      );
      expect(thirty, hasLength(30));
      expect(thirty.first.totalCharacters, 0);

      final all = log.series(project, WordCountPeriod.allTime, asOf: asOf);
      expect(all, hasLength(8));
      expect(all.first.date, DateTime(2026, 11, 30));
      expect(all.first.delta, 0);

      final summary = log.summary(project, asOf: asOf);
      expect(summary.totalCharacters, 2200);
      expect(summary.todayDelta, 700);
      expect(summary.sevenDayAverageDelta, closeTo((500 + 700) / 7.0, 0.001));

      // JSON が破損していても例外を出さず空として扱います。
      File(
        p.join(root.path, 'word_count_log.json'),
      ).writeAsStringSync('{broken');
      expect(log.snapshots(project), isEmpty);
      expect(log.series(project, WordCountPeriod.allTime, asOf: asOf), isEmpty);
    });
  });

  group('WordCountChartPage', () {
    testWidgets('サマリーカード、期間切り替え、グラフ種別切り替え、再集計が動作する', (tester) async {
      final root = Directory.systemTemp.createTempSync('novellog-wc-page-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('夜明けの記録');
      File(p.join(project.path, '本文.txt')).writeAsStringSync('新しい朝が来た。');

      final asOf = DateTime(2026, 12, 7);
      final log = WordCountLog(root, now: () => asOf);
      log.recordSnapshot(project, 1000, date: DateTime(2026, 12, 5));
      log.recordSnapshot(project, 1450, date: DateTime(2026, 12, 7));

      await tester.pumpWidget(
        MaterialApp(
          home: WordCountChartPage(
            wordCountLog: log,
            project: project,
            projectTitle: '夜明けの記録',
            asOf: asOf,
            recordOnOpen: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('夜明けの記録 の文字数推移'), findsOneWidget);
      expect(find.text('1,450 文字'), findsOneWidget);
      expect(find.text('+450 文字'), findsOneWidget);
      expect(find.text('+64.3 文字/日'), findsOneWidget);

      final chartFinder = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is WordCountChartPainter,
      );

      await tester.tap(find.text('30日'));
      await tester.pumpAndSettle();
      var paint = tester.widget<CustomPaint>(chartFinder);
      var painter = paint.painter! as WordCountChartPainter;
      expect(painter.points, hasLength(30));

      await tester.tap(find.text('全期間'));
      await tester.pumpAndSettle();
      paint = tester.widget<CustomPaint>(chartFinder);
      painter = paint.painter! as WordCountChartPainter;
      expect(painter.points, hasLength(3));

      await tester.tap(find.text('日別増減'));
      await tester.pumpAndSettle();
      paint = tester.widget<CustomPaint>(chartFinder);
      painter = paint.painter! as WordCountChartPainter;
      expect(painter.mode, WordCountChartMode.bar);

      // 再集計ボタンでディレクトリ実文字数（8 文字）へ更新されます。
      await tester.tap(find.byTooltip('最新の文字数を集計'));
      await tester.pumpAndSettle();
      expect(find.text('8 文字'), findsOneWidget);
    });
  });

  group('GitHistoryPage コミット履歴と差分', () {
    testWidgets('コミット履歴タブで一覧を取得し、コミット差分と作業ツリー差分を開ける', (tester) async {
      final root = Directory.systemTemp.createTempSync('novellog-git-diff-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('夜明けの記録');
      Directory(p.join(project.path, '.git')).createSync();

      const channel = MethodChannel('novellog/git');
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final diffCalls = <String?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'review':
            return {
              'branch': 'refs/heads/master',
              'head': 'abc1234567890',
              'tree': 'tree-1',
              'changes': [
                {'kind': 'modified', 'path': '第一章.md'},
                {'kind': 'added', 'path': '挿絵.png'},
              ],
            };
          case 'log':
            return [
              {
                'oid': 'abc1234567890abcdef',
                'timestamp': 1765065600,
                'author': '綾乃',
                'summary': '第一章の冒頭を加筆',
              },
            ];
          case 'diff':
            final oid = call.arguments['commitOid'] as String?;
            diffCalls.add(oid);
            if (oid == null) {
              return {
                'truncated': false,
                'files': [
                  {
                    'path': '第一章.md',
                    'kind': 'modified',
                    'isBinary': false,
                    'lines': [
                      {
                        'kind': 'context',
                        'oldLineNumber': 1,
                        'newLineNumber': 1,
                        'content': '夜明け前。',
                      },
                      {
                        'kind': 'deleted',
                        'oldLineNumber': 2,
                        'newLineNumber': -1,
                        'content': '霧が出ていた。',
                      },
                      {
                        'kind': 'added',
                        'oldLineNumber': -1,
                        'newLineNumber': 2,
                        'content': '深い霧が立ち込めていた。',
                      },
                    ],
                  },
                  {
                    'path': '挿絵.png',
                    'kind': 'added',
                    'isBinary': true,
                    'lines': const <Map<String, Object?>>[],
                  },
                ],
              };
            }
            return {
              'truncated': true,
              'files': [
                {
                  'path': '第一章.md',
                  'kind': 'modified',
                  'isBinary': false,
                  'lines': [
                    {
                      'kind': 'added',
                      'oldLineNumber': -1,
                      'newLineNumber': 1,
                      'content': '夜明け前。',
                    },
                  ],
                },
                {
                  'path': '表紙.png',
                  'kind': 'added',
                  'isBinary': true,
                  'lines': const <Map<String, Object?>>[],
                },
              ],
            };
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

      // 変更一覧のファイルをタップすると作業ツリー差分画面が開きます。
      await tester.tap(find.text('第一章.md'));
      await tester.pumpAndSettle();
      expect(diffCalls, [null]);
      expect(find.text('深い霧が立ち込めていた。'), findsOneWidget);
      expect(find.text('霧が出ていた。'), findsOneWidget);
      // focusPath で絞り込まれているため、別ファイルは表示されません。
      expect(find.text('挿絵.png'), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // 「コミット履歴」タブへ切り替えると log() が呼ばれます。
      await tester.tap(find.text('コミット履歴'));
      await tester.pumpAndSettle();
      expect(find.text('第一章の冒頭を加筆'), findsOneWidget);
      expect(find.textContaining('綾乃'), findsOneWidget);
      expect(find.textContaining('abc1234'), findsOneWidget);

      // コミットをタップするとコミット差分画面が開き、省略バナーとバイナリ案内が表示されます。
      await tester.tap(find.text('第一章の冒頭を加筆'));
      await tester.pumpAndSettle();
      expect(diffCalls, [null, 'abc1234567890abcdef']);
      expect(find.text('差分が大きいため一部を省略して表示しています。'), findsOneWidget);
      expect(find.text('表紙.png'), findsOneWidget);
      expect(find.text('バイナリファイルのため差分を表示できません。'), findsOneWidget);
    });
  });
}
