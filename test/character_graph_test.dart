import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novellog/analytics/character_graph.dart';
import 'package:novellog/local_library.dart';
import 'package:novellog/project/project_config.dart';
import 'package:novellog/ui/character_graph_page.dart';
import 'package:path/path.dart' as p;

void main() {
  group('CharacterGraphAnalyzer - 人物抽出', () {
    test('登場人物フォルダが存在しない場合は空の結果を返す', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-missing-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('星影の街');
      final store = CustomRelationStore(library.root);
      final analyzer = CharacterGraphAnalyzer(relationStore: store);

      final data = analyzer.analyze(project);
      expect(data.hasCharactersDirectory, isFalse);
      expect(data.charactersDirectoryPath, isNull);
      expect(data.nodes, isEmpty);
      expect(data.edges, isEmpty);
      expect(data.isEmpty, isTrue);
    });

    test('登場人物フォルダが空の場合は存在フラグのみ真でノード空を返す', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-empty-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('星影の街');
      Directory(p.join(project.path, '登場人物')).createSync();
      final store = CustomRelationStore(library.root);
      final analyzer = CharacterGraphAnalyzer(relationStore: store);

      final data = analyzer.analyze(project);
      expect(data.hasCharactersDirectory, isTrue);
      expect(data.charactersDirectoryPath, '登場人物');
      expect(data.nodes, isEmpty);
    });

    test('先頭見出し・ファイル名・別名/呼び名・概要を抽出し隠しファイルや不正UTF-8を無視する', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-extract-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('夜明けの書架');
      final charsDir = Directory(p.join(project.path, 'キャスト'))..createSync();
      const ProjectConfig(
        directories: {DirectoryRole.characters: 'キャスト'},
      ).save(project);

      File(p.join(charsDir.path, 'ren.md')).writeAsStringSync(
        '\uFEFF# 朝霧 蓮\n'
        '別名: 蓮、あさぎり / 朝霧蓮\n'
        '- 呼び名： れんくん, 蓮\n'
        '\n'
        '古書店で働く主人公。\n'
        '記憶の手がかりを探している。\n',
      );
      File(p.join(charsDir.path, '白石雫.txt')).writeAsStringSync(
        '呼び名: 雫、しずく\n'
        '図書館の司書。冷静な性格。\n',
      );
      File(p.join(charsDir.path, '.hidden.md')).writeAsStringSync('# 隠し人物');
      File(p.join(charsDir.path, 'memo.png')).writeAsBytesSync([0, 1, 2, 3]);
      File(p.join(charsDir.path, 'broken.txt')).writeAsBytesSync([0xff, 0xfe]);

      final extracted = CharacterGraphAnalyzer.extractCharacters(project);
      expect(extracted, hasLength(2));

      final ren = extracted.firstWhere((c) => c.id == 'ren.md');
      expect(ren.name, '朝霧 蓮');
      expect(ren.relativePath, 'キャスト/ren.md');
      expect(ren.aliases, ['蓮', 'あさぎり', '朝霧蓮', 'れんくん']);
      expect(ren.summary, '古書店で働く主人公。\n記憶の手がかりを探している。');

      final shizuku = extracted.firstWhere((c) => c.id == '白石雫.txt');
      expect(shizuku.name, '白石雫');
      expect(shizuku.aliases, ['雫', 'しずく']);
      expect(shizuku.summary, '図書館の司書。冷静な性格。');
    });
  });

  group('CharacterGraphAnalyzer - 登場回数・共起・フォールバック', () {
    test('本文フォルダ内の登場回数・登場ファイル・段落単位共起を集計し部分一致の二重計上を防ぐ', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-cooccur-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('雨音ノート');
      final charsDir = Directory(p.join(project.path, '登場人物'))..createSync();
      final bodyDir = Directory(p.join(project.path, '本文'))..createSync();
      final plotDir = Directory(p.join(project.path, 'プロット'))..createSync();

      File(
        p.join(charsDir.path, '朝霧蓮.md'),
      ).writeAsStringSync('# 朝霧蓮\n別名: 蓮\n主人公。');
      File(
        p.join(charsDir.path, '白石雫.md'),
      ).writeAsStringSync('# 白石雫\n別名: 雫\n司書。');
      File(
        p.join(charsDir.path, '黒川蓮司.md'),
      ).writeAsStringSync('# 黒川蓮司\n別名: 蓮司\n刑事。');

      File(p.join(bodyDir.path, '第一章.md')).writeAsStringSync(
        '朝霧蓮と雫は駅で合流した。\n'
        '「急ごう」と蓮は言った。雫もうなずいた。\n'
        '\n'
        '少し遅れて黒川蓮司が到着した。\n'
        '蓮司は手帳を開いた。\n',
      );
      File(
        p.join(bodyDir.path, '第二章.txt'),
      ).writeAsStringSync('翌日、蓮と雫は再び書庫を訪れた。\n');
      // プロットフォルダは本文集計から除外されるべきです。
      File(
        p.join(plotDir.path, '構成.md'),
      ).writeAsStringSync('朝霧蓮と白石雫と黒川蓮司の対決。\n');

      final store = CustomRelationStore(library.root);
      final analyzer = CharacterGraphAnalyzer(relationStore: store);
      final data = analyzer.analyze(project);

      expect(data.scannedManuscriptCount, 2);

      final ren = data.findNode('朝霧蓮.md')!;
      final shizuku = data.findNode('白石雫.md')!;
      final renji = data.findNode('黒川蓮司.md')!;

      // 黒川蓮司・蓮司の出現が「蓮」として誤カウントされないことを検証します。
      expect(ren.mentionCount, 3);
      expect(ren.appearingFiles.map((f) => f.relativePath), [
        '本文/第一章.md',
        '本文/第二章.txt',
      ]);
      expect(shizuku.mentionCount, 3);
      expect(renji.mentionCount, 2);

      expect(data.edges, hasLength(1));
      final edge = data.edges.single;
      expect(edge.connects('朝霧蓮.md'), isTrue);
      expect(edge.connects('白石雫.md'), isTrue);
      // 第一章の空行なし 2 行は 1 段落として集計され、第二章と合わせて共起 2 回になります。
      expect(edge.coOccurrenceCount, 2);
      expect(edge.strength, 1.0);
      expect(edge.isAutoDetected, isTrue);
      expect(edge.isCustom, isFalse);
    });

    test('本文フォルダがない場合はプロジェクト直下を走査しつつ設定資料等を除外する', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-fallback-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('霧の駅');
      final charsDir = Directory(p.join(project.path, '登場人物'))..createSync();
      final refsDir = Directory(p.join(project.path, '設定資料'))..createSync();

      File(p.join(charsDir.path, '葵.md')).writeAsStringSync('星野葵\n記憶を失った少女。');
      File(p.join(charsDir.path, '湊.md')).writeAsStringSync('駅員。');
      File(p.join(refsDir.path, '駅メモ.md')).writeAsStringSync('葵と湊の設定。');
      File(p.join(project.path, '序章.txt')).writeAsStringSync('葵は湊に切符を渡した。\n');

      final store = CustomRelationStore(library.root);
      final data = CharacterGraphAnalyzer(
        relationStore: store,
      ).analyze(project);

      expect(data.scannedManuscriptCount, 1);
      expect(data.findNode('葵.md')!.mentionCount, 1);
      expect(data.findNode('湊.md')!.mentionCount, 1);
      expect(data.edges.single.coOccurrenceCount, 1);
    });
  });

  group('CustomRelationStore - 永続化と統合', () {
    test('カスタム関係をプロジェクト外 JSON に保存・更新・削除し共起エッジと統合できる', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-store-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('双子の時計台');
      final charsDir = Directory(p.join(project.path, '登場人物'))..createSync();
      final bodyDir = Directory(p.join(project.path, '本文'))..createSync();

      File(p.join(charsDir.path, 'a.md')).writeAsStringSync('# 蒼\n兄。');
      File(p.join(charsDir.path, 'b.md')).writeAsStringSync('# 茜\n妹。');
      File(p.join(charsDir.path, 'c.md')).writeAsStringSync('# 翠\n時計技師。');
      File(p.join(bodyDir.path, '01.txt')).writeAsStringSync('蒼と茜は鐘を見上げた。\n');

      final store = CustomRelationStore(library.root);
      final rel1 = store.addRelation(
        project,
        source: 'a.md',
        target: 'b.md',
        label: '双子の兄妹',
        directed: false,
      );
      final rel2 = store.addRelation(
        project,
        source: 'c.md',
        target: 'a.md',
        label: '弟子入り',
        directed: true,
      );

      // プロジェクトフォルダ内には保存されず、アプリメタデータ領域に保存されます。
      expect(
        File(
          p.join(library.root.path, 'character_relations.json'),
        ).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(project.path, 'character_relations.json')).existsSync(),
        isFalse,
      );

      final analyzer = CharacterGraphAnalyzer(relationStore: store);
      var data = analyzer.analyze(project);
      expect(data.edges, hasLength(2));

      final mergedCoOccur = data.edges.firstWhere(
        (e) => e.customRelationId == rel1.id,
      );
      expect(mergedCoOccur.label, '双子の兄妹');
      expect(mergedCoOccur.coOccurrenceCount, 1);
      expect(mergedCoOccur.directed, isFalse);

      final customOnly = data.edges.firstWhere(
        (e) => e.customRelationId == rel2.id,
      );
      expect(customOnly.source, 'c.md');
      expect(customOnly.target, 'a.md');
      expect(customOnly.label, '弟子入り');
      expect(customOnly.directed, isTrue);
      expect(customOnly.coOccurrenceCount, 0);
      expect(customOnly.strength, greaterThan(0.0));

      // 更新と削除の動作を検証します。
      store.updateRelation(
        project,
        rel2.copyWith(label: '師弟', directed: false),
      );
      expect(store.removeRelation(project, rel1.id), isTrue);

      data = analyzer.analyze(project);
      expect(data.edges, hasLength(2));
      // カスタム関係が削除されたペアには自動共起エッジのみが残ります。
      final autoRemaining = data.edges.firstWhere(
        (e) => e.connects('a.md') && e.connects('b.md'),
      );
      expect(autoRemaining.isCustom, isFalse);
      expect(autoRemaining.coOccurrenceCount, 1);

      final updatedEdge = data.edges.firstWhere(
        (e) => e.customRelationId == rel2.id,
      );
      expect(updatedEdge.label, '師弟');
      expect(updatedEdge.directed, isFalse);
    });

    test('不正入力や破損 JSON を安全に処理する', () {
      final root = Directory.systemTemp.createTempSync('novellog-cg-invalid-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('検証作品');
      final store = CustomRelationStore(library.root);

      expect(
        () => store.addRelation(
          project,
          source: 'a.md',
          target: 'a.md',
          label: '自己参照',
        ),
        throwsA(isA<CharacterGraphException>()),
      );
      expect(
        () => store.addRelation(
          project,
          source: 'a.md',
          target: 'b.md',
          label: '   ',
        ),
        throwsA(isA<CharacterGraphException>()),
      );

      File(
        p.join(library.root.path, 'character_relations.json'),
      ).writeAsStringSync('{ broken json');
      expect(store.loadForProject(project), isEmpty);
    });
  });

  group('CharacterGraphLayout - 決定性と収束性', () {
    test('同一入力かつ異なるノード順でも完全に同一の正規化座標を返し、ノードが重ならない', () {
      final edges = [
        (source: 'a', target: 'b', strength: 1.0),
        (source: 'b', target: 'c', strength: 0.8),
        (source: 'c', target: 'a', strength: 0.6),
        (source: 'd', target: 'e', strength: 0.9),
      ];

      final first = CharacterGraphLayout.compute(
        nodeIds: ['a', 'b', 'c', 'd', 'e'],
        edges: edges,
      );
      final second = CharacterGraphLayout.compute(
        nodeIds: ['e', 'c', 'a', 'd', 'b'],
        edges: edges,
      );

      expect(first, hasLength(5));
      for (var i = 0; i < first.length; i++) {
        expect(first[i].id, second[i].id);
        expect(first[i].x, second[i].x);
        expect(first[i].y, second[i].y);
        expect(first[i].x.isFinite, isTrue);
        expect(first[i].y.isFinite, isTrue);
        expect(first[i].x, inInclusiveRange(0.12, 0.88));
        expect(first[i].y, inInclusiveRange(0.12, 0.88));
      }

      var minPairDist = double.infinity;
      for (var i = 0; i < first.length; i++) {
        for (var j = i + 1; j < first.length; j++) {
          final dx = first[i].x - first[j].x;
          final dy = first[i].y - first[j].y;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist < minPairDist) minPairDist = dist;
        }
      }
      expect(minPairDist, greaterThan(0.12));

      // 単一ノードは中央に配置されます。
      final single = CharacterGraphLayout.compute(
        nodeIds: ['solo'],
        edges: const [],
      );
      expect(single.single.x, 0.5);
      expect(single.single.y, 0.5);
    });

    test('反復を重ねると配置が収束し、接続されたノード同士が近づく', () {
      final edges = [
        (source: 'a1', target: 'a2', strength: 1.0),
        (source: 'b1', target: 'b2', strength: 1.0),
      ];
      final iter40 = CharacterGraphLayout.compute(
        nodeIds: ['a1', 'a2', 'b1', 'b2'],
        edges: edges,
        iterations: 40,
      );
      final iter80 = CharacterGraphLayout.compute(
        nodeIds: ['a1', 'a2', 'b1', 'b2'],
        edges: edges,
        iterations: 80,
      );
      final iter120 = CharacterGraphLayout.compute(
        nodeIds: ['a1', 'a2', 'b1', 'b2'],
        edges: edges,
        iterations: 120,
      );

      double maxDelta(
        List<({String id, double x, double y})> p1,
        List<({String id, double x, double y})> p2,
      ) {
        var maxD = 0.0;
        for (var i = 0; i < p1.length; i++) {
          final d = math.sqrt(
            math.pow(p1[i].x - p2[i].x, 2) + math.pow(p1[i].y - p2[i].y, 2),
          );
          if (d > maxD) maxD = d;
        }
        return maxD;
      }

      // 冷却により終盤の座標変化が縮小していくことを確認します。
      expect(
        maxDelta(iter80, iter120),
        lessThanOrEqualTo(maxDelta(iter40, iter80) + 1e-6),
      );

      final byId = {for (final n in iter80) n.id: n};
      double dist(String u, String v) => math.sqrt(
        math.pow(byId[u]!.x - byId[v]!.x, 2) +
            math.pow(byId[u]!.y - byId[v]!.y, 2),
      );
      expect(dist('a1', 'a2'), lessThan(dist('a1', 'b1')));
      expect(dist('b1', 'b2'), lessThan(dist('a2', 'b2')));
    });
  });

  group('CharacterGraphPage - ウィジェットテスト', () {
    testWidgets('登場人物フォルダ未作成時と空フォルダ時に案内ガイドを表示する', (tester) async {
      final root = Directory.systemTemp.createTempSync('novellog-cg-ui-empty-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('夜明けの記録');

      await tester.pumpWidget(
        MaterialApp(
          home: CharacterGraphPage(library: library, project: project),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('登場人物フォルダが見つかりません'), findsOneWidget);
      expect(find.text('人物ファイルの書き方例'), findsOneWidget);

      Directory(p.join(project.path, '登場人物')).createSync();
      await tester.tap(find.text('再読み込み'));
      await tester.pumpAndSettle();

      expect(find.text('登場人物ファイルがまだありません'), findsOneWidget);
    });

    testWidgets('ノードタップで詳細シートを開き、カスタム関係の追加・編集・削除ができる', (tester) async {
      final root = Directory.systemTemp.createTempSync('novellog-cg-ui-graph-');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = LocalLibrary(root);
      final project = library.createProject('夜明けの記録');
      final charsDir = Directory(p.join(project.path, '登場人物'))..createSync();
      final bodyDir = Directory(p.join(project.path, '本文'))..createSync();

      File(
        p.join(charsDir.path, 'ren.md'),
      ).writeAsStringSync('# 朝霧 蓮\n別名: 蓮\n古書店で働く青年。');
      File(
        p.join(charsDir.path, 'shizuku.md'),
      ).writeAsStringSync('# 白石 雫\n別名: 雫\n図書館の司書。');
      File(
        p.join(bodyDir.path, '第一章.md'),
      ).writeAsStringSync('朝霧 蓮は書架の前で白石 雫と出会った。\n蓮は本を差し出した。\n');

      await tester.pumpWidget(
        MaterialApp(
          home: CharacterGraphPage(library: library, project: project),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InteractiveViewer), findsOneWidget);
      final graphPaintFinder = find.descendant(
        of: find.byType(InteractiveViewer),
        matching: find.byType(CustomPaint),
      );
      expect(graphPaintFinder, findsOneWidget);
      expect(find.text('登場人物 2人 · 関係 1件（原稿 1件）'), findsOneWidget);

      // カスタム関係を追加します。
      await tester.tap(find.byTooltip('関係を追加'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '相棒');
      await tester.tap(find.text('向きのある関係'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final store = CustomRelationStore(library.root);
      expect(store.loadForProject(project), hasLength(1));
      expect(store.loadForProject(project).single.label, '相棒');
      expect(store.loadForProject(project).single.directed, isTrue);

      // ノードの位置を計算してタップし、詳細ボトムシートを確認します。
      final analyzed = CharacterGraphAnalyzer(
        relationStore: store,
      ).analyze(project);
      final renNode = analyzed.nodes.firstWhere(
        (n) => n.character.name == '朝霧 蓮',
      );
      final renderBox = tester.renderObject<RenderBox>(graphPaintFinder);
      final canvasSize = renderBox.size;
      const canvasPadding = 56.0;
      final tapLocal = Offset(
        canvasPadding + renNode.x * (canvasSize.width - canvasPadding * 2),
        canvasPadding + renNode.y * (canvasSize.height - canvasPadding * 2),
      );
      await tester.tapAt(renderBox.localToGlobal(tapLocal));
      await tester.pumpAndSettle();

      expect(find.text('朝霧 蓮'), findsOneWidget);
      expect(find.text('別名: 蓮'), findsOneWidget);
      expect(find.text('登場回数: 2 回'), findsOneWidget);
      expect(find.text('古書店で働く青年。'), findsOneWidget);
      expect(find.text('本文/第一章.md'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('白石 雫'), findsOneWidget);
      expect(find.textContaining('関係: 相棒'), findsOneWidget);

      // ボトムシートから関係を編集します。
      await tester.tap(find.byTooltip('関係を編集'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '幼馴染');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(store.loadForProject(project).single.label, '幼馴染');

      // 再度ノードをタップして削除します。
      await tester.tapAt(renderBox.localToGlobal(tapLocal));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.textContaining('関係: 幼馴染'), findsOneWidget);

      await tester.tap(find.byTooltip('関係を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '削除'));
      await tester.pumpAndSettle();
      expect(store.loadForProject(project), isEmpty);
    });
  });
}
