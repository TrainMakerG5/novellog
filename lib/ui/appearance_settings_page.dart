import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/app_preferences.dart';
import '../design/novellog_components.dart';
import '../design/novellog_theme.dart';
import '../design/novellog_tokens.dart';
import 'dialogs.dart';

/// 外観テーマ・表示密度・本文組版・入力補助バーをライブプレビュー付きで調整する設定画面です。
class AppearanceSettingsPage extends StatefulWidget {
  /// 設定コントローラを指定して生成します。
  const AppearanceSettingsPage({
    super.key,
    required this.preferencesController,
  });

  /// 外観設定を管理・永続化するコントローラです。
  final AppPreferencesController preferencesController;

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  final NovellogThemeCache _previewThemeCache = NovellogThemeCache();
  double _lastLimitedMaxWidth = AppPreferences.defaultEditorMaxWidth;

  @override
  void initState() {
    super.initState();
    final currentWidth =
        widget.preferencesController.preferences.editorMaxWidth;
    if (currentWidth < AppPreferences.maxEditorMaxWidth) {
      _lastLimitedMaxWidth = currentWidth;
    }
    if (widget.preferencesController.systemAccentColor == null) {
      widget.preferencesController.refreshSystemAccentColor(
        fetcher: SystemThemeChannel.fetchAccentColor,
      );
    }
  }

  void _flushPreferencesWithFeedback() {
    showStorageError(context, widget.preferencesController.flush);
  }

  @override
  void dispose() {
    try {
      widget.preferencesController.flush();
    } on Object {
      // 破棄時の保存失敗で super.dispose() がスキップされないよう安全に抑止します。
    }
    super.dispose();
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
        final prefs = widget.preferencesController.preferences;
        final previewBrightness = _resolveBrightness(context, prefs.themeMode);
        final previewTheme = _previewThemeCache.resolve(
          brightness: previewBrightness,
          colorTheme: prefs.colorTheme,
          accentColor: prefs.accentColor,
          density: prefs.uiDensity,
          systemAccentColor: widget.preferencesController.systemAccentColor,
        );

        final maxPreviewHeight = math.max(
          140.0,
          math.min(230.0, MediaQuery.sizeOf(context).height * 0.34),
        );
        final isMaxWidthLimited =
            prefs.editorMaxWidth < AppPreferences.maxEditorMaxWidth;

        return Theme(
          data: previewTheme,
          child: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              final tokens = NovellogTokens.of(context);

              return Scaffold(
                appBar: AppBar(title: const Text('外観・執筆設定')),
                body: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 上部に固定されたライブプレビュー領域です。小画面でも溢れないよう高さを制限します。
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              border: Border(
                                bottom: BorderSide(
                                  color: tokens.hairlineBorder,
                                  width: 1,
                                ),
                              ),
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: maxPreviewHeight,
                              ),
                              child: SingleChildScrollView(
                                padding: EdgeInsets.all(tokens.spacing.md),
                                child: _PinnedLivePreview(preferences: prefs),
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: EdgeInsets.all(tokens.spacing.md),
                              children: [
                                NovellogSectionCard(
                                  title: 'テーマとカラー',
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '外観モード',
                                        style: theme.textTheme.labelLarge,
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
                                              onSelected: (_) => widget
                                                  .preferencesController
                                                  .setThemeMode(option.$1),
                                            ),
                                        ],
                                      ),
                                      SizedBox(height: tokens.spacing.md),
                                      Text(
                                        'カラーテーマ',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      Wrap(
                                        spacing: tokens.spacing.sm,
                                        runSpacing: tokens.spacing.sm,
                                        children: [
                                          for (final colorTheme
                                              in NovellogColorTheme.values)
                                            ChoiceChip(
                                              label: Text(colorTheme.label),
                                              selected:
                                                  prefs.colorTheme ==
                                                  colorTheme,
                                              onSelected: (_) {
                                                widget.preferencesController
                                                    .setColorTheme(colorTheme);
                                                if (colorTheme ==
                                                    NovellogColorTheme
                                                        .materialYou) {
                                                  widget.preferencesController
                                                      .refreshSystemAccentColor(
                                                        fetcher:
                                                            SystemThemeChannel
                                                                .fetchAccentColor,
                                                      );
                                                }
                                              },
                                            ),
                                        ],
                                      ),
                                      SizedBox(height: tokens.spacing.md),
                                      Text(
                                        'アクセントカラー',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      Wrap(
                                        spacing: tokens.spacing.sm,
                                        runSpacing: tokens.spacing.sm,
                                        children: [
                                          for (final accent
                                              in NovellogAccentColor.values)
                                            ChoiceChip(
                                              avatar: accent.seedColor != null
                                                  ? CircleAvatar(
                                                      backgroundColor:
                                                          accent.seedColor,
                                                      radius: 7,
                                                    )
                                                  : null,
                                              label: Text(accent.label),
                                              selected:
                                                  prefs.accentColor == accent,
                                              onSelected: (_) => widget
                                                  .preferencesController
                                                  .setAccentColor(accent),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: tokens.spacing.md),
                                NovellogSectionCard(
                                  title: '表示密度とナビゲーション',
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'UI 表示密度',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      Wrap(
                                        spacing: tokens.spacing.sm,
                                        runSpacing: tokens.spacing.sm,
                                        children: [
                                          for (final density
                                              in NovellogUiDensity.values)
                                            ChoiceChip(
                                              label: Text(density.label),
                                              selected:
                                                  prefs.uiDensity == density,
                                              onSelected: (_) => widget
                                                  .preferencesController
                                                  .setUiDensity(density),
                                            ),
                                        ],
                                      ),
                                      SizedBox(height: tokens.spacing.md),
                                      Text(
                                        '下部ナビゲーションのラベル',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      Wrap(
                                        spacing: tokens.spacing.sm,
                                        runSpacing: tokens.spacing.sm,
                                        children: [
                                          for (final visibility
                                              in NavLabelVisibility.values)
                                            ChoiceChip(
                                              label: Text(visibility.label),
                                              selected:
                                                  prefs.navLabelVisibility ==
                                                  visibility,
                                              onSelected: (_) => widget
                                                  .preferencesController
                                                  .setNavLabelVisibility(
                                                    visibility,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: tokens.spacing.md),
                                NovellogSectionCard(
                                  title: '本文組版',
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'フォント',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      Wrap(
                                        spacing: tokens.spacing.sm,
                                        runSpacing: tokens.spacing.sm,
                                        children: [
                                          for (final family
                                              in EditorFontFamily.values)
                                            ChoiceChip(
                                              label: Text(family.label),
                                              selected:
                                                  prefs.editorFontFamily ==
                                                  family,
                                              onSelected: (_) => widget
                                                  .preferencesController
                                                  .setEditorFontFamily(family),
                                            ),
                                        ],
                                      ),
                                      SizedBox(height: tokens.spacing.md),
                                      _LabeledSlider(
                                        label: '文字サイズ',
                                        valueLabel:
                                            '${prefs.editorFontSize.round()} pt',
                                        value: prefs.editorFontSize,
                                        min: AppPreferences.minEditorFontSize,
                                        max: AppPreferences.maxEditorFontSize,
                                        divisions: 11,
                                        onChanged: (value) => widget
                                            .preferencesController
                                            .setEditorFontSize(
                                              value,
                                              persist: false,
                                            ),
                                        onChangeEnd: (_) =>
                                            _flushPreferencesWithFeedback(),
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      _LabeledSlider(
                                        label: '行間',
                                        valueLabel: prefs.editorLineHeight
                                            .toStringAsFixed(2),
                                        value: prefs.editorLineHeight,
                                        min: AppPreferences.minEditorLineHeight,
                                        max: AppPreferences.maxEditorLineHeight,
                                        divisions: 8,
                                        onChanged: (value) => widget
                                            .preferencesController
                                            .setEditorLineHeight(
                                              value,
                                              persist: false,
                                            ),
                                        onChangeEnd: (_) =>
                                            _flushPreferencesWithFeedback(),
                                      ),
                                      SizedBox(height: tokens.spacing.md),
                                      Text(
                                        '左右余白',
                                        style: theme.textTheme.labelLarge,
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      Wrap(
                                        spacing: tokens.spacing.sm,
                                        runSpacing: tokens.spacing.sm,
                                        children: [
                                          for (final margin
                                              in EditorHorizontalMargin.values)
                                            ChoiceChip(
                                              label: Text(margin.label),
                                              selected:
                                                  prefs
                                                      .editorHorizontalMargin ==
                                                  margin,
                                              onSelected: (_) => widget
                                                  .preferencesController
                                                  .setEditorHorizontalMargin(
                                                    margin,
                                                  ),
                                            ),
                                        ],
                                      ),
                                      SizedBox(height: tokens.spacing.sm),
                                      SwitchListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('大画面で最大行幅を制限する'),
                                        subtitle: Text(
                                          isMaxWidthLimited
                                              ? '最大 ${prefs.editorMaxWidth.round()} dp に収めて読みやすくします'
                                              : '画面幅いっぱいに表示します',
                                        ),
                                        value: isMaxWidthLimited,
                                        onChanged: (enabled) {
                                          if (enabled) {
                                            final restored =
                                                _lastLimitedMaxWidth <
                                                    AppPreferences
                                                        .maxEditorMaxWidth
                                                ? _lastLimitedMaxWidth
                                                : AppPreferences
                                                      .defaultEditorMaxWidth;
                                            widget.preferencesController
                                                .setEditorMaxWidth(restored);
                                          } else {
                                            if (prefs.editorMaxWidth <
                                                AppPreferences
                                                    .maxEditorMaxWidth) {
                                              _lastLimitedMaxWidth =
                                                  prefs.editorMaxWidth;
                                            }
                                            widget.preferencesController
                                                .setEditorMaxWidth(
                                                  AppPreferences
                                                      .maxEditorMaxWidth,
                                                );
                                          }
                                        },
                                      ),
                                      if (isMaxWidthLimited)
                                        _LabeledSlider(
                                          label: '最大行幅',
                                          valueLabel:
                                              '${prefs.editorMaxWidth.round()} dp',
                                          value: prefs.editorMaxWidth,
                                          min: AppPreferences.minEditorMaxWidth,
                                          max: 960.0,
                                          divisions: 11,
                                          onChanged: (value) {
                                            _lastLimitedMaxWidth = value;
                                            widget.preferencesController
                                                .setEditorMaxWidth(
                                                  value,
                                                  persist: false,
                                                );
                                          },
                                          onChangeEnd: (_) =>
                                              _flushPreferencesWithFeedback(),
                                        ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: tokens.spacing.md),
                                NovellogSectionCard(
                                  title: '起動時の動作',
                                  child: SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('起動時に前回の続きを自動で開く'),
                                    subtitle: const Text(
                                      '最後に編集していた原稿があれば、起動直後に執筆画面を開きます',
                                    ),
                                    value: prefs.openLastDraftOnLaunch,
                                    onChanged: widget
                                        .preferencesController
                                        .setOpenLastDraftOnLaunch,
                                  ),
                                ),
                                SizedBox(height: tokens.spacing.md),
                                NovellogSectionCard(
                                  title: '入力補助バーの項目と並び順',
                                  subtitle: 'ハンドルをドラッグして並び替えできます',
                                  trailing: TextButton(
                                    onPressed: widget
                                        .preferencesController
                                        .resetMarkupTools,
                                    child: const Text('初期配置に戻す'),
                                  ),
                                  child: ReorderableListView.builder(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    buildDefaultDragHandles: false,
                                    itemCount: prefs.markupTools.length,
                                    onReorderItem: (oldIndex, newIndex) {
                                      final items = List<MarkupToolConfig>.from(
                                        prefs.markupTools,
                                      );
                                      if (oldIndex < 0 ||
                                          oldIndex >= items.length) {
                                        return;
                                      }
                                      final moved = items.removeAt(oldIndex);
                                      final clampedIndex = newIndex
                                          .clamp(0, items.length)
                                          .toInt();
                                      items.insert(clampedIndex, moved);
                                      widget.preferencesController
                                          .setMarkupTools(items);
                                    },
                                    itemBuilder: (context, index) {
                                      final tool = prefs.markupTools[index];
                                      return _MarkupToolRow(
                                        key: ValueKey(tool.item),
                                        index: index,
                                        config: tool,
                                        onToggle: (enabled) => widget
                                            .preferencesController
                                            .toggleMarkupTool(
                                              tool.item,
                                              enabled,
                                            ),
                                      );
                                    },
                                  ),
                                ),
                                SizedBox(height: tokens.spacing.lg),
                              ],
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

class _PinnedLivePreview extends StatelessWidget {
  const _PinnedLivePreview({required this.preferences});

  final AppPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: tokens.editorCanvas,
            borderRadius: tokens.radius.mediumBorderRadius,
            border: Border.all(color: tokens.hairlineBorder, width: 1),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: preferences.editorHorizontalMargin.horizontalPadding,
            vertical: tokens.spacing.sm + 2,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: preferences.editorMaxWidth),
              child: Text(
                '庭の石畳に朝霧が降りている。「まだ夜は明けないのか」と呟いた声が、白い空気へ静かに溶けた。',
                style: TextStyle(
                  fontFamily: preferences.editorFontFamily.fontFamily,
                  fontSize: preferences.editorFontSize,
                  height: preferences.editorLineHeight,
                  color: tokens.editorText,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: tokens.spacing.sm),
        DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: tokens.radius.mediumBorderRadius,
            border: Border.all(color: tokens.hairlineBorder, width: 1),
          ),
          child: ListTile(
            dense: preferences.uiDensity == NovellogUiDensity.compact,
            leading: Icon(
              Icons.menu_book_outlined,
              color: theme.colorScheme.primary,
            ),
            title: const Text('第一章　霧の朝'),
            subtitle: const Text('1,280 文字 · 更新済み'),
            trailing: const NovellogStatusBadge(
              label: '保存済み',
              kind: NovellogStatusKind.saved,
              compact: true,
            ),
          ),
        ),
      ],
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.onChangeEnd,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clampedValue = value.clamp(min, max).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: theme.textTheme.labelLarge),
            Text(
              valueLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        Slider(
          value: clampedValue,
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }
}

class _MarkupToolRow extends StatelessWidget {
  const _MarkupToolRow({
    super.key,
    required this.index,
    required this.config,
    required this.onToggle,
  });

  final int index;
  final MarkupToolConfig config;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 0.5),
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.spacing.minTapTarget),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: tokens.spacing.xs),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: SizedBox(
                  width: tokens.spacing.minTapTarget,
                  height: tokens.spacing.minTapTarget,
                  child: Icon(
                    Icons.drag_handle_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(minWidth: 44),
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.sm,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.subtleSurface,
                  borderRadius: tokens.radius.smallBorderRadius,
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                alignment: Alignment.center,
                child: Text(
                  config.item.label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              SizedBox(width: tokens.spacing.md),
              Expanded(
                child: Text(
                  config.item.description,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              SizedBox(width: tokens.spacing.sm),
              Switch(value: config.enabled, onChanged: onToggle),
            ],
          ),
        ),
      ),
    );
  }
}
