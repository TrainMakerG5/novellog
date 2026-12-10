import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novellog/design/app_preferences.dart';
import 'package:novellog/design/novellog_components.dart';
import 'package:novellog/design/novellog_theme.dart';
import 'package:novellog/design/novellog_tokens.dart';
import 'package:novellog/local_library.dart';
import 'package:path/path.dart' as p;

void main() {
  group('NovellogTheme と NovellogTokens', () {
    test('全 5 テーマ × ライト/ダーク × 3 密度で有効な ThemeData とトークンを生成する', () {
      for (final colorTheme in NovellogColorTheme.values) {
        for (final brightness in Brightness.values) {
          for (final density in NovellogUiDensity.values) {
            final theme = NovellogTheme.build(
              brightness: brightness,
              colorTheme: colorTheme,
              accentColor: NovellogAccentColor.themeDefault,
              density: density,
              systemAccentColor: const Color(0xFF2B6CB0),
            );

            expect(theme.useMaterial3, isTrue);
            expect(theme.brightness, brightness);
            expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
            expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
            expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
            expect(theme.bottomSheetTheme.surfaceTintColor, Colors.transparent);

            final tokens = theme.extension<NovellogTokens>();
            expect(tokens, isNotNull);
            expect(tokens!.spacing.minTapTarget, greaterThanOrEqualTo(44.0));
            expect(tokens.radius.small, 6.0);
            expect(tokens.radius.medium, 10.0);
            expect(tokens.radius.large, 14.0);
            expect(tokens.radius.sheet, 16.0);

            expect(
              tokens.graphPalette.keys,
              containsAll(NovellogGraphPaletteKey.values),
            );
            for (final key in NovellogGraphPaletteKey.values) {
              final palette = tokens.graphColor(key);
              expect(palette.foreground, isNot(palette.background));
            }
          }
        }
      }
    });

    test('OLED ダークは純黒背景を使い、Material You は端末アクセント色を反映する', () {
      final oledDark = NovellogTheme.build(
        brightness: Brightness.dark,
        colorTheme: NovellogColorTheme.oled,
        accentColor: NovellogAccentColor.themeDefault,
        density: NovellogUiDensity.compact,
      );
      final oledTokens = oledDark.extension<NovellogTokens>()!;
      expect(oledDark.colorScheme.surface, const Color(0xFF000000));
      expect(oledTokens.editorCanvas, const Color(0xFF000000));
      expect(oledTokens.spacing.minTapTarget, 44.0);

      final dynamicWithSystem = NovellogTheme.build(
        brightness: Brightness.light,
        colorTheme: NovellogColorTheme.materialYou,
        accentColor: NovellogAccentColor.themeDefault,
        density: NovellogUiDensity.standard,
        systemAccentColor: const Color(0xFFB3261E),
      );
      final dynamicDefault = NovellogTheme.build(
        brightness: Brightness.light,
        colorTheme: NovellogColorTheme.materialYou,
        accentColor: NovellogAccentColor.themeDefault,
        density: NovellogUiDensity.standard,
      );
      expect(
        dynamicWithSystem.colorScheme.primary,
        isNot(dynamicDefault.colorScheme.primary),
      );
    });

    test('NovellogTokens.lerp が全トークンを滑らかに補間し最小タップ領域を維持する', () {
      final lightTokens = NovellogTheme.build(
        brightness: Brightness.light,
        colorTheme: NovellogColorTheme.paper,
        accentColor: NovellogAccentColor.forest,
        density: NovellogUiDensity.compact,
      ).extension<NovellogTokens>()!;
      final darkTokens = NovellogTheme.build(
        brightness: Brightness.dark,
        colorTheme: NovellogColorTheme.midnight,
        accentColor: NovellogAccentColor.crimson,
        density: NovellogUiDensity.comfortable,
      ).extension<NovellogTokens>()!;

      final mid = lightTokens.lerp(darkTokens, 0.5);
      expect(mid.spacing.minTapTarget, greaterThanOrEqualTo(44.0));
      expect(mid.graphPalette.length, NovellogGraphPaletteKey.values.length);
    });
  });

  group('SystemThemeChannel', () {
    test('未実装環境では null を返し、チャネル応答時は Color を返す', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('novellog/system_theme');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      expect(await SystemThemeChannel.fetchAccentColor(), isNull);

      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getSystemAccentColor');
        return 0xFF3E6B48;
      });
      expect(
        await SystemThemeChannel.fetchAccentColor(),
        const Color(0xFF3E6B48),
      );

      messenger.setMockMethodCallHandler(channel, (_) async => null);
      expect(await SystemThemeChannel.fetchAccentColor(), isNull);
    });
  });

  group('AppPreferences と LocalLibrary 後方互換性', () {
    late Directory root;
    late LocalLibrary library;

    setUp(() {
      root = Directory.systemTemp.createTempSync('novellog-design-prefs-');
      library = LocalLibrary(root);
    });

    tearDown(() => root.deleteSync(recursive: true));

    test('既定値では Paper・標準密度・themeInitialized=false が選ばれる', () {
      final controller = AppPreferencesController(library);
      final prefs = controller.preferences;

      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.colorTheme, NovellogColorTheme.paper);
      expect(prefs.accentColor, NovellogAccentColor.themeDefault);
      expect(prefs.uiDensity, NovellogUiDensity.standard);
      expect(prefs.navLabelVisibility, NavLabelVisibility.always);
      expect(prefs.editorFontFamily, EditorFontFamily.sans);
      expect(prefs.editorFontFamily.fontFamily, isNull);
      expect(prefs.editorFontSize, 17.0);
      expect(prefs.editorLineHeight, 1.75);
      expect(prefs.editorHorizontalMargin, EditorHorizontalMargin.normal);
      expect(prefs.themeInitialized, isFalse);
      expect(prefs.openLastDraftOnLaunch, isFalse);
      expect(prefs.lastOpenedDraft, isNull);
      expect(prefs.enabledMarkupTools, [
        MarkupToolItem.ruby,
        MarkupToolItem.bouten,
        MarkupToolItem.cornerBrackets,
        MarkupToolItem.ellipsis,
        MarkupToolItem.dash,
      ]);
    });

    test('既存の library.theme や gitAuthor・recent と後方互換で共存・同期する', () {
      final project = library.createProject('霧の書庫');
      library.markOpened(project);
      library.setGitAuthor(name: 'テスト執筆者', email: 'writer@example.com');
      library.setTheme('dark');

      final controller = AppPreferencesController(library);
      expect(controller.preferences.themeMode, ThemeMode.dark);

      controller.setThemeMode(ThemeMode.light);
      controller.setColorTheme(NovellogColorTheme.midnight);
      controller.markThemeInitialized();

      expect(library.theme, 'light');
      expect(library.gitAuthor, (name: 'テスト執筆者', email: 'writer@example.com'));
      expect(library.projects().map((d) => p.basename(d.path)), ['霧の書庫']);

      // 旧 API 経由でテーマ変更された場合も構造化設定側と同期されます。
      library.setTheme('dark');
      controller.reload();
      expect(controller.preferences.themeMode, ThemeMode.dark);
    });

    test('全設定項目と LastOpenedDraft が永続化ラウンドトリップできる', () {
      final controller = AppPreferencesController(library);
      var notifiedCount = 0;
      controller.addListener(() => notifiedCount++);

      const draft = LastOpenedDraft(
        projectFolderName: '星屑の手帖',
        relativeFilePath: '本文/第一章.md',
        cursorOffset: 128,
        scrollOffset: 240.5,
        updatedAtIso: '2026-12-09T12:30:00Z',
      );

      controller.setThemeMode(ThemeMode.dark);
      controller.setColorTheme(NovellogColorTheme.graphite);
      controller.setAccentColor(NovellogAccentColor.crimson);
      controller.setUiDensity(NovellogUiDensity.compact);
      controller.setNavLabelVisibility(NavLabelVisibility.selectedOnly);
      controller.setEditorFontFamily(EditorFontFamily.serif);
      controller.setEditorFontSize(20.0);
      controller.setEditorLineHeight(2.0);
      controller.setEditorHorizontalMargin(EditorHorizontalMargin.wide);
      controller.setEditorMaxWidth(840.0);
      controller.toggleMarkupTool(MarkupToolItem.doubleBrackets, true);
      controller.reorderMarkupTool(5, 0);
      controller.markThemeInitialized();
      controller.setOpenLastDraftOnLaunch(true);
      controller.setLastOpenedDraft(draft);

      expect(notifiedCount, greaterThan(0));

      final reloaded = AppPreferencesController(LocalLibrary(root)).preferences;
      expect(reloaded.themeMode, ThemeMode.dark);
      expect(reloaded.colorTheme, NovellogColorTheme.graphite);
      expect(reloaded.accentColor, NovellogAccentColor.crimson);
      expect(reloaded.uiDensity, NovellogUiDensity.compact);
      expect(reloaded.navLabelVisibility, NavLabelVisibility.selectedOnly);
      expect(reloaded.editorFontFamily, EditorFontFamily.serif);
      expect(reloaded.editorFontFamily.fontFamily, 'serif');
      expect(reloaded.editorFontSize, 20.0);
      expect(reloaded.editorLineHeight, 2.0);
      expect(reloaded.editorHorizontalMargin, EditorHorizontalMargin.wide);
      expect(reloaded.editorMaxWidth, 840.0);
      expect(reloaded.themeInitialized, isTrue);
      expect(reloaded.openLastDraftOnLaunch, isTrue);
      expect(reloaded.lastOpenedDraft, draft);
      expect(reloaded.enabledMarkupTools.first, MarkupToolItem.doubleBrackets);
      expect(reloaded.markupTools.length, MarkupToolItem.values.length);

      controller.clearLastOpenedDraft();
      expect(
        AppPreferencesController(
          LocalLibrary(root),
        ).preferences.lastOpenedDraft,
        isNull,
      );

      controller.resetMarkupTools();
      expect(controller.preferences.enabledMarkupTools, [
        MarkupToolItem.ruby,
        MarkupToolItem.bouten,
        MarkupToolItem.cornerBrackets,
        MarkupToolItem.ellipsis,
        MarkupToolItem.dash,
      ]);
    });

    test('破損 JSON・範囲外数値・不正な LastOpenedDraft パスを安全に拒否・フォールバックする', () {
      File(p.join(root.path, 'preferences.json')).writeAsStringSync('{不正JSON');
      expect(library.readAppSettings(), isEmpty);
      expect(AppPreferencesController(library).preferences, AppPreferences());

      File(p.join(root.path, 'preferences.json')).writeAsStringSync(
        jsonEncode({
          'appSettings': {
            'themeMode': 'unknown_mode',
            'colorTheme': 999,
            'editorFontSize': 100.0,
            'editorLineHeight': 0.5,
            'editorMaxWidth': 99999,
            'markupTools': [
              {'id': 'nonexistent_tool', 'enabled': true},
              {'id': 'ruby', 'enabled': false},
              {'id': 'ruby', 'enabled': true},
            ],
            'lastOpenedDraft': {
              'projectFolderName': '../outside',
              'relativeFilePath': '本文/序章.md',
              'cursorOffset': -5,
              'scrollOffset': -10,
            },
          },
        }),
      );

      final parsed = AppPreferencesController(library).preferences;
      expect(parsed.themeMode, ThemeMode.system);
      expect(parsed.colorTheme, NovellogColorTheme.paper);
      expect(parsed.editorFontSize, AppPreferences.maxEditorFontSize);
      expect(parsed.editorLineHeight, AppPreferences.minEditorLineHeight);
      expect(parsed.editorMaxWidth, AppPreferences.maxEditorMaxWidth);
      expect(parsed.lastOpenedDraft, isNull);
      expect(parsed.markupTools.length, MarkupToolItem.values.length);
      expect(parsed.enabledMarkupTools, isNot(contains(MarkupToolItem.ruby)));

      expect(
        LastOpenedDraft.fromJson({
          'projectFolderName': '星屑の手帖',
          'relativeFilePath': '../../secret.txt',
          'updatedAtIso': '2026-12-09T00:00:00Z',
        }),
        isNull,
      );
    });
  });

  group('共通コンポーネントウィジェット', () {
    testWidgets('小型画面と文字拡大 1.8x でもオーバーフローせず操作できる', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var cardTapped = false;
      var retryTapped = false;
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: NovellogTheme.build(
            brightness: Brightness.light,
            colorTheme: NovellogColorTheme.paper,
            accentColor: NovellogAccentColor.themeDefault,
            density: NovellogUiDensity.compact,
          ),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.8)),
              child: child!,
            );
          },
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NovellogSectionCard(
                    title: '前回の続きを書く',
                    subtitle: '夜明けの記録 / 序章',
                    trailing: const NovellogStatusBadge(
                      label: '自動保存済み',
                      kind: NovellogStatusKind.saved,
                      compact: true,
                    ),
                    onTap: () => cardTapped = true,
                    child: const Text('霧の降りた石畳の上で、物語は静かに動き始めた。'),
                  ),
                  const SizedBox(height: 12),
                  NovellogErrorBanner(
                    title: '同期エラー',
                    message: '接続を確認してからもう一度お試しください。',
                    actionLabel: '再試行',
                    onAction: () => retryTapped = true,
                    onDismiss: () => dismissed = true,
                  ),
                  const SizedBox(height: 12),
                  const NovellogEmptyState(
                    icon: Icons.menu_book_outlined,
                    title: 'まだ原稿がありません',
                    message: '右下のボタンから最初の章を作成できます。',
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('前回の続きを書く'), findsOneWidget);
      expect(find.text('自動保存済み'), findsOneWidget);
      expect(find.text('まだ原稿がありません'), findsOneWidget);

      await tester.tap(find.text('前回の続きを書く'));
      await tester.tap(find.text('再試行'));
      await tester.tap(find.byTooltip('閉じる'));
      expect(cardTapped, isTrue);
      expect(retryTapped, isTrue);
      expect(dismissed, isTrue);
    });
  });

  group('テーマキャッシュとスライダー永続化分離', () {
    late Directory root;
    late LocalLibrary library;

    setUp(() {
      root = Directory.systemTemp.createTempSync('novellog-theme-cache-');
      library = LocalLibrary(root);
    });

    tearDown(() => root.deleteSync(recursive: true));

    test('テーマ無関係な設定変更では themeListenable が発火せず、ThemeData キャッシュが再利用される', () {
      final controller = AppPreferencesController(library);
      addTearDown(controller.dispose);

      var themeNotifyCount = 0;
      controller.themeListenable.addListener(() => themeNotifyCount++);

      final cache = NovellogThemeCache();
      final light1 = cache.resolve(
        brightness: Brightness.light,
        colorTheme: controller.preferences.colorTheme,
        accentColor: controller.preferences.accentColor,
        density: controller.preferences.uiDensity,
        systemAccentColor: controller.systemAccentColor,
      );

      // 文字サイズや前回原稿の更新ではテーマ通知が走りません。
      controller.setEditorFontSize(20.0);
      controller.setEditorLineHeight(2.0);
      controller.setLastOpenedDraft(
        const LastOpenedDraft(
          projectFolderName: '星屑',
          relativeFilePath: '序章.md',
          updatedAtIso: '2026-12-10T00:00:00Z',
        ),
      );
      expect(themeNotifyCount, 0);

      final light2 = cache.resolve(
        brightness: Brightness.light,
        colorTheme: controller.preferences.colorTheme,
        accentColor: controller.preferences.accentColor,
        density: controller.preferences.uiDensity,
        systemAccentColor: controller.systemAccentColor,
      );
      expect(identical(light1, light2), isTrue);

      // カラーテーマ変更時はテーマ通知が発火し、新しい ThemeData が構築されます。
      controller.setColorTheme(NovellogColorTheme.midnight);
      expect(themeNotifyCount, 1);
      final light3 = cache.resolve(
        brightness: Brightness.light,
        colorTheme: controller.preferences.colorTheme,
        accentColor: controller.preferences.accentColor,
        density: controller.preferences.uiDensity,
        systemAccentColor: controller.systemAccentColor,
      );
      expect(identical(light1, light3), isFalse);
    });

    test('persist: false の連続更新ではディスク書き込みを遅延し、flush() で永続化する', () {
      final controller = AppPreferencesController(
        library,
        saveDebounceDelay: const Duration(seconds: 30),
      );
      addTearDown(controller.dispose);

      final prefsFile = File(p.join(root.path, 'preferences.json'));
      expect(prefsFile.existsSync(), isFalse);

      // スライダードラッグ相当の連続更新ではメモリのみ反映されます。
      controller.setEditorFontSize(18.0, persist: false);
      controller.setEditorFontSize(19.0, persist: false);
      controller.setEditorFontSize(21.0, persist: false);
      expect(controller.preferences.editorFontSize, 21.0);
      expect(controller.hasPendingWrite, isTrue);
      expect(prefsFile.existsSync(), isFalse);

      // 操作終了の flush() で 1 回だけディスクへ書き出されます。
      controller.flush();
      expect(controller.hasPendingWrite, isFalse);
      expect(prefsFile.existsSync(), isTrue);
      expect(library.readAppSettings()['editorFontSize'], 21.0);
    });
  });
}
