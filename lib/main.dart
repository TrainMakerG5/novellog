import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'local_library.dart';
import 'ui/project_list_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  final library = LocalLibrary(documents)..cleanupInterruptedImports();
  runApp(NovellogApp(library: library));
}

/// Novellog アプリのルートウィジェットです。テーマ設定と言語構成を管理します。
class NovellogApp extends StatefulWidget {
  const NovellogApp({super.key, required this.library});

  final LocalLibrary library;

  @override
  State<NovellogApp> createState() => _NovellogAppState();
}

class _NovellogAppState extends State<NovellogApp> {
  late ThemeMode _theme = _loadInitialTheme();

  ThemeMode _loadInitialTheme() {
    final saved = widget.library.theme;
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => ThemeMode.system,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Novellog',
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff566952)),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff566952),
          brightness: Brightness.dark,
        ),
      ),
      themeMode: _theme,
      home: ProjectList(
        library: widget.library,
        theme: _theme,
        onThemeChanged: (mode) {
          widget.library.setTheme(mode.name);
          setState(() => _theme = mode);
        },
      ),
    );
  }
}
