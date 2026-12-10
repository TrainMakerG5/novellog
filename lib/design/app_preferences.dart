import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../local_library.dart';
import 'novellog_theme.dart';

/// Novellog のカラーテーマ種別を表します。
enum NovellogColorTheme {
  paper('Paper', '生成り紙と落ち着いた読書トーン'),
  graphite('Graphite', '鉛筆とモノクロ原稿用紙'),
  midnight('Midnight', '深夜の書斎をイメージした濃紺'),
  oled('OLED', '消費電力を抑える純黒ナイトモード'),
  materialYou('Material You', '端末のダイナミックカラーに連動');

  const NovellogColorTheme(this.label, this.description);

  /// 設定画面等で表示するテーマ名です。
  final String label;

  /// テーマの雰囲気を示す短い説明文です。
  final String description;
}

/// 万年筆インクをモチーフにしたアクセントカラーを表します。
enum NovellogAccentColor {
  themeDefault('テーマ標準', null),
  forest('森林', Color(0xFF3E6B48)),
  indigo('藍鉄', Color(0xFF35598F)),
  crimson('臙脂', Color(0xFF9C323B)),
  amber('琥珀', Color(0xFFA66618)),
  violet('紫苑', Color(0xFF6B4C9A)),
  monochrome('墨', Color(0xFF3A3D42));

  const NovellogAccentColor(this.label, this.seedColor);

  /// 設定画面等で表示するアクセント名です。
  final String label;

  /// Material 3 のカラースキーム生成に用いるシード色です。`themeDefault` の場合は `null` です。
  final Color? seedColor;
}

/// UI 全体の余白・要素高さを制御する表示密度を表します。
enum NovellogUiDensity {
  compact('コンパクト'),
  standard('標準'),
  comfortable('ゆったり');

  const NovellogUiDensity(this.label);

  /// 設定画面等で表示する密度名です。
  final String label;
}

/// ワークスペース下部ナビゲーションのラベル表示方針を表します。
enum NavLabelVisibility {
  always('常に表示'),
  selectedOnly('選択中のみ'),
  iconOnly('アイコンのみ');

  const NavLabelVisibility(this.label);

  /// 設定画面等で表示するラベル名です。
  final String label;
}

/// 執筆エディタおよびプレビューで使用する端末フォント種別を表します。
enum EditorFontFamily {
  sans('ゴシック体', null),
  serif('明朝体', 'serif'),
  monospace('等幅', 'monospace');

  const EditorFontFamily(this.label, this.fontFamily);

  /// 設定画面等で表示するフォント名です。
  final String label;

  /// Flutter の `TextStyle.fontFamily` にそのまま渡せる識別子です。
  final String? fontFamily;
}

/// 執筆エディタの左右余白段階を表します。
enum EditorHorizontalMargin {
  narrow('狭い', 12.0),
  normal('標準', 20.0),
  wide('広い', 32.0);

  const EditorHorizontalMargin(this.label, this.horizontalPadding);

  /// 設定画面等で表示する余白名です。
  final String label;

  /// 本文エリアの左右パディング幅（dp）です。
  final double horizontalPadding;
}

/// 執筆時の入力補助バーに配置できる定型記号・記法プリセットを表します。
enum MarkupToolItem {
  ruby(
    label: 'ルビ',
    description: 'ルビ（｜親文字《ルビ》）',
    prefix: '｜',
    suffix: '《》',
    selectedCursorFromEnd: 1,
    defaultEnabled: true,
  ),
  bouten(
    label: '傍点',
    description: '傍点（《《強調》》）',
    prefix: '《《',
    suffix: '》》',
    selectedCursorFromEnd: 0,
    defaultEnabled: true,
  ),
  cornerBrackets(
    label: '「」',
    description: '鉤括弧（「」）',
    prefix: '「',
    suffix: '」',
    selectedCursorFromEnd: 0,
    defaultEnabled: true,
  ),
  ellipsis(
    label: '……',
    description: '三点リーダー（……）',
    prefix: '……',
    suffix: '',
    selectedCursorFromEnd: 0,
    defaultEnabled: true,
  ),
  dash(
    label: '──',
    description: 'ダッシュ（──）',
    prefix: '──',
    suffix: '',
    selectedCursorFromEnd: 0,
    defaultEnabled: true,
  ),
  doubleBrackets(
    label: '『』',
    description: '二重鉤括弧（『』）',
    prefix: '『',
    suffix: '』',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  ),
  parens(
    label: '（）',
    description: '丸括弧（（））',
    prefix: '（',
    suffix: '）',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  ),
  angleBrackets(
    label: '《》',
    description: '二重山括弧（《》）',
    prefix: '《',
    suffix: '》',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  ),
  lenticularBrackets(
    label: '【】',
    description: '隅付き括弧（【】）',
    prefix: '【',
    suffix: '】',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  ),
  fullwidthSpace(
    label: '　',
    description: '全角スペース（字下げ用）',
    prefix: '　',
    suffix: '',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  ),
  exclamationQuestion(
    label: '！？',
    description: '感嘆符疑問符（！？）',
    prefix: '！？',
    suffix: '',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  ),
  questionExclamation(
    label: '？！',
    description: '疑問符感嘆符（？！）',
    prefix: '？！',
    suffix: '',
    selectedCursorFromEnd: 0,
    defaultEnabled: false,
  );

  const MarkupToolItem({
    required this.label,
    required this.description,
    required this.prefix,
    required this.suffix,
    required this.selectedCursorFromEnd,
    required this.defaultEnabled,
  });

  /// 補助バーのボタン上に表示する短い表記です。
  final String label;

  /// 設定画面の並べ替えリストで表示する説明文です。
  final String description;

  /// 選択範囲の前（または単体挿入時）に挿入する文字列です。
  final String prefix;

  /// 選択範囲の後ろに挿入する文字列です。
  final String suffix;

  /// 選択範囲を囲った後に末尾から戻すカーソル位置のオフセットです。
  final int selectedCursorFromEnd;

  /// 初期状態で有効化されているかどうかを表します。
  final bool defaultEnabled;
}

/// 入力補助バーの個別ツール設定（種別と有効状態）を保持する不変モデルです。
@immutable
class MarkupToolConfig {
  /// ツール種別と有効状態を指定して生成します。
  const MarkupToolConfig({required this.item, required this.enabled});

  /// 対象の入力補助ツール種別です。
  final MarkupToolItem item;

  /// 補助バーに表示するかどうかです。
  final bool enabled;

  /// 初期状態のツール一覧を返します。
  static List<MarkupToolConfig> defaults() => [
    for (final item in MarkupToolItem.values)
      MarkupToolConfig(item: item, enabled: item.defaultEnabled),
  ];

  /// 一部のフィールドを変更した新しいインスタンスを返します。
  MarkupToolConfig copyWith({MarkupToolItem? item, bool? enabled}) {
    return MarkupToolConfig(
      item: item ?? this.item,
      enabled: enabled ?? this.enabled,
    );
  }

  /// JSON マップへシリアライズします。
  Map<String, dynamic> toJson() => {'id': item.name, 'enabled': enabled};

  /// JSON オブジェクトから復元します。不正な場合は `null` を返します。
  static MarkupToolConfig? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String) return null;
    final item = _parseEnum(MarkupToolItem.values, id);
    if (item == null) return null;
    final enabled = raw['enabled'];
    return MarkupToolConfig(
      item: item,
      enabled: enabled is bool ? enabled : item.defaultEnabled,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MarkupToolConfig &&
        other.item == item &&
        other.enabled == enabled;
  }

  @override
  int get hashCode => Object.hash(item, enabled);
}

/// 前回開いていた原稿とカーソル・スクロール位置を保持する不変モデルです。
@immutable
class LastOpenedDraft {
  /// 再開導線に必要な作品フォルダ名・相対パス・位置情報を指定して生成します。
  const LastOpenedDraft({
    required this.projectFolderName,
    required this.relativeFilePath,
    this.cursorOffset = 0,
    this.scrollOffset = 0.0,
    required this.updatedAtIso,
  });

  /// 作品ディレクトリ名（`projects/<name>` の末尾名）です。
  final String projectFolderName;

  /// 作品ルートからのスラッシュ区切り相対ファイルパスです。
  final String relativeFilePath;

  /// 前回終了時のカーソル文字オフセットです。
  final int cursorOffset;

  /// 前回終了時の縦スクロール位置です。
  final double scrollOffset;

  /// 最終更新日時の ISO-8601 文字列です。
  final String updatedAtIso;

  /// ISO-8601 文字列を `DateTime` へ安全に変換します。
  DateTime? get updatedAt => DateTime.tryParse(updatedAtIso);

  /// 一部のフィールドを変更した新しいインスタンスを返します。
  LastOpenedDraft copyWith({
    String? projectFolderName,
    String? relativeFilePath,
    int? cursorOffset,
    double? scrollOffset,
    String? updatedAtIso,
  }) {
    return LastOpenedDraft(
      projectFolderName: projectFolderName ?? this.projectFolderName,
      relativeFilePath: relativeFilePath ?? this.relativeFilePath,
      cursorOffset: cursorOffset ?? this.cursorOffset,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
    );
  }

  /// JSON マップへシリアライズします。
  Map<String, dynamic> toJson() => {
    'projectFolderName': projectFolderName,
    'relativeFilePath': relativeFilePath,
    'cursorOffset': cursorOffset < 0 ? 0 : cursorOffset,
    'scrollOffset': (scrollOffset.isFinite && scrollOffset >= 0)
        ? scrollOffset
        : 0.0,
    'updatedAtIso': updatedAtIso,
  };

  /// JSON オブジェクトから復元します。不正な値やパス逸脱を含む場合は `null` を返します。
  static LastOpenedDraft? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final folder = raw['projectFolderName'];
    final relativePath = raw['relativeFilePath'];
    if (folder is! String || relativePath is! String) return null;
    if (!_isSafeSingleSegment(folder) || !_isSafeRelativePath(relativePath)) {
      return null;
    }

    final rawCursor = raw['cursorOffset'];
    final cursorOffset = rawCursor is int ? (rawCursor < 0 ? 0 : rawCursor) : 0;

    final rawScroll = raw['scrollOffset'];
    final scrollOffset =
        (rawScroll is num && rawScroll.isFinite && rawScroll >= 0)
        ? rawScroll.toDouble()
        : 0.0;

    final rawUpdated = raw['updatedAtIso'];
    final updatedAtIso = rawUpdated is String ? rawUpdated : '';

    return LastOpenedDraft(
      projectFolderName: folder,
      relativeFilePath: relativePath,
      cursorOffset: cursorOffset,
      scrollOffset: scrollOffset,
      updatedAtIso: updatedAtIso,
    );
  }

  static bool _isSafeSingleSegment(String value) {
    if (value.isEmpty ||
        value == '.' ||
        value == '..' ||
        value.contains('/') ||
        value.contains('\\') ||
        value.contains('\x00')) {
      return false;
    }
    return true;
  }

  static bool _isSafeRelativePath(String value) {
    if (value.isEmpty ||
        value.startsWith('/') ||
        value.endsWith('/') ||
        value.contains('\\') ||
        value.contains('\x00')) {
      return false;
    }
    final segments = value.split('/');
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) {
    return other is LastOpenedDraft &&
        other.projectFolderName == projectFolderName &&
        other.relativeFilePath == relativeFilePath &&
        other.cursorOffset == cursorOffset &&
        other.scrollOffset == scrollOffset &&
        other.updatedAtIso == updatedAtIso;
  }

  @override
  int get hashCode => Object.hash(
    projectFolderName,
    relativeFilePath,
    cursorOffset,
    scrollOffset,
    updatedAtIso,
  );
}

/// アプリ全体の外観・組版・補助バー・起動再開設定を保持する不変モデルです。
@immutable
class AppPreferences {
  /// 各設定値を指定して生成します。省略時は安全な既定値が使われます。
  AppPreferences({
    this.themeMode = ThemeMode.system,
    this.colorTheme = NovellogColorTheme.paper,
    this.accentColor = NovellogAccentColor.themeDefault,
    this.uiDensity = NovellogUiDensity.standard,
    this.navLabelVisibility = NavLabelVisibility.always,
    this.editorFontFamily = EditorFontFamily.sans,
    double editorFontSize = defaultEditorFontSize,
    double editorLineHeight = defaultEditorLineHeight,
    this.editorHorizontalMargin = EditorHorizontalMargin.normal,
    double editorMaxWidth = defaultEditorMaxWidth,
    List<MarkupToolConfig>? markupTools,
    this.themeInitialized = false,
    this.openLastDraftOnLaunch = false,
    this.lastOpenedDraft,
  }) : editorFontSize = _clampDouble(
         editorFontSize,
         minEditorFontSize,
         maxEditorFontSize,
         defaultEditorFontSize,
       ),
       editorLineHeight = _clampDouble(
         editorLineHeight,
         minEditorLineHeight,
         maxEditorLineHeight,
         defaultEditorLineHeight,
       ),
       editorMaxWidth = _clampDouble(
         editorMaxWidth,
         minEditorMaxWidth,
         maxEditorMaxWidth,
         defaultEditorMaxWidth,
       ),
       markupTools = List.unmodifiable(
         _normalizeMarkupTools(markupTools ?? MarkupToolConfig.defaults()),
       );

  /// 本文文字サイズの最小値（pt）です。
  static const double minEditorFontSize = 13.0;

  /// 本文文字サイズの最大値（pt）です。
  static const double maxEditorFontSize = 24.0;

  /// 本文文字サイズの既定値（pt）です。
  static const double defaultEditorFontSize = 17.0;

  /// 本文行間の最小倍率です。
  static const double minEditorLineHeight = 1.4;

  /// 本文行間の最大倍率です。
  static const double maxEditorLineHeight = 2.2;

  /// 本文行間の既定倍率です。
  static const double defaultEditorLineHeight = 1.75;

  /// 大画面表示時の本文最大幅の最小値（dp）です。
  static const double minEditorMaxWidth = 520.0;

  /// 大画面表示時の本文最大幅の最大値（dp）です。
  static const double maxEditorMaxWidth = 1040.0;

  /// 大画面表示時の本文最大幅の既定値（dp）です。
  static const double defaultEditorMaxWidth = 720.0;

  /// ライト／ダーク／システム連動の明暗モードです。
  final ThemeMode themeMode;

  /// Novellog 独自のカラーテーマです。
  final NovellogColorTheme colorTheme;

  /// 万年筆インク系アクセントカラーです。
  final NovellogAccentColor accentColor;

  /// 全体の表示密度です。
  final NovellogUiDensity uiDensity;

  /// 下部ナビゲーションのラベル表示方針です。
  final NavLabelVisibility navLabelVisibility;

  /// 本文フォント種別です。
  final EditorFontFamily editorFontFamily;

  /// 本文文字サイズ（13.0〜24.0 pt）です。
  final double editorFontSize;

  /// 本文行間倍率（1.4〜2.2）です。
  final double editorLineHeight;

  /// 本文の左右余白段階です。
  final EditorHorizontalMargin editorHorizontalMargin;

  /// 大画面時の本文最大行幅（520.0〜1040.0 dp）です。
  final double editorMaxWidth;

  /// 並べ替え・表示切替が可能な入力補助ツール一覧です。
  final List<MarkupToolConfig> markupTools;

  /// 初回起動時のテーマ選択画面を完了したかどうかです。
  final bool themeInitialized;

  /// 起動時に「前回の続き」原稿を直接開くかどうかです。
  final bool openLastDraftOnLaunch;

  /// 前回開いていた原稿の位置情報です。未記録時は `null` です。
  final LastOpenedDraft? lastOpenedDraft;

  /// 有効化されている入力補助ツールをユーザー設定順で返します。
  List<MarkupToolItem> get enabledMarkupTools => [
    for (final tool in markupTools)
      if (tool.enabled) tool.item,
  ];

  /// すべての入力補助ツールをユーザー設定順で返します。
  List<MarkupToolItem> get markupToolOrder => [
    for (final tool in markupTools) tool.item,
  ];

  /// 指定したフィールドだけを変更した新しい `AppPreferences` を返します。
  AppPreferences copyWith({
    ThemeMode? themeMode,
    NovellogColorTheme? colorTheme,
    NovellogAccentColor? accentColor,
    NovellogUiDensity? uiDensity,
    NavLabelVisibility? navLabelVisibility,
    EditorFontFamily? editorFontFamily,
    double? editorFontSize,
    double? editorLineHeight,
    EditorHorizontalMargin? editorHorizontalMargin,
    double? editorMaxWidth,
    List<MarkupToolConfig>? markupTools,
    bool? themeInitialized,
    bool? openLastDraftOnLaunch,
    LastOpenedDraft? lastOpenedDraft,
    bool clearLastOpenedDraft = false,
  }) {
    return AppPreferences(
      themeMode: themeMode ?? this.themeMode,
      colorTheme: colorTheme ?? this.colorTheme,
      accentColor: accentColor ?? this.accentColor,
      uiDensity: uiDensity ?? this.uiDensity,
      navLabelVisibility: navLabelVisibility ?? this.navLabelVisibility,
      editorFontFamily: editorFontFamily ?? this.editorFontFamily,
      editorFontSize: editorFontSize ?? this.editorFontSize,
      editorLineHeight: editorLineHeight ?? this.editorLineHeight,
      editorHorizontalMargin:
          editorHorizontalMargin ?? this.editorHorizontalMargin,
      editorMaxWidth: editorMaxWidth ?? this.editorMaxWidth,
      markupTools: markupTools ?? this.markupTools,
      themeInitialized: themeInitialized ?? this.themeInitialized,
      openLastDraftOnLaunch:
          openLastDraftOnLaunch ?? this.openLastDraftOnLaunch,
      lastOpenedDraft: clearLastOpenedDraft
          ? null
          : (lastOpenedDraft ?? this.lastOpenedDraft),
    );
  }

  /// JSON マップへシリアライズします。
  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'colorTheme': colorTheme.name,
    'accentColor': accentColor.name,
    'uiDensity': uiDensity.name,
    'navLabelVisibility': navLabelVisibility.name,
    'editorFontFamily': editorFontFamily.name,
    'editorFontSize': editorFontSize,
    'editorLineHeight': editorLineHeight,
    'editorHorizontalMargin': editorHorizontalMargin.name,
    'editorMaxWidth': editorMaxWidth,
    'markupTools': [for (final tool in markupTools) tool.toJson()],
    'themeInitialized': themeInitialized,
    'openLastDraftOnLaunch': openLastDraftOnLaunch,
    if (lastOpenedDraft != null) 'lastOpenedDraft': lastOpenedDraft!.toJson(),
  };

  /// JSON マップから復元します。未知のキーや破損した値は安全な既定値へフォールバックします。
  factory AppPreferences.fromJson(
    Map<String, dynamic> raw, {
    String? fallbackThemeModeName,
  }) {
    final themeModeName = raw['themeMode'] is String
        ? raw['themeMode'] as String
        : fallbackThemeModeName;
    final themeMode =
        _parseEnum(ThemeMode.values, themeModeName) ?? ThemeMode.system;

    final colorTheme =
        _parseEnum(NovellogColorTheme.values, raw['colorTheme']) ??
        NovellogColorTheme.paper;
    final accentColor =
        _parseEnum(NovellogAccentColor.values, raw['accentColor']) ??
        NovellogAccentColor.themeDefault;
    final uiDensity =
        _parseEnum(NovellogUiDensity.values, raw['uiDensity']) ??
        NovellogUiDensity.standard;
    final navLabelVisibility =
        _parseEnum(NavLabelVisibility.values, raw['navLabelVisibility']) ??
        NavLabelVisibility.always;
    final editorFontFamily =
        _parseEnum(EditorFontFamily.values, raw['editorFontFamily']) ??
        EditorFontFamily.sans;
    final editorHorizontalMargin =
        _parseEnum(
          EditorHorizontalMargin.values,
          raw['editorHorizontalMargin'],
        ) ??
        EditorHorizontalMargin.normal;

    final fontSize = _parseDouble(
      raw['editorFontSize'],
      minEditorFontSize,
      maxEditorFontSize,
      defaultEditorFontSize,
    );
    final lineHeight = _parseDouble(
      raw['editorLineHeight'],
      minEditorLineHeight,
      maxEditorLineHeight,
      defaultEditorLineHeight,
    );
    final maxWidth = _parseDouble(
      raw['editorMaxWidth'],
      minEditorMaxWidth,
      maxEditorMaxWidth,
      defaultEditorMaxWidth,
    );

    final rawTools = raw['markupTools'];
    final parsedTools = <MarkupToolConfig>[];
    if (rawTools is List) {
      for (final entry in rawTools) {
        final parsed = MarkupToolConfig.fromJson(entry);
        if (parsed != null) {
          parsedTools.add(parsed);
        }
      }
    }

    final themeInitialized = raw['themeInitialized'] is bool
        ? raw['themeInitialized'] as bool
        : false;
    final openLastDraftOnLaunch = raw['openLastDraftOnLaunch'] is bool
        ? raw['openLastDraftOnLaunch'] as bool
        : false;
    final lastOpenedDraft = LastOpenedDraft.fromJson(raw['lastOpenedDraft']);

    return AppPreferences(
      themeMode: themeMode,
      colorTheme: colorTheme,
      accentColor: accentColor,
      uiDensity: uiDensity,
      navLabelVisibility: navLabelVisibility,
      editorFontFamily: editorFontFamily,
      editorFontSize: fontSize,
      editorLineHeight: lineHeight,
      editorHorizontalMargin: editorHorizontalMargin,
      editorMaxWidth: maxWidth,
      markupTools: _normalizeMarkupTools(parsedTools),
      themeInitialized: themeInitialized,
      openLastDraftOnLaunch: openLastDraftOnLaunch,
      lastOpenedDraft: lastOpenedDraft,
    );
  }

  static List<MarkupToolConfig> _normalizeMarkupTools(
    List<MarkupToolConfig> input,
  ) {
    final seen = <MarkupToolItem>{};
    final normalized = <MarkupToolConfig>[];
    for (final entry in input) {
      if (seen.add(entry.item)) {
        normalized.add(entry);
      }
    }
    for (final item in MarkupToolItem.values) {
      if (seen.add(item)) {
        normalized.add(
          MarkupToolConfig(item: item, enabled: item.defaultEnabled),
        );
      }
    }
    return normalized;
  }

  @override
  bool operator ==(Object other) {
    return other is AppPreferences &&
        other.themeMode == themeMode &&
        other.colorTheme == colorTheme &&
        other.accentColor == accentColor &&
        other.uiDensity == uiDensity &&
        other.navLabelVisibility == navLabelVisibility &&
        other.editorFontFamily == editorFontFamily &&
        other.editorFontSize == editorFontSize &&
        other.editorLineHeight == editorLineHeight &&
        other.editorHorizontalMargin == editorHorizontalMargin &&
        other.editorMaxWidth == editorMaxWidth &&
        listEquals(other.markupTools, markupTools) &&
        other.themeInitialized == themeInitialized &&
        other.openLastDraftOnLaunch == openLastDraftOnLaunch &&
        other.lastOpenedDraft == lastOpenedDraft;
  }

  @override
  int get hashCode => Object.hash(
    themeMode,
    colorTheme,
    accentColor,
    uiDensity,
    navLabelVisibility,
    editorFontFamily,
    editorFontSize,
    editorLineHeight,
    editorHorizontalMargin,
    editorMaxWidth,
    Object.hashAll(markupTools),
    themeInitialized,
    openLastDraftOnLaunch,
    lastOpenedDraft,
  );
}

/// `MaterialApp` のテーマ再構築と初回導線判定に必要な項目だけを抽出した不変スナップショットです。
@immutable
class AppThemeSignature {
  /// テーマ構築とアプリ枠の切り替えに関わる設定値を指定して生成します。
  const AppThemeSignature({
    required this.themeMode,
    required this.colorTheme,
    required this.accentColor,
    required this.uiDensity,
    required this.systemAccentColor,
    required this.themeInitialized,
  });

  /// `AppPreferences` とシステムアクセント色から生成します。
  factory AppThemeSignature.fromPreferences(
    AppPreferences preferences, {
    required Color? systemAccentColor,
  }) {
    return AppThemeSignature(
      themeMode: preferences.themeMode,
      colorTheme: preferences.colorTheme,
      accentColor: preferences.accentColor,
      uiDensity: preferences.uiDensity,
      systemAccentColor: systemAccentColor,
      themeInitialized: preferences.themeInitialized,
    );
  }

  final ThemeMode themeMode;
  final NovellogColorTheme colorTheme;
  final NovellogAccentColor accentColor;
  final NovellogUiDensity uiDensity;
  final Color? systemAccentColor;
  final bool themeInitialized;

  @override
  bool operator ==(Object other) {
    return other is AppThemeSignature &&
        other.themeMode == themeMode &&
        other.colorTheme == colorTheme &&
        other.accentColor == accentColor &&
        other.uiDensity == uiDensity &&
        other.systemAccentColor == systemAccentColor &&
        other.themeInitialized == themeInitialized;
  }

  @override
  int get hashCode => Object.hash(
    themeMode,
    colorTheme,
    accentColor,
    uiDensity,
    systemAccentColor,
    themeInitialized,
  );
}

/// テーマ関連プロパティが同一の間は構築済み `ThemeData` を再利用するキャッシュです。
class NovellogThemeCache {
  _ThemeCacheKey? _lastKey;
  ThemeData? _lightTheme;
  ThemeData? _darkTheme;

  /// 指定された明暗とテーマ設定に対応する `ThemeData` を返します。
  ThemeData resolve({
    required Brightness brightness,
    required NovellogColorTheme colorTheme,
    required NovellogAccentColor accentColor,
    required NovellogUiDensity density,
    Color? systemAccentColor,
  }) {
    final key = _ThemeCacheKey(
      colorTheme: colorTheme,
      accentColor: accentColor,
      density: density,
      systemAccentColor: systemAccentColor,
    );
    if (_lastKey != key) {
      _lastKey = key;
      _lightTheme = null;
      _darkTheme = null;
    }
    if (brightness == Brightness.light) {
      return _lightTheme ??= NovellogTheme.build(
        brightness: Brightness.light,
        colorTheme: colorTheme,
        accentColor: accentColor,
        density: density,
        systemAccentColor: systemAccentColor,
      );
    }
    return _darkTheme ??= NovellogTheme.build(
      brightness: Brightness.dark,
      colorTheme: colorTheme,
      accentColor: accentColor,
      density: density,
      systemAccentColor: systemAccentColor,
    );
  }
}

@immutable
class _ThemeCacheKey {
  const _ThemeCacheKey({
    required this.colorTheme,
    required this.accentColor,
    required this.density,
    required this.systemAccentColor,
  });

  final NovellogColorTheme colorTheme;
  final NovellogAccentColor accentColor;
  final NovellogUiDensity density;
  final Color? systemAccentColor;

  @override
  bool operator ==(Object other) {
    return other is _ThemeCacheKey &&
        other.colorTheme == colorTheme &&
        other.accentColor == accentColor &&
        other.density == density &&
        other.systemAccentColor == systemAccentColor;
  }

  @override
  int get hashCode =>
      Object.hash(colorTheme, accentColor, density, systemAccentColor);
}

/// `LocalLibrary` をバックエンドとしてアプリ設定の読み込み・更新・永続化を仲介します。
class AppPreferencesController extends ChangeNotifier {
  /// 保存先ライブラリを受け取り、初期設定を同期読み込みします。
  AppPreferencesController(
    this.library, {
    Color? initialSystemAccentColor,
    this.saveDebounceDelay = const Duration(milliseconds: 300),
  }) : _systemAccentColor = initialSystemAccentColor,
       _preferences = AppPreferences.fromJson(
         library.readAppSettings(),
         fallbackThemeModeName: library.theme,
       ) {
    _themeNotifier = ValueNotifier<AppThemeSignature>(
      AppThemeSignature.fromPreferences(
        _preferences,
        systemAccentColor: _systemAccentColor,
      ),
    );
  }

  /// 設定ファイル `preferences.json` を管理するローカルライブラリです。
  final LocalLibrary library;

  /// `persist: false` 指定時にフォールバック永続化を行うまでの待機時間です。
  final Duration saveDebounceDelay;

  late final ValueNotifier<AppThemeSignature> _themeNotifier;
  AppPreferences _preferences;
  Color? _systemAccentColor;
  Timer? _persistTimer;
  bool _hasPendingWrite = false;
  bool _disposed = false;

  /// 現在の不変設定モデルを返します。
  AppPreferences get preferences => _preferences;

  /// テーマ関連プロパティが変化したときのみ通知するリスナブルです。
  ValueListenable<AppThemeSignature> get themeListenable => _themeNotifier;

  /// 端末から取得した Material You 用システムアクセント色を返します。
  Color? get systemAccentColor => _systemAccentColor;

  /// ディスクへの未書き出し変更を保持しているかどうかを返します。
  bool get hasPendingWrite => _hasPendingWrite;

  void _syncThemeNotifier() {
    final next = AppThemeSignature.fromPreferences(
      _preferences,
      systemAccentColor: _systemAccentColor,
    );
    if (_themeNotifier.value != next) {
      _themeNotifier.value = next;
    }
  }

  /// 端末のシステムアクセント色を更新し、変化があればリスナーへ通知します。
  Future<void> refreshSystemAccentColor({
    required Future<Color?> Function() fetcher,
  }) async {
    final color = await fetcher();
    if (_disposed) return;
    if (color == _systemAccentColor) return;
    _systemAccentColor = color;
    _syncThemeNotifier();
    notifyListeners();
  }

  /// 外部からシステムアクセント色を直接反映します。
  void setSystemAccentColor(Color? color) {
    if (color == _systemAccentColor) return;
    _systemAccentColor = color;
    _syncThemeNotifier();
    notifyListeners();
  }

  /// `LocalLibrary` から最新の設定を再読み込みします。
  void reload() {
    _persistTimer?.cancel();
    _hasPendingWrite = false;
    final next = AppPreferences.fromJson(
      library.readAppSettings(),
      fallbackThemeModeName: library.theme,
    );
    if (next == _preferences) return;
    _preferences = next;
    _syncThemeNotifier();
    notifyListeners();
  }

  /// 保留中の設定変更をただちにディスクへ書き出します。
  void flush() {
    _persistTimer?.cancel();
    if (!_hasPendingWrite) return;
    library.writeAppSettings(_preferences.toJson());
    _hasPendingWrite = false;
  }

  @override
  void dispose() {
    _persistTimer?.cancel();
    if (_hasPendingWrite) {
      try {
        library.writeAppSettings(_preferences.toJson());
      } on Object {
        // 破棄時の書き出し失敗でアプリ終了を妨げません。
      }
      _hasPendingWrite = false;
    }
    _disposed = true;
    _themeNotifier.dispose();
    super.dispose();
  }

  /// 設定全体を更新し、永続化と通知を行います。
  ///
  /// スライダーのドラッグ中など高頻度に呼ばれる場面では `persist: false` を指定すると
  /// メモリ反映のみ即時実行し、ディスク永続化は `flush()` またはデバウンスへ集約します。
  void update(AppPreferences next, {bool persist = true}) {
    if (_disposed) return;
    if (next == _preferences) {
      if (persist && _hasPendingWrite) {
        flush();
      }
      return;
    }
    if (persist) {
      _persistTimer?.cancel();
      library.writeAppSettings(next.toJson());
      _hasPendingWrite = false;
    } else {
      _hasPendingWrite = true;
      _persistTimer?.cancel();
      _persistTimer = Timer(saveDebounceDelay, () {
        if (!_disposed) {
          flush();
        }
      });
    }
    _preferences = next;
    _syncThemeNotifier();
    notifyListeners();
  }

  /// 明暗モードを更新します。既存の `library.theme` も自動的に同期されます。
  void setThemeMode(ThemeMode mode) =>
      update(_preferences.copyWith(themeMode: mode));

  /// カラーテーマを更新します。
  void setColorTheme(NovellogColorTheme theme) =>
      update(_preferences.copyWith(colorTheme: theme));

  /// アクセントカラーを更新します。
  void setAccentColor(NovellogAccentColor accent) =>
      update(_preferences.copyWith(accentColor: accent));

  /// UI 表示密度を更新します。
  void setUiDensity(NovellogUiDensity density) =>
      update(_preferences.copyWith(uiDensity: density));

  /// 下部ナビゲーションのラベル表示方針を更新します。
  void setNavLabelVisibility(NavLabelVisibility visibility) =>
      update(_preferences.copyWith(navLabelVisibility: visibility));

  /// 本文フォント種別を更新します。
  void setEditorFontFamily(EditorFontFamily family) =>
      update(_preferences.copyWith(editorFontFamily: family));

  /// 本文文字サイズを更新します。
  void setEditorFontSize(double size, {bool persist = true}) =>
      update(_preferences.copyWith(editorFontSize: size), persist: persist);

  /// 本文行間倍率を更新します。
  void setEditorLineHeight(double height, {bool persist = true}) =>
      update(_preferences.copyWith(editorLineHeight: height), persist: persist);

  /// 本文左右余白を更新します。
  void setEditorHorizontalMargin(EditorHorizontalMargin margin) =>
      update(_preferences.copyWith(editorHorizontalMargin: margin));

  /// 大画面表示時の本文最大行幅を更新します。
  void setEditorMaxWidth(double width, {bool persist = true}) =>
      update(_preferences.copyWith(editorMaxWidth: width), persist: persist);

  /// 入力補助ツールの構成一覧を更新します。
  void setMarkupTools(List<MarkupToolConfig> tools) =>
      update(_preferences.copyWith(markupTools: tools));

  /// 指定した入力補助ツールの有効／無効を切り替えます。
  void toggleMarkupTool(MarkupToolItem item, bool enabled) {
    final nextTools = [
      for (final tool in _preferences.markupTools)
        if (tool.item == item) tool.copyWith(enabled: enabled) else tool,
    ];
    setMarkupTools(nextTools);
  }

  /// 入力補助ツールの並び順を入れ替えます（`ReorderableListView` 互換インデックス）。
  void reorderMarkupTool(int oldIndex, int newIndex) {
    final items = List<MarkupToolConfig>.from(_preferences.markupTools);
    if (oldIndex < 0 ||
        oldIndex >= items.length ||
        newIndex < 0 ||
        newIndex > items.length) {
      return;
    }
    final adjustedNewIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
    if (oldIndex == adjustedNewIndex) return;
    final moved = items.removeAt(oldIndex);
    items.insert(adjustedNewIndex, moved);
    setMarkupTools(items);
  }

  /// 入力補助ツールを初期構成へ戻します。
  void resetMarkupTools() => setMarkupTools(MarkupToolConfig.defaults());

  /// 初回テーマ選択完了フラグを更新します。
  void markThemeInitialized([bool initialized = true]) =>
      update(_preferences.copyWith(themeInitialized: initialized));

  /// 起動時に前回原稿を直接開く設定を更新します。
  void setOpenLastDraftOnLaunch(bool value) =>
      update(_preferences.copyWith(openLastDraftOnLaunch: value));

  /// 前回開いていた原稿の位置情報を保存します。
  void setLastOpenedDraft(LastOpenedDraft? draft) {
    if (draft == null) {
      clearLastOpenedDraft();
      return;
    }
    update(_preferences.copyWith(lastOpenedDraft: draft));
  }

  /// 前回開いていた原稿の位置情報を削除します。
  void clearLastOpenedDraft() =>
      update(_preferences.copyWith(clearLastOpenedDraft: true));
}

T? _parseEnum<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}

double _parseDouble(Object? raw, double min, double max, double fallback) {
  if (raw is! num) return fallback;
  return _clampDouble(raw.toDouble(), min, max, fallback);
}

double _clampDouble(double value, double min, double max, double fallback) {
  if (!value.isFinite) return fallback;
  return value.clamp(min, max).toDouble();
}
