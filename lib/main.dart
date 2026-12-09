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
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final prefs = _controller.preferences;
        ThemeData theme(Brightness brightness) => NovellogTheme.build(
          brightness: brightness,
          colorTheme: prefs.colorTheme,
          accentColor: prefs.accentColor,
          density: prefs.uiDensity,
          systemAccentColor: _controller.systemAccentColor,
        );

        return MaterialApp(
          title: 'Novellog',
          locale: const Locale('ja'),
          supportedLocales: const [Locale('ja')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          themeMode: prefs.themeMode,
          home: widget.enableFirstLaunchThemePicker && !prefs.themeInitialized
              ? WelcomeThemePage(preferencesController: _controller)
              : ProjectList(
                  library: widget.library,
                  theme: prefs.themeMode,
                  onThemeChanged: _controller.setThemeMode,
                  preferencesController: _controller,
                ),
        );
      },
    );
  }
}
