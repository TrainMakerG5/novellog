import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'local_library.dart';

/// 執筆画面の編集状態・自動保存・文字数集計を UI から分離して管理します。
class DraftEditorController extends ChangeNotifier {
  DraftEditorController({
    required this.draft,
    required this.save,
    this.autoSaveDelay = const Duration(milliseconds: 350),
    this.metricsDebounceDelay = const Duration(milliseconds: 200),
    this.immediateMetricsThreshold = 2000,
  }) : _savedText = Draft.normalizeLineEndings(draft.text),
       _committedText = Draft.normalizeLineEndings(draft.text) {
    _recalculateMetrics(_committedText);
  }

  /// 読み込み時の書式（BOM・改行コード）を保持する原稿情報です。
  final Draft draft;

  /// 確定済みテキストを永続化する保存コールバックです。
  final void Function(Draft draft, String text) save;

  /// 入力停止から自動保存を実行するまでの待機時間です。
  final Duration autoSaveDelay;

  /// 長文入力時に文字数・行数の再計算を間引く待機時間です。
  final Duration metricsDebounceDelay;

  /// 即時に文字数・行数を再計算する文字数のしきい値です。
  final int immediateMetricsThreshold;

  Timer? _saveTimer;
  Timer? _metricsTimer;
  String _savedText;
  String _committedText;
  bool _composing = false;
  bool _failed = false;
  String? _errorMessage;
  int _lineCount = 1;
  int _characterCount = 0;
  bool _metricsDirty = false;
  bool _disposed = false;

  /// 現在 IME で変換中かどうかを返します。
  bool get isComposing => _composing;

  /// 直前の保存が失敗しているかどうかを返します。
  bool get hasSaveError => _failed;

  /// 保存失敗時の詳細な理由メッセージを返します。
  String? get errorMessage => _errorMessage;

  /// 未保存の確定済み変更があるかどうかを返します。
  bool get hasUnsavedChanges => _savedText != _committedText;

  /// 最後に確定した本文テキスト（改行コード LF 正規化済み）を返します。
  String get committedText => _committedText;

  /// 確定済み本文の行数（空の原稿でも 1 行）を返します。
  int get lineCount => _lineCount;

  /// 確定済み本文の改行を除いた書記素文字数を返します。
  int get characterCount => _characterCount;

  /// 画面下部に表示する保存状況ラベルを返します。
  String get statusLabel {
    if (_failed) return '保存に失敗しました';
    if (_composing || hasUnsavedChanges) return '編集中';
    return '端末に保存済み';
  }

  /// テキスト入力の変化を受け取り、IME 変換中を除外して自動保存を予約します。
  void handleEditingValue(TextEditingValue value) {
    if (_disposed) return;
    final composing =
        value.isComposingRangeValid && !value.composing.isCollapsed;
    var shouldNotify = false;

    if (_composing != composing) {
      _composing = composing;
      shouldNotify = true;
    }

    if (composing) {
      if (shouldNotify) notifyListeners();
      return;
    }

    final normalized = Draft.normalizeLineEndings(value.text);
    if (normalized == _committedText) {
      if (shouldNotify) notifyListeners();
      return;
    }

    _committedText = normalized;
    _scheduleMetricsUpdate();
    _saveTimer?.cancel();
    _saveTimer = Timer(autoSaveDelay, flush);
    notifyListeners();
  }

  /// 待機中の確定済み変更を直ちに保存します。成功時は true を返します。
  bool flush() {
    if (_disposed) return false;
    _saveTimer?.cancel();
    _syncMetricsIfDirty();

    if (_savedText == _committedText) {
      if (_failed || _errorMessage != null) {
        _failed = false;
        _errorMessage = null;
        notifyListeners();
      }
      return true;
    }

    try {
      save(draft, _committedText);
      _savedText = _committedText;
      _failed = false;
      _errorMessage = null;
      notifyListeners();
      return true;
    } on LibraryException catch (error) {
      _failed = true;
      _errorMessage = error.message;
      notifyListeners();
    } on FileSystemException {
      _failed = true;
      _errorMessage = 'ファイルへの保存に失敗しました。端末の空き容量などを確認してください。';
      notifyListeners();
    }
    return false;
  }

  void _scheduleMetricsUpdate() {
    _metricsTimer?.cancel();
    if (_committedText.length < immediateMetricsThreshold) {
      _recalculateMetrics(_committedText);
      return;
    }
    _metricsDirty = true;
    _metricsTimer = Timer(metricsDebounceDelay, () {
      if (_disposed) return;
      _recalculateMetrics(_committedText);
      notifyListeners();
    });
  }

  void _syncMetricsIfDirty() {
    _metricsTimer?.cancel();
    if (_metricsDirty) {
      _recalculateMetrics(_committedText);
    }
  }

  void _recalculateMetrics(String text) {
    final lines = '\n'.allMatches(text).length + 1;
    // 改行はすべて LF に正規化済みのため、書記素総数から改行数を差し引きます。
    _lineCount = lines;
    _characterCount = text.characters.length - lines + 1;
    _metricsDirty = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    _metricsTimer?.cancel();
    super.dispose();
  }
}
