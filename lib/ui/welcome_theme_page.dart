import 'package:material_ui/material_ui.dart';

import '../design/app_preferences.dart';
import '../design/novellog_components.dart';
import '../design/novellog_theme.dart';
import '../design/novellog_tokens.dart';
import 'dialogs.dart';

/// 初回起動時に小説プレビュー付きでテーマと明暗モードを選択する画面です。
class WelcomeThemePage extends StatefulWidget {
  /// 設定コントローラと完了時コールバックを指定して生成します。
  const WelcomeThemePage({
    super.key,
    required this.preferencesController,
    this.onCompleted,
  });

  /// 外観設定を管理・永続化するコントローラです。
  final AppPreferencesController preferencesController;

  /// テーマ選択の確定またはスキップ後に呼び出されるコールバックです。
  final VoidCallback? onCompleted;

  @override
  State<WelcomeThemePage> createState() => _WelcomeThemePageState();
}

class _WelcomeThemePageState extends State<WelcomeThemePage> {
  NovellogColorTheme _colorTheme = NovellogColorTheme.paper;
  late ThemeMode _themeMode =
      widget.preferencesController.preferences.themeMode;
  @override
  void initState() {
    super.initState();
    _maybeRefreshSystemAccent();
  }

  void _maybeRefreshSystemAccent() {
    if (widget.preferencesController.systemAccentColor != null) return;
    widget.preferencesController.refreshSystemAccentColor(
      fetcher: SystemThemeChannel.fetchAccentColor,
    );
  }

  void _finish({required bool confirm}) {
    showStorageError(context, () {
      final controller = widget.preferencesController;
      controller.update(
        controller.preferences.copyWith(
          colorTheme: confirm ? _colorTheme : NovellogColorTheme.paper,
          themeMode: confirm ? _themeMode : controller.preferences.themeMode,
          themeInitialized: true,
        ),
      );
      if (widget.onCompleted != null) {
        widget.onCompleted!();
      } else if (ModalRoute.of(context)?.isFirst == false) {
        Navigator.of(context).maybePop(true);
      }
    });
  }

  Brightness _resolveBrightness(BuildContext context, ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.preferencesController,
      builder: (context, _) {
        final prefs = widget.preferencesController.preferences.copyWith(
          colorTheme: _colorTheme,
          themeMode: _themeMode,
        );
        final previewBrightness = _resolveBrightness(context, prefs.themeMode);
        final previewTheme = NovellogTheme.build(
          brightness: previewBrightness,
          colorTheme: prefs.colorTheme,
          accentColor: prefs.accentColor,
          density: prefs.uiDensity,
          systemAccentColor: widget.preferencesController.systemAccentColor,
        );

        return Theme(
          data: previewTheme,
          child: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              final tokens = NovellogTokens.of(context);

              return Scaffold(
                body: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.all(tokens.spacing.lg),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(height: tokens.spacing.sm),
                                  Text(
                                    'Novellog へようこそ',
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  SizedBox(height: tokens.spacing.xs),
                                  Text(
                                    '執筆に集中しやすい紙面と明暗を選べます。後からいつでも変更できます。',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  SizedBox(height: tokens.spacing.lg),
                                  _NovelPreviewCard(preferences: prefs),
                                  SizedBox(height: tokens.spacing.lg),
                                  Text(
                                    '外観モード',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(height: tokens.spacing.sm),
                                  Wrap(
                                    spacing: tokens.spacing.sm,
                                    runSpacing: tokens.spacing.sm,
                                    children: [
                                      for (final option in const [
                                        (ThemeMode.system, '端末に合わせる'),
                                        (ThemeMode.light, 'ライト'),
                                        (ThemeMode.dark, 'ダーク'),
                                      ])
                                        ChoiceChip(
                                          label: Text(option.$2),
                                          selected:
                                              prefs.themeMode == option.$1,
                                          onSelected: (_) => setState(
                                            () => _themeMode = option.$1,
                                          ),
                                        ),
                                    ],
                                  ),
                                  SizedBox(height: tokens.spacing.lg),
                                  Text(
                                    'カラーテーマ',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(height: tokens.spacing.sm),
                                  for (final colorTheme
                                      in NovellogColorTheme.values) ...[
                                    _ColorThemeOptionTile(
                                      colorTheme: colorTheme,
                                      brightness: previewBrightness,
                                      selected: prefs.colorTheme == colorTheme,
                                      systemAccentColor: widget
                                          .preferencesController
                                          .systemAccentColor,
                                      onTap: () {
                                        setState(
                                          () => _colorTheme = colorTheme,
                                        );
                                        if (colorTheme ==
                                            NovellogColorTheme.materialYou) {
                                          _maybeRefreshSystemAccent();
                                        }
                                      },
                                    ),
                                    SizedBox(height: tokens.spacing.sm),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              border: Border(
                                top: BorderSide(
                                  color: tokens.hairlineBorder,
                                  width: 1,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: tokens.spacing.lg,
                                vertical: tokens.spacing.md,
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: tokens.spacing.sm,
                                runSpacing: tokens.spacing.sm,
                                children: [
                                  TextButton(
                                    onPressed: () => _finish(confirm: false),
                                    child: const Text('あとで選ぶ'),
                                  ),
                                  FilledButton(
                                    onPressed: () => _finish(confirm: true),
                                    child: const Text('この外観で始める'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _NovelPreviewCard extends StatelessWidget {
  const _NovelPreviewCard({required this.preferences});

  final AppPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);

    return NovellogSectionCard(
      backgroundColor: tokens.editorCanvas,
      title: '夜明けの記録 › 序章',
      trailing: const NovellogStatusBadge(
        label: '自動保存済み',
        kind: NovellogStatusKind.saved,
        compact: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'よあけ',
            style: TextStyle(
              fontFamily: preferences.editorFontFamily.fontFamily,
              fontSize: 10,
              color: tokens.editorRubyText,
              height: 1.1,
            ),
          ),
          Text(
            '夜明け前の石畳に、薄い霧が降りていた。\n'
            '「まだ、書斎の灯りがついているんですね」\n'
            '頁をめくる音だけが、静かな部屋に響いた。',
            style: TextStyle(
              fontFamily: preferences.editorFontFamily.fontFamily,
              fontSize: preferences.editorFontSize,
              height: preferences.editorLineHeight,
              color: tokens.editorText,
            ),
          ),
          SizedBox(height: tokens.spacing.sm),
          Text(
            'テーマ: ${preferences.colorTheme.label}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorThemeOptionTile extends StatelessWidget {
  const _ColorThemeOptionTile({
    required this.colorTheme,
    required this.brightness,
    required this.selected,
    required this.systemAccentColor,
    required this.onTap,
  });

  final NovellogColorTheme colorTheme;
  final Brightness brightness;
  final bool selected;
  final Color? systemAccentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final swatchTheme = NovellogTheme.build(
      brightness: brightness,
      colorTheme: colorTheme,
      accentColor: NovellogAccentColor.themeDefault,
      density: NovellogUiDensity.standard,
      systemAccentColor: systemAccentColor,
    );
    final swatchTokens = swatchTheme.extension<NovellogTokens>()!;

    return Material(
      color: selected
          ? theme.colorScheme.secondaryContainer
          : tokens.cardSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: tokens.radius.mediumBorderRadius,
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : tokens.hairlineBorder,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.spacing.minTapTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacing.md,
              vertical: tokens.spacing.sm + 2,
            ),
            child: Row(
              children: [
                _ThemeSwatchPreview(
                  canvas: swatchTokens.editorCanvas,
                  accent: swatchTheme.colorScheme.primary,
                  border: swatchTokens.hairlineBorder,
                ),
                SizedBox(width: tokens.spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: tokens.spacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            colorTheme.label,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (colorTheme == NovellogColorTheme.paper)
                            const NovellogStatusBadge(
                              label: '既定',
                              kind: NovellogStatusKind.info,
                              compact: true,
                            ),
                        ],
                      ),
                      SizedBox(height: tokens.spacing.xs),
                      Text(
                        colorTheme.description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: tokens.spacing.sm),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSwatchPreview extends StatelessWidget {
  const _ThemeSwatchPreview({
    required this.canvas,
    required this.accent,
    required this.border,
  });

  final Color canvas;
  final Color accent;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border, width: 1),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
      ),
    );
  }
}
