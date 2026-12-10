import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'design/app_preferences.dart';
import 'design/novellog_theme.dart';
import 'local_library.dart';
import 'ui/project_list_page.dart';
import 'ui/welcome_theme_page.dart';

Future<void> main({bool enableFirstLaunchThemePicker = true}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  final library = LocalLibrary(documents)..cleanupInterruptedImports();
  runApp(
    NovellogApp(
      library: library,
      enableFirstLaunchThemePicker: enableFirstLaunchThemePicker,
    ),
  );
}

/// Novellog アプリの設定、テーマ、初回起動の導線を管理します。
class NovellogApp extends StatefulWidget {
  const NovellogApp({
    super.key,
    required this.library,
    this.enableFirstLaunchThemePicker = false,
  });

  final LocalLibrary library;
  final bool enableFirstLaunchThemePicker;

  @override
  State<NovellogApp> createState() => _NovellogAppState();
}

class _NovellogAppState extends State<NovellogApp> {
  late final AppPreferencesController _controller;
  final NovellogThemeCache _themeCache = NovellogThemeCache();

  @override
  void initState() {
    super.initState();
    _controller = AppPreferencesController(widget.library);
    _controller.refreshSystemAccentColor(
      fetcher: SystemThemeChannel.fetchAccentColor,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemeSignature>(
      valueListenable: _controller.themeListenable,
      builder: (context, themeState, _) {
        ThemeData theme(Brightness brightness) => _themeCache.resolve(
          brightness: brightness,
          colorTheme: themeState.colorTheme,
          accentColor: themeState.accentColor,
          density: themeState.uiDensity,
          systemAccentColor: themeState.systemAccentColor,
        );

        return MaterialApp(
          title: 'Novellog',
          locale: const Locale('ja'),
          supportedLocales: const [Locale('ja')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          themeMode: themeState.themeMode,
          home:
              widget.enableFirstLaunchThemePicker &&
                  !themeState.themeInitialized
              ? WelcomeThemePage(preferencesController: _controller)
              : ProjectList(
                  library: widget.library,
                  theme: themeState.themeMode,
                  onThemeChanged: _controller.setThemeMode,
                  preferencesController: _controller,
                ),
        );
      },
    );
  }
}
