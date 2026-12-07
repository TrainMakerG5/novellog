import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'novel_markup.dart';

/// ルビと傍点を付けた原稿を、選択できる横書きで表示します。
class HorizontalNovelPreview extends StatelessWidget {
  const HorizontalNovelPreview({
    super.key,
    required this.text,
    this.fontSize = 17,
    this.lineHeight = 1.75,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    this.textColor,
  });

  final String text;
  final double fontSize;
  final double lineHeight;
  final EdgeInsets padding;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      color: textColor ?? Theme.of(context).colorScheme.onSurface,
    );
    final annotationStyle = style.copyWith(
      fontSize: fontSize * 0.55,
      height: 1,
    );
    final paragraphs = <List<InlineSpan>>[[]];

    WidgetSpan annotated(String base, String annotation) {
      return WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 親文字のベースラインで本文とそろえます。
            IgnoreBaseline(
              child: Text(
                annotation,
                style: annotationStyle,
                textScaler: TextScaler.noScaling,
              ),
            ),
            Text(base, style: style, textScaler: TextScaler.noScaling),
          ],
        ),
      );
    }

    for (final token in NovelMarkupParser.parse(text)) {
      switch (token) {
        case PlainTextToken(:final text):
          final lines = text.split('\n');
          paragraphs.last.add(TextSpan(text: lines.first));
          for (final line in lines.skip(1)) {
            paragraphs.add([TextSpan(text: line)]);
          }
        case RubyToken(:final base, :final ruby):
          paragraphs.last.add(annotated(base, ruby));
        case BoutenToken(:final text):
          paragraphs.last.addAll(
            text.characters.map((char) => annotated(char, '・')),
          );
      }
    }

    return SelectionArea(
      child: SingleChildScrollView(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final paragraph in paragraphs)
              Text.rich(
                TextSpan(children: paragraph),
                style: style,
                strutStyle: StrutStyle.fromTextStyle(style),
              ),
          ],
        ),
      ),
    );
  }
}

/// ルビと傍点を右側に添えた縦書きの原稿を表示します。
class VerticalNovelPreview extends StatelessWidget {
  const VerticalNovelPreview({
    super.key,
    required this.text,
    this.fontSize = 17,
    this.lineHeight = 1.75,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    this.textColor,
    this.rubyColor,
  });

  final String text;
  final double fontSize;
  final double lineHeight;
  final EdgeInsets padding;
  final Color? textColor;
  final Color? rubyColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final baseSize = scaler.scale(fontSize);
    final annotationSize = scaler.scale(fontSize * 0.55);
    final rowPitch = math.max(1.0, baseSize * math.max(1.0, lineHeight));
    // 右寄せの句読点とルビが収まる幅を、各列に確保します。
    final baseLane = baseSize * 1.65;
    final annotationLane = annotationSize * 1.65;
    final laneGap = baseSize * 0.1;
    final columnPitch = math.max(rowPitch, baseLane + laneGap + annotationLane);
    final tokens = NovelMarkupParser.parse(text);
    final locale = Localizations.maybeLocaleOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final rowLimit = constraints.hasBoundedHeight
            ? math.max(
                1,
                ((constraints.maxHeight - padding.vertical) / rowPitch).floor(),
              )
            : null;
        final layout = _VerticalLayout.fromTokens(tokens, rowLimit: rowLimit);
        final contentWidth =
            padding.horizontal + layout.columnCount * columnPitch;
        final width = constraints.hasBoundedWidth
            ? math.max(contentWidth, constraints.maxWidth)
            : contentWidth;
        final height = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : padding.vertical + layout.usedRows * rowPitch;

        return Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: CustomPaint(
              size: Size(width, height),
              painter: _VerticalNovelPainter(
                layout: layout,
                padding: padding,
                rowPitch: rowPitch,
                columnPitch: columnPitch,
                baseInset: annotationLane + laneGap + baseLane / 2,
                annotationInset: annotationLane / 2,
                baseStyle: TextStyle(
                  fontSize: baseSize,
                  height: 1,
                  color: textColor ?? colors.onSurface,
                ),
                annotationStyle: TextStyle(
                  fontSize: annotationSize,
                  height: 1,
                  color: rubyColor ?? colors.onSurfaceVariant,
                ),
                locale: locale,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VerticalRun {
  const _VerticalRun({
    required this.column,
    required this.row,
    required this.base,
    required this.ruby,
    required this.bouten,
  });

  final int column;
  final int row;
  final List<String> base;
  final List<String> ruby;
  final bool bouten;
}

class _VerticalLayout {
  const _VerticalLayout(this.runs, this.columnCount, this.usedRows);

  final List<_VerticalRun> runs;
  final int columnCount;
  final int usedRows;

  factory _VerticalLayout.fromTokens(List<NovelToken> tokens, {int? rowLimit}) {
    final runs = <_VerticalRun>[];
    var column = 0;
    var row = 0;
    var usedRows = 1;

    void advanceColumn() {
      column++;
      row = 0;
    }

    void addRun(
      List<String> base, {
      List<String> ruby = const [],
      bool bouten = false,
    }) {
      if (rowLimit != null &&
          ruby.isNotEmpty &&
          base.length <= rowLimit &&
          row + base.length > rowLimit) {
        advanceColumn();
      }

      var start = 0;
      while (start < base.length) {
        if (row == rowLimit) advanceColumn();
        final end = rowLimit == null
            ? base.length
            : math.min(base.length, start + rowLimit - row);
        // 一列に入りきらないルビは、親文字の分割位置に合わせて配分します。
        final rubyStart = start * ruby.length ~/ base.length;
        final rubyEnd = end * ruby.length ~/ base.length;
        runs.add(
          _VerticalRun(
            column: column,
            row: row,
            base: base.sublist(start, end),
            ruby: ruby.sublist(rubyStart, rubyEnd),
            bouten: bouten,
          ),
        );
        row += end - start;
        usedRows = math.max(usedRows, row);
        start = end;
      }
    }

    for (final token in tokens) {
      switch (token) {
        case PlainTextToken(:final text):
          final lines = text.split('\n');
          addRun(lines.first.characters.toList());
          for (final line in lines.skip(1)) {
            advanceColumn();
            addRun(line.characters.toList());
          }
        case RubyToken(:final base, :final ruby):
          addRun(base.characters.toList(), ruby: ruby.characters.toList());
        case BoutenToken(:final text):
          addRun(text.characters.toList(), bouten: true);
      }
    }
    return _VerticalLayout(runs, column + 1, usedRows);
  }
}

class _VerticalNovelPainter extends CustomPainter {
  const _VerticalNovelPainter({
    required this.layout,
    required this.padding,
    required this.rowPitch,
    required this.columnPitch,
    required this.baseInset,
    required this.annotationInset,
    required this.baseStyle,
    required this.annotationStyle,
    required this.locale,
  });

  static const _rotated = 'ー〜～─―…‥「」『』（）()［］[]｛｝{}〈〉《》【】〔〕≪≫：；＝';
  static const _upperRight = '、。，．';
  static const _smallKana = 'ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ';

  final _VerticalLayout layout;
  final EdgeInsets padding;
  final double rowPitch;
  final double columnPitch;
  final double baseInset;
  final double annotationInset;
  final TextStyle baseStyle;
  final TextStyle annotationStyle;
  final Locale? locale;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      locale: locale,
    );
    try {
      for (final run in layout.runs) {
        final right = size.width - padding.right - run.column * columnPitch;
        final top = padding.top + run.row * rowPitch;
        for (var i = 0; i < run.base.length; i++) {
          final y = top + (i + 0.5) * rowPitch;
          _paintGlyph(
            canvas,
            painter,
            run.base[i],
            baseStyle,
            Offset(right - baseInset, y),
          );
          if (run.bouten) {
            _paintGlyph(
              canvas,
              painter,
              '・',
              annotationStyle,
              Offset(right - annotationInset, y),
            );
          }
        }
        if (run.ruby.isNotEmpty) {
          final height = run.base.length * rowPitch;
          final fontSize = annotationStyle.fontSize!;
          final step = math.min(fontSize * 1.15, height / run.ruby.length);
          final style = annotationStyle.copyWith(
            fontSize: math.min(fontSize, step),
          );
          final start = top + (height - run.ruby.length * step) / 2;
          for (var i = 0; i < run.ruby.length; i++) {
            final center = Offset(
              right - annotationInset,
              start + (i + 0.5) * step,
            );
            _paintGlyph(canvas, painter, run.ruby[i], style, center);
          }
        }
      }
    } finally {
      painter.dispose();
    }
  }

  void _paintGlyph(
    Canvas canvas,
    TextPainter painter,
    String glyph,
    TextStyle style,
    Offset center,
  ) {
    final fontSize = style.fontSize!;
    painter
      ..text = TextSpan(text: glyph, style: style)
      ..layout();
    if (_upperRight.contains(glyph)) {
      center += Offset(fontSize * 0.31, -fontSize * 0.30);
    } else if (_smallKana.contains(glyph)) {
      center += Offset(fontSize * 0.12, -fontSize * 0.11);
    }
    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (_rotated.contains(glyph)) canvas.rotate(math.pi / 2);
    final extent = math.max(painter.width, painter.height);
    if (extent > fontSize) {
      final scale = fontSize / extent;
      canvas.scale(scale);
    }
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VerticalNovelPainter oldDelegate) =>
      layout != oldDelegate.layout ||
      padding != oldDelegate.padding ||
      rowPitch != oldDelegate.rowPitch ||
      columnPitch != oldDelegate.columnPitch ||
      baseInset != oldDelegate.baseInset ||
      annotationInset != oldDelegate.annotationInset ||
      baseStyle != oldDelegate.baseStyle ||
      annotationStyle != oldDelegate.annotationStyle ||
      locale != oldDelegate.locale;
}

/// 執筆中の選択範囲に、小説でよく使う記号を挿入します。
class NovelMarkupToolbar extends StatefulWidget {
  const NovelMarkupToolbar({
    super.key,
    required this.controller,
    this.initiallyExpanded = true,
    this.onChanged,
  });

  final TextEditingController controller;
  final bool initiallyExpanded;
  final VoidCallback? onChanged;

  @override
  State<NovelMarkupToolbar> createState() => _NovelMarkupToolbarState();
}

class _NovelMarkupToolbarState extends State<NovelMarkupToolbar> {
  late bool _expanded = widget.initiallyExpanded;

  void _insert(
    String prefix, {
    String suffix = '',
    int selectedCursorFromEnd = 0,
  }) {
    final controller = widget.controller;
    final value = controller.value;
    if (value.isComposingRangeValid && !value.composing.isCollapsed) return;

    final selection = value.selection;
    final validSelection =
        selection.isValid && selection.end <= value.text.length;
    final start = validSelection ? selection.start : value.text.length;
    final end = validSelection ? selection.end : start;
    final selected = suffix.isEmpty ? '' : value.text.substring(start, end);
    final insertion = '$prefix$selected$suffix';
    final cursor = selected.isEmpty
        ? prefix.length
        : insertion.length - selectedCursorFromEnd;

    controller.value = value.copyWith(
      text: value.text.replaceRange(start, end, insertion),
      selection: TextSelection.collapsed(offset: start + cursor),
      composing: TextRange.empty,
    );
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: _expanded ? '記号ツールバーを折りたたむ' : '記号ツールバーを展開',
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            ),
            if (_expanded) ...[
              TextButton(
                onPressed: () =>
                    _insert('｜', suffix: '《》', selectedCursorFromEnd: 1),
                child: const Text('ルビ'),
              ),
              TextButton(
                onPressed: () => _insert('《《', suffix: '》》'),
                child: const Text('傍点'),
              ),
              TextButton(
                onPressed: () => _insert('「', suffix: '」'),
                child: const Text('「」'),
              ),
              TextButton(
                onPressed: () => _insert('……'),
                child: const Text('……'),
              ),
              TextButton(
                onPressed: () => _insert('──'),
                child: const Text('──'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
