import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'design/app_preferences.dart';
import 'design/novellog_components.dart';
import 'design/novellog_tokens.dart';
import 'editor_controller.dart';
import 'local_library.dart';
import 'ui/export_page.dart';
import 'ui/preview_page.dart';
import 'ui/reference_sheet.dart';
import 'writing/ruby_preview.dart';

/// ワークスペース側から執筆エディタの即時保存や再読み込みを操作するためのハンドルです。
class DraftEditorHandle {
  DraftEditorState? _state;

  void _attach(DraftEditorState state) {
    _state = state;
  }

  void _detach(DraftEditorState state) {
    if (identical(_state, state)) {
      _state = null;
    }
  }

  /// エディタ状態が現在アタッチされているかどうかを返します。
  bool get isAttached => _state != null;

  /// 現在日本語 IME 等で変換中かどうかを返します。
  bool get isComposing => _state?.isComposing ?? false;

  /// 未保存の確定済み変更があるかどうかを返します。
  bool get hasUnsavedChanges => _state?.hasUnsavedChanges ?? false;

  /// 直前の保存が失敗しているかどうかを返します。
  bool get hasSaveError => _state?.hasSaveError ?? false;

  /// 現在集中モードが有効かどうかを返します。
  bool get isFocusMode => _state?.isFocusMode ?? false;

  /// 現在のカーソル文字オフセットを返します。
  int get cursorOffset => _state?.cursorOffset ?? 0;

  /// 現在の縦スクロールオフセットを返します。
  double get scrollOffset => _state?.scrollOffset ?? 0.0;

  /// 集中モードの有効・無効を切り替えます。
  void setFocusMode(bool enabled) => _state?.setFocusMode(enabled);

  /// 待機中の確定済み変更を直ちに保存します。未アタッチ時は true を返します。
  bool flushNow() => _state?.flushNow() ?? true;

  /// 保存確認を含む、エディタの戻る操作を実行します。
  void requestBack() => _state?._back();

  /// Git fast-forward 同期後などにディスク上の最新原稿でエディタ内容を再読み込みします。
  void reloadFromDisk(Draft updated) => _state?.reloadFromDisk(updated);
}

/// 原稿の執筆画面です。IME 変換中を保護しながら確定済みテキストを自動保存します。
class DraftEditor extends StatefulWidget {
  const DraftEditor({
    super.key,
    required this.fileName,
    required this.draft,
    required this.save,
    this.library,
    this.project,
    this.projectTitle,
    this.contextLabel,
    this.preferences,
    this.embedded = false,
    this.keyboardVisible,
    this.onBackToShelf,
    this.sidePanelBuilder,
    this.onOpenReferenceSheet,
    this.initialCursorOffset,
    this.initialScrollOffset,
    this.onSessionPositionChanged,
    this.onFocusModeChanged,
    this.onFileSwitchBlocked,
    this.handle,
  });

  /// 編集対象ファイルのファイル名（または相対パス）です。
  final String fileName;

  /// 初期表示する原稿データ（本文・改行コード・BOM 情報）です。
  final Draft draft;

  /// 確定済みテキストを永続化する保存コールバックです。
  final void Function(Draft draft, String text) save;

  /// 設定や参照資料の読み込みに使用するローカルライブラリです。
  final LocalLibrary? library;

  /// 対象作品のルートディレクトリです。
  final Directory? project;

  /// ヘッダー上部に表示する作品タイトルです。省略時は `project` 名から補完します。
  final String? projectTitle;

  /// ヘッダー上部に作品名と並べて表示するフォルダ名や役割ラベルです。
  final String? contextLabel;

  /// 外観・本文組版・補助バー設定を供給する設定コントローラーです。
  final AppPreferencesController? preferences;

  /// 4 タブワークスペース内に埋め込んで表示するかどうかです。
  final bool embedded;

  /// 親の Scaffold がインセットを消費する場合にキーボードの表示状態を受け取ります。
  final bool? keyboardVisible;

  /// ワークスペース埋め込み時などに本棚（または前画面）へ戻るためのコールバックです。
  final VoidCallback? onBackToShelf;

  /// 大画面 Split View（幅 600dp 以上）や参照シートに表示するカスタム参照パネルビルダーです。
  final WidgetBuilder? sidePanelBuilder;

  /// 小型画面で「資料」ボタンを押した際に呼び出す任意のカスタムシート表示コールバックです。
  final VoidCallback? onOpenReferenceSheet;

  /// 再開時に復元する初期カーソル位置（文字オフセット）です。
  final int? initialCursorOffset;

  /// 再開時に復元する初期縦スクロール位置です。
  final double? initialScrollOffset;

  /// カーソル位置またはスクロール位置が変化した際に通知するコールバックです。
  final void Function(int cursorOffset, double scrollOffset)?
  onSessionPositionChanged;

  /// 集中モードの有効・無効が切り替わった際に通知するコールバックです。
  final ValueChanged<bool>? onFocusModeChanged;

  /// 非埋め込み時に保存失敗や IME 変換中でファイル切替を保留した際に理由を通知します。
  final ValueChanged<String>? onFileSwitchBlocked;

  /// ワークスペース側から `flushNow` や `reloadFromDisk` を呼び出すためのハンドルです。
  final DraftEditorHandle? handle;

  @override
  State<DraftEditor> createState() => DraftEditorState();
}

/// `DraftEditor` の状態を管理し、ワークスペース連携用の公開メソッドを提供します。
class DraftEditorState extends State<DraftEditor> {
  static const Set<String> _knownExtensions = {'.md', '.markdown', '.txt'};

  late DraftEditorController _editor;
  late final TextEditingController _textController;
  late final FocusNode _focusNode;
  late final UndoHistoryController _undoController;
  late final ScrollController _scrollController;
  late final AppLifecycleListener _lifecycle;

  AppPreferencesController? _ownedPreferences;
  AppPreferences _inMemoryPreferences = AppPreferences();

  bool _showingExitDialog = false;
  bool _isFocusMode = false;
  bool _isSidePanelOpen = false;
  bool _hasPendingWidgetSwitch = false;
  late String _activeFileName;
  String? _activeProjectTitle;
  String? _activeContextLabel;
  int _lastReportedCursor = -1;
  double _lastReportedScroll = -1.0;

  /// 現在日本語 IME 等で変換中かどうかを返します。
  bool get isComposing => _editor.isComposing;

  /// 未保存の確定済み変更があるかどうかを返します。
  bool get hasUnsavedChanges => _editor.hasUnsavedChanges;

  /// 直前の保存が失敗しているかどうかを返します。
  bool get hasSaveError => _editor.hasSaveError;

  /// 現在集中モードが有効かどうかを返します。
  bool get isFocusMode => _isFocusMode;

  /// 現在のカーソル文字オフセットを返します。
  int get cursorOffset {
    final selection = _textController.selection;
    if (!selection.isValid || selection.extentOffset < 0) return 0;
    final length = _textController.text.length;
    return selection.extentOffset > length ? length : selection.extentOffset;
  }

  /// 現在の縦スクロールオフセットを返します。
  double get scrollOffset {
    if (!_scrollController.hasClients) {
      final initial = widget.initialScrollOffset;
      return (initial != null && initial.isFinite && initial >= 0)
          ? initial
          : 0.0;
    }
    final offset = _scrollController.offset;
    return (offset.isFinite && offset >= 0) ? offset : 0.0;
  }

  AppPreferencesController? get _effectivePreferencesController =>
      widget.preferences ?? _ownedPreferences;

  AppPreferences get _currentPreferences =>
      _effectivePreferencesController?.preferences ?? _inMemoryPreferences;

  @override
  void initState() {
    super.initState();
    _applyWidgetMetadata();
    widget.handle?._attach(this);
    _syncOwnedPreferences();

    _editor = DraftEditorController(draft: widget.draft, save: widget.save);
    final initialText = _editor.committedText;
    final initialCursor = widget.initialCursorOffset;
    if (initialCursor != null) {
      final clamped = initialCursor.clamp(0, initialText.length);
      _textController = TextEditingController.fromValue(
        TextEditingValue(
          text: initialText,
          selection: TextSelection.collapsed(offset: clamped),
        ),
      )..addListener(_onTextChanged);
    } else {
      _textController = TextEditingController(text: initialText)
        ..addListener(_onTextChanged);
    }

    _focusNode = FocusNode();
    _undoController = UndoHistoryController();
    _scrollController = ScrollController()..addListener(_onScrollChanged);
    _scheduleInitialScrollRestore(widget.initialScrollOffset);

    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          flushNow();
        }
      },
    );
  }

  @override
  void didUpdateWidget(covariant DraftEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.handle, widget.handle)) {
      oldWidget.handle?._detach(this);
      widget.handle?._attach(this);
    }
    if (!identical(oldWidget.preferences, widget.preferences) ||
        !identical(oldWidget.library, widget.library)) {
      _syncOwnedPreferences();
    }
    if (widget.embedded) {
      _hasPendingWidgetSwitch = false;
      _applyWidgetMetadata();
      return;
    }
    if (_activeFileName != widget.fileName) {
      if (_editor.isComposing || !_editor.flush()) {
        _hasPendingWidgetSwitch = true;
        final reason = _editor.isComposing
            ? '入力を確定してから原稿を切り替えてください。'
            : (_editor.errorMessage ?? '変更を保存できなかったため原稿を切り替えられませんでした。');
        _notifyFileSwitchBlocked(reason);
      } else {
        _hasPendingWidgetSwitch = false;
        _applyWidgetMetadata();
        _replaceEditorBuffer(
          widget.draft,
          targetCursorOffset: widget.initialCursorOffset ?? 0,
          targetScrollOffset: widget.initialScrollOffset ?? 0.0,
        );
      }
    } else {
      _hasPendingWidgetSwitch = false;
      _applyWidgetMetadata();
    }
  }

  void _applyWidgetMetadata() {
    _activeFileName = widget.fileName;
    _activeProjectTitle = widget.projectTitle;
    _activeContextLabel = widget.contextLabel;
  }

  void _notifyFileSwitchBlocked(String reason) {
    final callback = widget.onFileSwitchBlocked;
    if (callback == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      callback(reason);
    });
  }

  void _syncOwnedPreferences() {
    if (widget.preferences != null) {
      _ownedPreferences?.dispose();
      _ownedPreferences = null;
      return;
    }
    if (widget.library != null) {
      if (_ownedPreferences == null ||
          !identical(_ownedPreferences!.library, widget.library)) {
        _ownedPreferences?.dispose();
        _ownedPreferences = AppPreferencesController(widget.library!);
      }
    } else {
      _ownedPreferences?.dispose();
      _ownedPreferences = null;
    }
  }

  void _scheduleInitialScrollRestore(double? targetOffset) {
    if (targetOffset == null || !targetOffset.isFinite || targetOffset <= 0) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final clamped = targetOffset.clamp(0.0, maxExtent);
      if (clamped > 0) {
        _scrollController.jumpTo(clamped);
      }
    });
  }

  /// 集中モードの有効・無効を切り替えます。
  void setFocusMode(bool enabled) {
    if (_isFocusMode == enabled || !mounted) return;
    setState(() => _isFocusMode = enabled);
    widget.onFocusModeChanged?.call(enabled);
  }

  /// 待機中の確定済み変更を直ちに保存し、セッション位置を通知します。
  bool flushNow() {
    final ok = _editor.flush();
    _reportSessionPosition(force: true);
    if (ok &&
        !_editor.isComposing &&
        _hasPendingWidgetSwitch &&
        !widget.embedded) {
      _hasPendingWidgetSwitch = false;
      if (_activeFileName != widget.fileName) {
        _applyWidgetMetadata();
        _replaceEditorBuffer(
          widget.draft,
          targetCursorOffset: widget.initialCursorOffset ?? 0,
          targetScrollOffset: widget.initialScrollOffset ?? 0.0,
        );
      }
    }
    return ok;
  }

  /// ディスク上の最新原稿でエディタ内容を再読み込みします。
  void reloadFromDisk(Draft updated) {
    if (!mounted) return;
    // IME 変換中に外部リロードが走った場合も安全にカーソル位置を維持します。
    _replaceEditorBuffer(
      updated,
      targetCursorOffset: cursorOffset,
      targetScrollOffset: scrollOffset,
    );
  }

  void _replaceEditorBuffer(
    Draft nextDraft, {
    required int targetCursorOffset,
    required double targetScrollOffset,
  }) {
    final oldEditor = _editor;
    _editor = DraftEditorController(draft: nextDraft, save: widget.save);
    oldEditor.dispose();

    final normalized = _editor.committedText;
    final clampedCursor = targetCursorOffset.clamp(0, normalized.length);

    _textController.removeListener(_onTextChanged);
    _textController.value = TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: clampedCursor),
    );
    _textController.addListener(_onTextChanged);

    setState(() {});
    _scheduleInitialScrollRestore(targetScrollOffset);
  }

  void _onTextChanged() {
    _editor.handleEditingValue(_textController.value);
    if (!_editor.isComposing) {
      _reportSessionPosition();
    }
  }

  void _onScrollChanged() {
    if (!_editor.isComposing) {
      _reportSessionPosition();
    }
  }

  void _reportSessionPosition({bool force = false}) {
    final callback = widget.onSessionPositionChanged;
    if (callback == null) return;
    final cursor = cursorOffset;
    final scroll = scrollOffset;
    if (!force &&
        cursor == _lastReportedCursor &&
        (scroll - _lastReportedScroll).abs() < 1.0) {
      return;
    }
    _lastReportedCursor = cursor;
    _lastReportedScroll = scroll;
    callback(cursor, scroll);
  }

  void _updatePreferences(AppPreferences next, {bool persist = true}) {
    final controller = _effectivePreferencesController;
    if (controller != null) {
      controller.update(next, persist: persist);
    } else {
      setState(() => _inMemoryPreferences = next);
    }
  }

  void _flushPreferences() {
    try {
      _effectivePreferencesController?.flush();
    } on Object {
      // クイック設定シート終了時の保存失敗で破棄処理を中断しません。
    }
  }

  Future<void> _back() async {
    if (_isFocusMode) {
      setFocusMode(false);
      return;
    }
    if (_editor.isComposing) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('入力を確定してから戻ってください。')));
      return;
    }
    if (flushNow()) {
      _leaveAfterSaveOrDiscard();
      return;
    }
    if (_showingExitDialog || !mounted) return;
    setState(() => _showingExitDialog = true);
    try {
      final action = await showDialog<_ExitAction>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('変更を保存できませんでした'),
          content: Text(
            '${_editor.errorMessage ?? 'ファイルへの保存に失敗しました。'}\n'
            '再試行するか、保存せずに戻るかを選択してください。',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.discard),
              child: const Text('保存せずに戻る'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.keepEditing),
              child: const Text('編集を続ける'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.retry),
              child: const Text('再試行'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      switch (action) {
        case _ExitAction.retry:
          if (flushNow()) {
            _leaveAfterSaveOrDiscard();
          }
        case _ExitAction.discard:
          _leaveAfterSaveOrDiscard();
        case _ExitAction.keepEditing || null:
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _showingExitDialog = false);
      }
    }
  }

  void _leaveAfterSaveOrDiscard() {
    if (widget.onBackToShelf != null) {
      widget.onBackToShelf!();
      return;
    }
    _popIfPossible();
  }

  void _popIfPossible() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  bool get _canOpenReference =>
      widget.sidePanelBuilder != null ||
      widget.onOpenReferenceSheet != null ||
      (widget.library != null && widget.project != null);

  bool get _canBuildSplitPanel =>
      widget.sidePanelBuilder != null ||
      (widget.library != null && widget.project != null);

  void _handleReferencePressed({required bool isWideScreen}) {
    if (isWideScreen && _canBuildSplitPanel) {
      setState(() => _isSidePanelOpen = !_isSidePanelOpen);
      return;
    }
    if (widget.onOpenReferenceSheet != null) {
      widget.onOpenReferenceSheet!();
      return;
    }
    if (widget.sidePanelBuilder != null) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => FractionallySizedBox(
          heightFactor: 0.75,
          child: widget.sidePanelBuilder!(sheetContext),
        ),
      );
      return;
    }
    if (widget.library != null && widget.project != null) {
      showReferenceSheet(
        context,
        library: widget.library!,
        project: widget.project!,
      );
    }
  }

  Future<void> _handleMenuAction(_EditorMenuAction action) async {
    final text = _textController.text;
    final prefs = _currentPreferences;
    switch (action) {
      case _EditorMenuAction.typography:
        await _showTypographySheet();
      case _EditorMenuAction.focusMode:
        setFocusMode(!_isFocusMode);
      case _EditorMenuAction.preview:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => PreviewPage(
              title: _displayTitle(_activeFileName),
              text: text,
              fontFamily: prefs.editorFontFamily.fontFamily,
              initialFontSizeValue: prefs.editorFontSize,
              initialLineHeightValue: prefs.editorLineHeight,
            ),
          ),
        );
      case _EditorMenuAction.export:
        final exportDir = widget.library != null && widget.project != null
            ? Directory(
                p.join(
                  widget.library!.root.path,
                  'exports',
                  p.basename(widget.project!.path),
                ),
              )
            : null;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ExportPage(
              title: _displayTitle(_activeFileName),
              text: text,
              targetDirectory: exportDir,
              suggestedFileName: p.basename(_activeFileName),
            ),
          ),
        );
      case _EditorMenuAction.info:
        await _showDraftInfoSheet();
    }
  }

  Future<void> _showTypographySheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final controller = _effectivePreferencesController;
        if (controller != null) {
          return ListenableBuilder(
            listenable: controller,
            builder: (context, _) => _TypographyQuickSheet(
              preferences: controller.preferences,
              onChanged: _updatePreferences,
              onChangeEnd: _flushPreferences,
            ),
          );
        }
        return StatefulBuilder(
          builder: (context, setModalState) => _TypographyQuickSheet(
            preferences: _inMemoryPreferences,
            onChanged: (next, {bool persist = true}) {
              _updatePreferences(next, persist: persist);
              setModalState(() {});
            },
            onChangeEnd: _flushPreferences,
          ),
        );
      },
    ).whenComplete(_flushPreferences);
  }

  Future<void> _showDraftInfoSheet() {
    final breadcrumb = _buildBreadcrumb();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final tokens = NovellogTokens.of(sheetContext);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.lg,
            0,
            tokens.spacing.lg,
            tokens.spacing.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '原稿情報',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: tokens.spacing.md),
              NovellogSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _InfoRow(
                      label: 'タイトル',
                      value: _displayTitle(_activeFileName),
                    ),
                    Divider(
                      height: tokens.spacing.lg,
                      color: tokens.hairlineBorder,
                    ),
                    _InfoRow(label: 'ファイル名', value: _activeFileName),
                    if (breadcrumb.isNotEmpty) ...[
                      Divider(
                        height: tokens.spacing.lg,
                        color: tokens.hairlineBorder,
                      ),
                      _InfoRow(label: '場所', value: breadcrumb),
                    ],
                    Divider(
                      height: tokens.spacing.lg,
                      color: tokens.hairlineBorder,
                    ),
                    _InfoRow(
                      label: '文字数・行数',
                      value:
                          '${_editor.characterCount} 文字 · ${_editor.lineCount} 行',
                    ),
                    Divider(
                      height: tokens.spacing.lg,
                      color: tokens.hairlineBorder,
                    ),
                    _InfoRow(
                      label: '文字コード / 改行',
                      value:
                          '${_editor.draft.hasBom ? 'UTF-8 (BOM 付き)' : 'UTF-8'} / '
                          '${_lineEndingLabel(_editor.draft.lineEnding)}',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _displayTitle(String rawName) {
    final base = p.basename(rawName);
    final ext = p.extension(base).toLowerCase();
    if (_knownExtensions.contains(ext)) {
      final stem = base.substring(0, base.length - ext.length);
      if (stem.isNotEmpty) {
        return stem;
      }
    }
    return base.isEmpty ? rawName : base;
  }

  String _buildBreadcrumb() {
    final parts = <String>[];
    final explicitProject = _activeProjectTitle?.trim();
    if (explicitProject != null && explicitProject.isNotEmpty) {
      parts.add(explicitProject);
    } else if (widget.project != null) {
      final folderName = p.basename(widget.project!.path).trim();
      if (folderName.isNotEmpty) {
        parts.add(folderName);
      }
    }

    final explicitContext = _activeContextLabel?.trim();
    if (explicitContext != null && explicitContext.isNotEmpty) {
      parts.add(explicitContext);
    } else {
      final dir = p.dirname(_activeFileName);
      if (dir != '.' && dir.isNotEmpty) {
        parts.add(dir.replaceAll('\\', '/'));
      }
    }
    return parts.join(' · ');
  }

  static String _lineEndingLabel(String ending) {
    return switch (ending) {
      '\r\n' => 'CRLF',
      '\r' => 'CR',
      _ => 'LF',
    };
  }

  NovellogStatusKind get _statusKind {
    if (_editor.hasSaveError) return NovellogStatusKind.error;
    if (_editor.isComposing || _editor.hasUnsavedChanges) {
      return NovellogStatusKind.editing;
    }
    return NovellogStatusKind.saved;
  }

  Color _statusAccentColor(NovellogTokens tokens) {
    return switch (_statusKind) {
      NovellogStatusKind.error => tokens.status.error,
      NovellogStatusKind.editing => tokens.status.editing,
      _ => tokens.status.saved,
    };
  }

  @override
  void dispose() {
    widget.handle?._detach(this);
    _lifecycle.dispose();
    _ownedPreferences?.dispose();
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _focusNode.dispose();
    _undoController.dispose();
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefsController = _effectivePreferencesController;
    if (prefsController != null) {
      return ListenableBuilder(
        listenable: prefsController,
        builder: (context, _) => _buildScaffold(context),
      );
    }
    return _buildScaffold(context);
  }

  Widget _buildScaffold(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final prefs = _currentPreferences;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWideScreen = screenWidth >= 600;
    final isKeyboardVisible =
        widget.keyboardVisible ?? MediaQuery.viewInsetsOf(context).bottom > 0;
    final showSplitPanel =
        isWideScreen && _isSidePanelOpen && _canBuildSplitPanel;
    final splitPanelWidth = (screenWidth * 0.4).clamp(260.0, 420.0);

    final enabledMarkupItems = prefs.enabledMarkupTools;
    return PopScope(
      canPop: widget.embedded,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !widget.embedded) _back();
      },
      child: Scaffold(
        backgroundColor: tokens.editorCanvas,
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ColoredBox(
                  color: tokens.editorCanvas,
                  child: Stack(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. スリムヘッダー（編集状態に依存する領域のみ _editor で再描画します）
                          ListenableBuilder(
                            listenable: _editor,
                            builder: (context, _) => AnimatedSize(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: _isFocusMode
                                  ? const SizedBox.shrink()
                                  : _buildHeader(
                                      context: context,
                                      tokens: tokens,
                                      isKeyboardVisible: isKeyboardVisible,
                                      isWideScreen: isWideScreen,
                                      screenWidth: screenWidth,
                                    ),
                            ),
                          ),
                          // 2. 保存エラー詳細バナー
                          ListenableBuilder(
                            listenable: _editor,
                            builder: (context, _) => AnimatedSize(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              child:
                                  (!_isFocusMode &&
                                      _editor.hasSaveError &&
                                      _editor.errorMessage != null)
                                  ? Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        8,
                                        12,
                                        4,
                                      ),
                                      child: NovellogErrorBanner(
                                        message: _editor.errorMessage!,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                          // 3. 本文エディタ領域（常に同一のツリー深度・スロットを維持して IME とカーソルを保護します）
                          Expanded(
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: prefs.editorMaxWidth,
                                ),
                                child: TextSelectionTheme(
                                  data: TextSelectionTheme.of(context).copyWith(
                                    selectionColor: tokens.editorSelection,
                                  ),
                                  child: Scrollbar(
                                    controller: _scrollController,
                                    child: TextField(
                                      key: const ValueKey<String>(
                                        'draft_editor_text_field',
                                      ),
                                      controller: _textController,
                                      focusNode: _focusNode,
                                      undoController: _undoController,
                                      scrollController: _scrollController,
                                      maxLines: null,
                                      expands: true,
                                      textAlignVertical: TextAlignVertical.top,
                                      keyboardType: TextInputType.multiline,
                                      cursorColor: theme.colorScheme.primary,
                                      style: TextStyle(
                                        fontFamily:
                                            prefs.editorFontFamily.fontFamily,
                                        fontSize: prefs.editorFontSize,
                                        height: prefs.editorLineHeight,
                                        color: tokens.editorText,
                                      ),
                                      decoration: InputDecoration(
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false,
                                        contentPadding: EdgeInsets.fromLTRB(
                                          prefs
                                              .editorHorizontalMargin
                                              .horizontalPadding,
                                          _isFocusMode ? 28 : 14,
                                          prefs
                                              .editorHorizontalMargin
                                              .horizontalPadding,
                                          48,
                                        ),
                                        hintText: '本文を書く',
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // 4. 1 行横スクロール記号補助バー（IME 変換状態は _textController を直接監視します）
                          AnimatedSize(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.bottomCenter,
                            child: (_isFocusMode || enabledMarkupItems.isEmpty)
                                ? const SizedBox.shrink()
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Divider(
                                        height: 1,
                                        color: tokens.hairlineBorder,
                                      ),
                                      NovelMarkupToolbar(
                                        controller: _textController,
                                        items: enabledMarkupItems,
                                        initiallyExpanded: true,
                                      ),
                                    ],
                                  ),
                          ),
                          // 5. 下部ステータス行（キーボード表示中および集中モード時は 0 高さに統合します）
                          ListenableBuilder(
                            listenable: _editor,
                            builder: (context, _) => AnimatedSize(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.bottomCenter,
                              child: (_isFocusMode || isKeyboardVisible)
                                  ? const SizedBox.shrink()
                                  : _buildBottomStatusBar(context, tokens),
                            ),
                          ),
                        ],
                      ),
                      // 集中モード時の控えめな解除ボタン（フォーカスと IME を奪いません）
                      if (_isFocusMode)
                        Positioned(
                          top: 8,
                          right: 12,
                          child: TextFieldTapRegion(
                            child: ExcludeFocus(
                              child: _buildFocusModeExitChip(context, tokens),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // 大画面 Split View サイドパネル（キー入力による再ビルドから分離します）
              if (showSplitPanel) ...[
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: tokens.hairlineBorder,
                ),
                SizedBox(
                  width: splitPanelWidth,
                  child: ColoredBox(
                    color: tokens.cardSurface,
                    child: _buildSplitSidePanel(context, tokens),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader({
    required BuildContext context,
    required NovellogTokens tokens,
    required bool isKeyboardVisible,
    required bool isWideScreen,
    required double screenWidth,
  }) {
    final theme = Theme.of(context);
    final title = _displayTitle(_activeFileName);
    final breadcrumb = _buildBreadcrumb();
    final showBackButton = !widget.embedded || widget.onBackToShelf != null;
    final showInlineQuickActions = screenWidth >= 380;
    final minTap = tokens.spacing.minTapTarget;
    final statusColor = _statusAccentColor(tokens);

    return Material(
      color: tokens.cardSurface,
      surfaceTintColor: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: showBackButton ? 4 : 16,
              vertical: isKeyboardVisible ? 2 : 4,
            ),
            child: Row(
              children: [
                if (showBackButton) BackButton(onPressed: _back),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: showBackButton ? 4 : 0,
                      right: 4,
                    ),
                    child: isKeyboardVisible
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${_editor.characterCount} 文字 · ${_editor.lineCount} 行',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _editor.statusLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: statusColor,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (breadcrumb.isNotEmpty)
                                Text(
                                  breadcrumb,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                if (isKeyboardVisible &&
                    _editor.hasSaveError &&
                    !_showingExitDialog)
                  TextFieldTapRegion(
                    child: ExcludeFocus(
                      child: TextButton(
                        onPressed: flushNow,
                        style: TextButton.styleFrom(
                          minimumSize: Size(minTap, minTap),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('再試行'),
                      ),
                    ),
                  ),
                if (_canOpenReference)
                  TextFieldTapRegion(
                    child: ExcludeFocus(
                      child: IconButton(
                        tooltip: '資料',
                        onPressed: () =>
                            _handleReferencePressed(isWideScreen: isWideScreen),
                        constraints: BoxConstraints(
                          minWidth: minTap,
                          minHeight: minTap,
                        ),
                        icon: Icon(
                          (isWideScreen && _isSidePanelOpen)
                              ? Icons.menu_book
                              : Icons.menu_book_outlined,
                        ),
                      ),
                    ),
                  ),
                TextFieldTapRegion(
                  child: ExcludeFocus(
                    child: ValueListenableBuilder<UndoHistoryValue>(
                      valueListenable: _undoController,
                      builder: (context, value, _) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '元に戻す',
                              onPressed: (value.canUndo && !_editor.isComposing)
                                  ? _undoController.undo
                                  : null,
                              constraints: BoxConstraints(
                                minWidth: minTap,
                                minHeight: minTap,
                              ),
                              icon: const Icon(Icons.undo),
                            ),
                            IconButton(
                              tooltip: 'やり直す',
                              onPressed: (value.canRedo && !_editor.isComposing)
                                  ? _undoController.redo
                                  : null,
                              constraints: BoxConstraints(
                                minWidth: minTap,
                                minHeight: minTap,
                              ),
                              icon: const Icon(Icons.redo),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (showInlineQuickActions) ...[
                  IconButton(
                    tooltip: '文字と余白',
                    onPressed: _showTypographySheet,
                    constraints: BoxConstraints(
                      minWidth: minTap,
                      minHeight: minTap,
                    ),
                    icon: const Icon(Icons.format_size_rounded),
                  ),
                  TextFieldTapRegion(
                    child: ExcludeFocus(
                      child: IconButton(
                        tooltip: '集中モード',
                        onPressed: () => setFocusMode(true),
                        constraints: BoxConstraints(
                          minWidth: minTap,
                          minHeight: minTap,
                        ),
                        icon: const Icon(Icons.fullscreen_rounded),
                      ),
                    ),
                  ),
                ],
                PopupMenuButton<_EditorMenuAction>(
                  tooltip: '原稿メニュー',
                  onSelected: _handleMenuAction,
                  constraints: BoxConstraints(
                    minWidth: minTap,
                    minHeight: minTap,
                  ),
                  itemBuilder: (_) => [
                    if (!showInlineQuickActions) ...[
                      const PopupMenuItem(
                        value: _EditorMenuAction.typography,
                        child: Text('文字と余白'),
                      ),
                      const PopupMenuItem(
                        value: _EditorMenuAction.focusMode,
                        child: Text('集中モード'),
                      ),
                    ],
                    const PopupMenuItem(
                      value: _EditorMenuAction.preview,
                      child: Text('プレビュー'),
                    ),
                    const PopupMenuItem(
                      value: _EditorMenuAction.export,
                      child: Text('投稿出力'),
                    ),
                    const PopupMenuItem(
                      value: _EditorMenuAction.info,
                      child: Text('原稿情報'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairlineBorder),
        ],
      ),
    );
  }

  Widget _buildBottomStatusBar(BuildContext context, NovellogTokens tokens) {
    final theme = Theme.of(context);
    return Material(
      color: tokens.cardSurface,
      surfaceTintColor: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: tokens.hairlineBorder),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_editor.characterCount} 文字 · ${_editor.lineCount} 行',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_editor.hasSaveError && !_showingExitDialog)
                  TextFieldTapRegion(
                    child: ExcludeFocus(
                      child: TextButton(
                        onPressed: flushNow,
                        child: const Text('再試行'),
                      ),
                    ),
                  ),
                Flexible(
                  child: NovellogStatusBadge(
                    label: _editor.statusLabel,
                    kind: _statusKind,
                    compact: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFocusModeExitChip(BuildContext context, NovellogTokens tokens) {
    final theme = Theme.of(context);
    return Material(
      color: tokens.cardSurface.withValues(alpha: 0.9),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: tokens.radius.mediumBorderRadius,
        side: BorderSide(color: tokens.hairlineBorder, width: 1),
      ),
      child: InkWell(
        borderRadius: tokens.radius.mediumBorderRadius,
        onTap: () => setFocusMode(false),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: tokens.spacing.minTapTarget,
            minHeight: tokens.spacing.minTapTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Tooltip(
              message: '集中モードを解除',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.fullscreen_exit_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '集中解除',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSplitSidePanel(BuildContext context, NovellogTokens tokens) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '参照パネル',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextFieldTapRegion(
                child: ExcludeFocus(
                  child: IconButton(
                    tooltip: '参照パネルを閉じる',
                    onPressed: () => setState(() => _isSidePanelOpen = false),
                    constraints: BoxConstraints(
                      minWidth: tokens.spacing.minTapTarget,
                      minHeight: tokens.spacing.minTapTarget,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: tokens.hairlineBorder),
        Expanded(
          child: widget.sidePanelBuilder != null
              ? widget.sidePanelBuilder!(context)
              : ReferenceBrowser(
                  library: widget.library!,
                  project: widget.project!,
                  isSidePanel: true,
                ),
        ),
      ],
    );
  }
}

class _TypographyQuickSheet extends StatelessWidget {
  const _TypographyQuickSheet({
    required this.preferences,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final AppPreferences preferences;
  final void Function(AppPreferences next, {bool persist}) onChanged;
  final VoidCallback onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.lg,
        0,
        tokens.spacing.lg,
        tokens.spacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '文字と余白',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => onChanged(
                  preferences.copyWith(
                    editorFontFamily: EditorFontFamily.sans,
                    editorFontSize: AppPreferences.defaultEditorFontSize,
                    editorLineHeight: AppPreferences.defaultEditorLineHeight,
                    editorHorizontalMargin: EditorHorizontalMargin.normal,
                    editorMaxWidth: AppPreferences.defaultEditorMaxWidth,
                  ),
                ),
                child: const Text('初期値に戻す'),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.sm),
          Text('書体', style: theme.textTheme.labelLarge),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final family in EditorFontFamily.values)
                ChoiceChip(
                  label: Text(family.label),
                  selected: preferences.editorFontFamily == family,
                  onSelected: (_) =>
                      onChanged(preferences.copyWith(editorFontFamily: family)),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('文字サイズ', style: theme.textTheme.labelLarge),
              Text(
                '${preferences.editorFontSize.toStringAsFixed(1)} pt',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          Slider(
            value: preferences.editorFontSize,
            min: AppPreferences.minEditorFontSize,
            max: AppPreferences.maxEditorFontSize,
            divisions: 22,
            label: '${preferences.editorFontSize.toStringAsFixed(1)} pt',
            onChanged: (value) => onChanged(
              preferences.copyWith(editorFontSize: value),
              persist: false,
            ),
            onChangeEnd: (_) => onChangeEnd(),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('行間', style: theme.textTheme.labelLarge),
              Text(
                preferences.editorLineHeight.toStringAsFixed(2),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          Slider(
            value: preferences.editorLineHeight,
            min: AppPreferences.minEditorLineHeight,
            max: AppPreferences.maxEditorLineHeight,
            divisions: 16,
            label: preferences.editorLineHeight.toStringAsFixed(2),
            onChanged: (value) => onChanged(
              preferences.copyWith(editorLineHeight: value),
              persist: false,
            ),
            onChangeEnd: (_) => onChangeEnd(),
          ),
          SizedBox(height: tokens.spacing.xs),
          Text('左右の余白', style: theme.textTheme.labelLarge),
          SizedBox(height: tokens.spacing.xs),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final margin in EditorHorizontalMargin.values)
                ChoiceChip(
                  label: Text(margin.label),
                  selected: preferences.editorHorizontalMargin == margin,
                  onSelected: (_) => onChanged(
                    preferences.copyWith(editorHorizontalMargin: margin),
                  ),
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('大画面時の最大行幅', style: theme.textTheme.labelLarge),
              Text(
                '${preferences.editorMaxWidth.round()} dp',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          Slider(
            value: preferences.editorMaxWidth,
            min: AppPreferences.minEditorMaxWidth,
            max: AppPreferences.maxEditorMaxWidth,
            divisions: 13,
            label: '${preferences.editorMaxWidth.round()} dp',
            onChanged: (value) => onChanged(
              preferences.copyWith(editorMaxWidth: value),
              persist: false,
            ),
            onChangeEnd: (_) => onChangeEnd(),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        SelectableText(value, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

enum _ExitAction { retry, keepEditing, discard }

enum _EditorMenuAction { typography, focusMode, preview, export, info }
