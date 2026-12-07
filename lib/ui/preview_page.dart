import 'package:material_ui/material_ui.dart';

import '../writing/ruby_preview.dart';

/// プレビュー画面の文字サイズ設定です。
enum PreviewFontSize {
  /// 小さい文字サイズ（14pt）です。
  small('小', 14),

  /// 標準の文字サイズ（17pt）です。
  medium('中', 17),

  /// 大きい文字サイズ（21pt）です。
  large('大', 21);

  const PreviewFontSize(this.label, this.size);

  /// 画面に表示するラベルです。
  final String label;

  /// 本文のフォントサイズです。
  final double size;
}

/// プレビュー画面の行間設定です。
enum PreviewLineHeight {
  /// 狭い行間（1.5）です。
  compact('狭い', 1.5),

  /// 標準の行間（1.75）です。
  normal('標準', 1.75),

  /// 広い行間（2.1）です。
  relaxed('広い', 2.1);

  const PreviewLineHeight(this.label, this.height);

  /// 画面に表示するラベルです。
  final String label;

  /// 文字サイズに対する行間の倍率です。
  final double height;
}

/// ルビ・傍点付きの原稿を横書き・縦書きで閲覧する読み取り専用プレビュー画面です。
class PreviewPage extends StatefulWidget {
  /// タイトルと本文を指定してプレビュー画面を生成します。
  const PreviewPage({
    super.key,
    required this.title,
    required this.text,
    this.initialVertical = false,
    this.initialFontSize = PreviewFontSize.medium,
    this.initialLineHeight = PreviewLineHeight.normal,
  });

  /// 画面上部に表示する原稿タイトルです。
  final String title;

  /// プレビュー表示する原稿テキストです。
  final String text;

  /// 初期表示を縦書きにするかどうかです。
  final bool initialVertical;

  /// 初期の文字サイズ設定です。
  final PreviewFontSize initialFontSize;

  /// 初期の行間設定です。
  final PreviewLineHeight initialLineHeight;

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  late bool _isVertical = widget.initialVertical;
  late PreviewFontSize _fontSize = widget.initialFontSize;
  late PreviewLineHeight _lineHeight = widget.initialLineHeight;
  bool _showSettings = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton.icon(
            onPressed: () => setState(() => _isVertical = !_isVertical),
            icon: Icon(
              _isVertical ? Icons.view_headline : Icons.vertical_distribute,
            ),
            label: Text(_isVertical ? '縦書き' : '横書き'),
          ),
          IconButton(
            tooltip: _showSettings ? '表示設定を閉じる' : '表示設定を開く',
            onPressed: () => setState(() => _showSettings = !_showSettings),
            icon: Icon(_showSettings ? Icons.tune : Icons.tune_outlined),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_showSettings) ...[
              Material(
                color: colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('組版', style: theme.textTheme.labelMedium),
                          ChoiceChip(
                            label: const Text('横書き'),
                            selected: !_isVertical,
                            onSelected: (_) =>
                                setState(() => _isVertical = false),
                          ),
                          ChoiceChip(
                            label: const Text('縦書き'),
                            selected: _isVertical,
                            onSelected: (_) =>
                                setState(() => _isVertical = true),
                          ),
                          const SizedBox(width: 8),
                          Text('文字サイズ', style: theme.textTheme.labelMedium),
                          for (final option in PreviewFontSize.values)
                            ChoiceChip(
                              label: Text(option.label),
                              selected: _fontSize == option,
                              onSelected: (_) =>
                                  setState(() => _fontSize = option),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('行間', style: theme.textTheme.labelMedium),
                          for (final option in PreviewLineHeight.values)
                            ChoiceChip(
                              label: Text(option.label),
                              selected: _lineHeight == option,
                              onSelected: (_) =>
                                  setState(() => _lineHeight = option),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
            ],
            Expanded(
              child: widget.text.isEmpty
                  ? Center(
                      child: Text(
                        'プレビューする本文がありません。',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : _isVertical
                  ? VerticalNovelPreview(
                      text: widget.text,
                      fontSize: _fontSize.size,
                      lineHeight: _lineHeight.height,
                    )
                  : Align(
                      alignment: Alignment.topLeft,
                      child: HorizontalNovelPreview(
                        text: widget.text,
                        fontSize: _fontSize.size,
                        lineHeight: _lineHeight.height,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
