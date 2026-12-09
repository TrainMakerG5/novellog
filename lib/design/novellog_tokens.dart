import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'app_preferences.dart';

/// 相関図のノードおよびエッジで使用する 8 種類のセマンティックカラーキーです。
enum NovellogGraphPaletteKey {
  forest('森林'),
  indigo('藍鉄'),
  crimson('臙脂'),
  amber('琥珀'),
  violet('紫苑'),
  teal('青磁'),
  rose('薔薇'),
  slate('石盤');

  const NovellogGraphPaletteKey(this.label);

  /// 設定シート等で表示する色名です。
  final String label;
}

/// 相関図の 1 パレット色に対する前景色・背景色・境界線色の組を保持します。
@immutable
class NovellogGraphColorSet {
  /// 前景色・背景色・境界線色を指定して生成します。
  const NovellogGraphColorSet({
    required this.foreground,
    required this.background,
    required this.border,
  });

  /// ノードラベルやアイコン、エッジ線に使用する視認性の高い色です。
  final Color foreground;

  /// ノード本体やバッジの塗りに使用する落ち着いた背景色です。
  final Color background;

  /// ノード外枠や強調線に使用する境界線色です。
  final Color border;

  /// 2 つのパレット色セットを線形補間します。
  static NovellogGraphColorSet lerp(
    NovellogGraphColorSet a,
    NovellogGraphColorSet b,
    double t,
  ) {
    return NovellogGraphColorSet(
      foreground: Color.lerp(a.foreground, b.foreground, t) ?? a.foreground,
      background: Color.lerp(a.background, b.background, t) ?? a.background,
      border: Color.lerp(a.border, b.border, t) ?? a.border,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NovellogGraphColorSet &&
        other.foreground == foreground &&
        other.background == background &&
        other.border == border;
  }

  @override
  int get hashCode => Object.hash(foreground, background, border);
}

/// Git 差分表示で使用する追加・削除行の背景色と文字色の組を保持します。
@immutable
class NovellogDiffColors {
  /// 追加行・削除行それぞれの背景色と前景色を指定して生成します。
  const NovellogDiffColors({
    required this.addedBackground,
    required this.addedForeground,
    required this.deletedBackground,
    required this.deletedForeground,
  });

  /// 明暗に応じた標準的な差分カラーを生成します。
  factory NovellogDiffColors.forBrightness(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const NovellogDiffColors(
        addedBackground: Color(0xFF163520),
        addedForeground: Color(0xFFA8E6BA),
        deletedBackground: Color(0xFF3E191B),
        deletedForeground: Color(0xFFF3B2B5),
      );
    }
    return const NovellogDiffColors(
      addedBackground: Color(0xFFE8F8EC),
      addedForeground: Color(0xFF14532D),
      deletedBackground: Color(0xFFFDECEC),
      deletedForeground: Color(0xFF7F1D1D),
    );
  }

  /// 追加行の背景色です。
  final Color addedBackground;

  /// 追加行の文字・接頭辞色です。
  final Color addedForeground;

  /// 削除行の背景色です。
  final Color deletedBackground;

  /// 削除行の文字・接頭辞色です。
  final Color deletedForeground;

  /// 2 つの差分カラーセットを線形補間します。
  static NovellogDiffColors lerp(
    NovellogDiffColors a,
    NovellogDiffColors b,
    double t,
  ) {
    return NovellogDiffColors(
      addedBackground:
          Color.lerp(a.addedBackground, b.addedBackground, t) ??
          a.addedBackground,
      addedForeground:
          Color.lerp(a.addedForeground, b.addedForeground, t) ??
          a.addedForeground,
      deletedBackground:
          Color.lerp(a.deletedBackground, b.deletedBackground, t) ??
          a.deletedBackground,
      deletedForeground:
          Color.lerp(a.deletedForeground, b.deletedForeground, t) ??
          a.deletedForeground,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NovellogDiffColors &&
        other.addedBackground == addedBackground &&
        other.addedForeground == addedForeground &&
        other.deletedBackground == deletedBackground &&
        other.deletedForeground == deletedForeground;
  }

  @override
  int get hashCode => Object.hash(
    addedBackground,
    addedForeground,
    deletedBackground,
    deletedForeground,
  );
}

/// 保存・編集・同期・競合・エラー状態を表すセマンティックカラー群です。
@immutable
class NovellogStatusColors {
  /// 各状態に対応する色を指定して生成します。
  const NovellogStatusColors({
    required this.saved,
    required this.editing,
    required this.unsynced,
    required this.conflict,
    required this.error,
  });

  /// 明暗に応じた標準的なステータスカラーを生成します。
  factory NovellogStatusColors.forBrightness(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const NovellogStatusColors(
        saved: Color(0xFF81C784),
        editing: Color(0xFF8BB3E8),
        unsynced: Color(0xFFE5B567),
        conflict: Color(0xFFFFA764),
        error: Color(0xFFF28B82),
      );
    }
    return const NovellogStatusColors(
      saved: Color(0xFF2E6B3E),
      editing: Color(0xFF2F5E9E),
      unsynced: Color(0xFFA66618),
      conflict: Color(0xFFB84D14),
      error: Color(0xFFB3261E),
    );
  }

  /// 端末へ保存済み（または同期完了）を示す色です。
  final Color saved;

  /// 編集中・保存待機中を示す色です。
  final Color editing;

  /// 未コミットや未送信の変更がある状態を示す色です。
  final Color unsynced;

  /// 競合や手動確認が必要な注意状態を示す色です。
  final Color conflict;

  /// エラーや失敗状態を示す色です。
  final Color error;

  /// 2 つのステータスカラーセットを線形補間します。
  static NovellogStatusColors lerp(
    NovellogStatusColors a,
    NovellogStatusColors b,
    double t,
  ) {
    return NovellogStatusColors(
      saved: Color.lerp(a.saved, b.saved, t) ?? a.saved,
      editing: Color.lerp(a.editing, b.editing, t) ?? a.editing,
      unsynced: Color.lerp(a.unsynced, b.unsynced, t) ?? a.unsynced,
      conflict: Color.lerp(a.conflict, b.conflict, t) ?? a.conflict,
      error: Color.lerp(a.error, b.error, t) ?? a.error,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NovellogStatusColors &&
        other.saved == saved &&
        other.editing == editing &&
        other.unsynced == unsynced &&
        other.conflict == conflict &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(saved, editing, unsynced, conflict, error);
}

/// 角丸トークン（6 / 10 / 14 / 16 dp）を統一管理します。
@immutable
class NovellogRadiusTokens {
  /// 各用途の角丸半径（dp）を指定して生成します。
  const NovellogRadiusTokens({
    this.small = 6.0,
    this.medium = 10.0,
    this.large = 14.0,
    this.sheet = 16.0,
  });

  /// バッジやタグなどの小要素に用いる角丸半径（6dp）です。
  final double small;

  /// カードや入力欄に用いる角丸半径（10dp）です。
  final double medium;

  /// ダイアログや大きなパネルに用いる角丸半径（14dp）です。
  final double large;

  /// ボトムシート上端に用いる角丸半径（16dp）です。
  final double sheet;

  /// 小要素向けの `BorderRadius` を返します。
  BorderRadius get smallBorderRadius => BorderRadius.circular(small);

  /// カードや入力欄向けの `BorderRadius` を返します。
  BorderRadius get mediumBorderRadius => BorderRadius.circular(medium);

  /// ダイアログ向けの `BorderRadius` を返します。
  BorderRadius get largeBorderRadius => BorderRadius.circular(large);

  /// ボトムシート上端向けの `BorderRadius` を返します。
  BorderRadius get sheetBorderRadius =>
      BorderRadius.vertical(top: Radius.circular(sheet));

  /// 2 つの角丸トークンセットを線形補間します。
  static NovellogRadiusTokens lerp(
    NovellogRadiusTokens a,
    NovellogRadiusTokens b,
    double t,
  ) {
    return NovellogRadiusTokens(
      small: lerpDouble(a.small, b.small, t) ?? a.small,
      medium: lerpDouble(a.medium, b.medium, t) ?? a.medium,
      large: lerpDouble(a.large, b.large, t) ?? a.large,
      sheet: lerpDouble(a.sheet, b.sheet, t) ?? a.sheet,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NovellogRadiusTokens &&
        other.small == small &&
        other.medium == medium &&
        other.large == large &&
        other.sheet == sheet;
  }

  @override
  int get hashCode => Object.hash(small, medium, large, sheet);
}

/// UI 表示密度に応じた余白とタップ領域サイズを保持します。
@immutable
class NovellogSpacingTokens {
  /// 各余白と最小タップ領域サイズ（dp）を指定して生成します。
  const NovellogSpacingTokens({
    required this.xs,
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
    required this.cardPadding,
    required this.listTileVerticalPadding,
    required this.minTapTarget,
    required this.toolbarHeight,
    required this.bottomNavHeight,
  }) : assert(minTapTarget >= 44.0);

  /// 指定された `NovellogUiDensity` に応じたスペーシングトークンを返します。
  ///
  /// コンパクト密度でもアクセシビリティ確保のため `minTapTarget` は 44dp 以上を維持します。
  factory NovellogSpacingTokens.forDensity(NovellogUiDensity density) {
    return switch (density) {
      NovellogUiDensity.compact => const NovellogSpacingTokens(
        xs: 4.0,
        sm: 6.0,
        md: 10.0,
        lg: 14.0,
        xl: 20.0,
        cardPadding: 12.0,
        listTileVerticalPadding: 4.0,
        minTapTarget: 44.0,
        toolbarHeight: 48.0,
        bottomNavHeight: 60.0,
      ),
      NovellogUiDensity.standard => const NovellogSpacingTokens(
        xs: 4.0,
        sm: 8.0,
        md: 12.0,
        lg: 16.0,
        xl: 24.0,
        cardPadding: 16.0,
        listTileVerticalPadding: 8.0,
        minTapTarget: 48.0,
        toolbarHeight: 56.0,
        bottomNavHeight: 68.0,
      ),
      NovellogUiDensity.comfortable => const NovellogSpacingTokens(
        xs: 6.0,
        sm: 10.0,
        md: 16.0,
        lg: 22.0,
        xl: 32.0,
        cardPadding: 20.0,
        listTileVerticalPadding: 12.0,
        minTapTarget: 52.0,
        toolbarHeight: 64.0,
        bottomNavHeight: 76.0,
      ),
    };
  }

  /// 極小の余白（4〜6dp）です。
  final double xs;

  /// 小さめの余白（6〜10dp）です。
  final double sm;

  /// 標準的な要素間の余白（10〜16dp）です。
  final double md;

  /// セクション間の余白（14〜22dp）です。
  final double lg;

  /// 大きめの余白（20〜32dp）です。
  final double xl;

  /// カード内側の標準パディングです。
  final double cardPadding;

  /// リスト行の上下パディングです。
  final double listTileVerticalPadding;

  /// 操作要素の最小タップターゲット寸法（44dp 以上）です。
  final double minTapTarget;

  /// ヘッダー／補助バー等の標準高さです。
  final double toolbarHeight;

  /// 下部ナビゲーションバーの標準高さです。
  final double bottomNavHeight;

  /// 2 つのスペーシングトークンセットを線形補間します。
  static NovellogSpacingTokens lerp(
    NovellogSpacingTokens a,
    NovellogSpacingTokens b,
    double t,
  ) {
    final interpolatedMinTap =
        lerpDouble(a.minTapTarget, b.minTapTarget, t) ?? a.minTapTarget;
    return NovellogSpacingTokens(
      xs: lerpDouble(a.xs, b.xs, t) ?? a.xs,
      sm: lerpDouble(a.sm, b.sm, t) ?? a.sm,
      md: lerpDouble(a.md, b.md, t) ?? a.md,
      lg: lerpDouble(a.lg, b.lg, t) ?? a.lg,
      xl: lerpDouble(a.xl, b.xl, t) ?? a.xl,
      cardPadding: lerpDouble(a.cardPadding, b.cardPadding, t) ?? a.cardPadding,
      listTileVerticalPadding:
          lerpDouble(a.listTileVerticalPadding, b.listTileVerticalPadding, t) ??
          a.listTileVerticalPadding,
      minTapTarget: interpolatedMinTap < 44.0 ? 44.0 : interpolatedMinTap,
      toolbarHeight:
          lerpDouble(a.toolbarHeight, b.toolbarHeight, t) ?? a.toolbarHeight,
      bottomNavHeight:
          lerpDouble(a.bottomNavHeight, b.bottomNavHeight, t) ??
          a.bottomNavHeight,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NovellogSpacingTokens &&
        other.xs == xs &&
        other.sm == sm &&
        other.md == md &&
        other.lg == lg &&
        other.xl == xl &&
        other.cardPadding == cardPadding &&
        other.listTileVerticalPadding == listTileVerticalPadding &&
        other.minTapTarget == minTapTarget &&
        other.toolbarHeight == toolbarHeight &&
        other.bottomNavHeight == bottomNavHeight;
  }

  @override
  int get hashCode => Object.hash(
    xs,
    sm,
    md,
    lg,
    xl,
    cardPadding,
    listTileVerticalPadding,
    minTapTarget,
    toolbarHeight,
    bottomNavHeight,
  );
}

/// Novellog 全体で共有するデザイントークンを提供する `ThemeExtension` です。
@immutable
class NovellogTokens extends ThemeExtension<NovellogTokens> {
  /// すべての必須トークンを指定して生成します。
  const NovellogTokens({
    required this.editorCanvas,
    required this.editorText,
    required this.editorRubyText,
    required this.editorSelection,
    required this.hairlineBorder,
    required this.cardSurface,
    required this.subtleSurface,
    required this.diff,
    required this.status,
    required this.graphPalette,
    this.radius = const NovellogRadiusTokens(),
    required this.spacing,
  });

  /// テーマ拡張が未登録の環境でも安全に参照できるフォールバックトークンを返します。
  factory NovellogTokens.fallback(
    Brightness brightness, {
    NovellogUiDensity density = NovellogUiDensity.standard,
  }) {
    final isDark = brightness == Brightness.dark;
    return NovellogTokens(
      editorCanvas: isDark ? const Color(0xFF1A1815) : const Color(0xFFFCFBF7),
      editorText: isDark ? const Color(0xFFEDE8DF) : const Color(0xFF22201C),
      editorRubyText: isDark
          ? const Color(0xFFB8B0A4)
          : const Color(0xFF5C574E),
      editorSelection: isDark
          ? const Color(0x4D7DA67E)
          : const Color(0x3D4F6B50),
      hairlineBorder: isDark
          ? const Color(0xFF3D372F)
          : const Color(0xFFDDD7CA),
      cardSurface: isDark ? const Color(0xFF201D19) : const Color(0xFFFFFFFF),
      subtleSurface: isDark ? const Color(0xFF27231E) : const Color(0xFFF5F2EA),
      diff: NovellogDiffColors.forBrightness(brightness),
      status: NovellogStatusColors.forBrightness(brightness),
      graphPalette: graphPaletteForBrightness(brightness),
      radius: const NovellogRadiusTokens(),
      spacing: NovellogSpacingTokens.forDensity(density),
    );
  }

  /// 明暗に応じた相関図 8 色セマンティックパレットを生成します。
  static Map<NovellogGraphPaletteKey, NovellogGraphColorSet>
  graphPaletteForBrightness(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const {
        NovellogGraphPaletteKey.forest: NovellogGraphColorSet(
          foreground: Color(0xFFA8DEB7),
          background: Color(0xFF183020),
          border: Color(0xFF4D8A5E),
        ),
        NovellogGraphPaletteKey.indigo: NovellogGraphColorSet(
          foreground: Color(0xFFB0C8F5),
          background: Color(0xFF1A2842),
          border: Color(0xFF4E6FA8),
        ),
        NovellogGraphPaletteKey.crimson: NovellogGraphColorSet(
          foreground: Color(0xFFF5B2B6),
          background: Color(0xFF3D1A1E),
          border: Color(0xFFA64E54),
        ),
        NovellogGraphPaletteKey.amber: NovellogGraphColorSet(
          foreground: Color(0xFFF2C97D),
          background: Color(0xFF392810),
          border: Color(0xFFA67930),
        ),
        NovellogGraphPaletteKey.violet: NovellogGraphColorSet(
          foreground: Color(0xFFCFB8F5),
          background: Color(0xFF291D3D),
          border: Color(0xFF7656A6),
        ),
        NovellogGraphPaletteKey.teal: NovellogGraphColorSet(
          foreground: Color(0xFF9AE0DC),
          background: Color(0xFF143130),
          border: Color(0xFF3F8784),
        ),
        NovellogGraphPaletteKey.rose: NovellogGraphColorSet(
          foreground: Color(0xFFF5B3CE),
          background: Color(0xFF3B1B29),
          border: Color(0xFFA64E73),
        ),
        NovellogGraphPaletteKey.slate: NovellogGraphColorSet(
          foreground: Color(0xFFC4CDD9),
          background: Color(0xFF242932),
          border: Color(0xFF657082),
        ),
      };
    }
    return const {
      NovellogGraphPaletteKey.forest: NovellogGraphColorSet(
        foreground: Color(0xFF1E4D2B),
        background: Color(0xFFE8F3EB),
        border: Color(0xFF6EA37B),
      ),
      NovellogGraphPaletteKey.indigo: NovellogGraphColorSet(
        foreground: Color(0xFF1E3A6D),
        background: Color(0xFFE8EEF8),
        border: Color(0xFF6A86BD),
      ),
      NovellogGraphPaletteKey.crimson: NovellogGraphColorSet(
        foreground: Color(0xFF7A1E24),
        background: Color(0xFFFAEAE9),
        border: Color(0xFFC96F74),
      ),
      NovellogGraphPaletteKey.amber: NovellogGraphColorSet(
        foreground: Color(0xFF6E4309),
        background: Color(0xFFFBF1DE),
        border: Color(0xFFC99442),
      ),
      NovellogGraphPaletteKey.violet: NovellogGraphColorSet(
        foreground: Color(0xFF492875),
        background: Color(0xFFF0EAF8),
        border: Color(0xFF9476C2),
      ),
      NovellogGraphPaletteKey.teal: NovellogGraphColorSet(
        foreground: Color(0xFF124E4D),
        background: Color(0xFFE4F4F3),
        border: Color(0xFF5AA3A0),
      ),
      NovellogGraphPaletteKey.rose: NovellogGraphColorSet(
        foreground: Color(0xFF7A2044),
        background: Color(0xFFFCEBF1),
        border: Color(0xFFC96F93),
      ),
      NovellogGraphPaletteKey.slate: NovellogGraphColorSet(
        foreground: Color(0xFF333C4A),
        background: Color(0xFFECEFF3),
        border: Color(0xFF8893A4),
      ),
    };
  }

  /// 現在の `BuildContext` から `NovellogTokens` を取得します。
  static NovellogTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<NovellogTokens>() ??
        NovellogTokens.fallback(theme.brightness);
  }

  /// 執筆エディタおよびプレビュー紙面の背景色です。
  final Color editorCanvas;

  /// 本文テキストの基本文字色です。
  final Color editorText;

  /// ルビや傍点など注釈文字の色です。
  final Color editorRubyText;

  /// エディタ内のテキスト選択ハイライト色です。
  final Color editorSelection;

  /// カード・区切り線・ヘッダー境界に使う 1px 罫線色です。
  final Color hairlineBorder;

  /// セクションカード等の面背景色です。
  final Color cardSurface;

  /// 入力欄や補助領域の淡い背景色です。
  final Color subtleSurface;

  /// Git 差分表示の配色セットです。
  final NovellogDiffColors diff;

  /// 保存・同期・エラー状態の配色セットです。
  final NovellogStatusColors status;

  /// 相関図の 8 色セマンティックパレットです。
  final Map<NovellogGraphPaletteKey, NovellogGraphColorSet> graphPalette;

  /// 統一角丸トークンです。
  final NovellogRadiusTokens radius;

  /// 表示密度に応じた余白・高さトークンです。
  final NovellogSpacingTokens spacing;

  /// 指定されたキーに対応する相関図カラーセットを返します。
  NovellogGraphColorSet graphColor(NovellogGraphPaletteKey key) {
    return graphPalette[key] ??
        graphPalette[NovellogGraphPaletteKey.slate] ??
        const NovellogGraphColorSet(
          foreground: Color(0xFF333C4A),
          background: Color(0xFFECEFF3),
          border: Color(0xFF8893A4),
        );
  }

  /// キー名文字列（例: `'forest'`）から対応する相関図カラーセットを安全に取得します。
  NovellogGraphColorSet graphColorByName(String? name) {
    for (final key in NovellogGraphPaletteKey.values) {
      if (key.name == name) {
        return graphColor(key);
      }
    }
    return graphColor(NovellogGraphPaletteKey.slate);
  }

  @override
  NovellogTokens copyWith({
    Color? editorCanvas,
    Color? editorText,
    Color? editorRubyText,
    Color? editorSelection,
    Color? hairlineBorder,
    Color? cardSurface,
    Color? subtleSurface,
    NovellogDiffColors? diff,
    NovellogStatusColors? status,
    Map<NovellogGraphPaletteKey, NovellogGraphColorSet>? graphPalette,
    NovellogRadiusTokens? radius,
    NovellogSpacingTokens? spacing,
  }) {
    return NovellogTokens(
      editorCanvas: editorCanvas ?? this.editorCanvas,
      editorText: editorText ?? this.editorText,
      editorRubyText: editorRubyText ?? this.editorRubyText,
      editorSelection: editorSelection ?? this.editorSelection,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      cardSurface: cardSurface ?? this.cardSurface,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      diff: diff ?? this.diff,
      status: status ?? this.status,
      graphPalette: graphPalette ?? this.graphPalette,
      radius: radius ?? this.radius,
      spacing: spacing ?? this.spacing,
    );
  }

  @override
  NovellogTokens lerp(
    covariant ThemeExtension<NovellogTokens>? other,
    double t,
  ) {
    if (other is! NovellogTokens) return this;
    final lerpedPalette = <NovellogGraphPaletteKey, NovellogGraphColorSet>{
      for (final key in NovellogGraphPaletteKey.values)
        key: NovellogGraphColorSet.lerp(
          graphColor(key),
          other.graphColor(key),
          t,
        ),
    };
    return NovellogTokens(
      editorCanvas:
          Color.lerp(editorCanvas, other.editorCanvas, t) ?? editorCanvas,
      editorText: Color.lerp(editorText, other.editorText, t) ?? editorText,
      editorRubyText:
          Color.lerp(editorRubyText, other.editorRubyText, t) ?? editorRubyText,
      editorSelection:
          Color.lerp(editorSelection, other.editorSelection, t) ??
          editorSelection,
      hairlineBorder:
          Color.lerp(hairlineBorder, other.hairlineBorder, t) ?? hairlineBorder,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      subtleSurface:
          Color.lerp(subtleSurface, other.subtleSurface, t) ?? subtleSurface,
      diff: NovellogDiffColors.lerp(diff, other.diff, t),
      status: NovellogStatusColors.lerp(status, other.status, t),
      graphPalette: lerpedPalette,
      radius: NovellogRadiusTokens.lerp(radius, other.radius, t),
      spacing: NovellogSpacingTokens.lerp(spacing, other.spacing, t),
    );
  }
}
