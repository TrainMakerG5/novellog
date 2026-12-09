import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../analytics/word_count_log.dart';
import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';

/// グラフの描画種別（累積折れ線または日別増減棒グラフ）を表します。
enum WordCountChartMode {
  /// 総文字数の推移を表す折れ線グラフです。
  line,

  /// 日ごとの増減文字数を表す棒グラフです。
  bar,
}

/// 作品の文字数推移グラフと日別統計を表示する画面です。
class WordCountChartPage extends StatefulWidget {
  /// 文字数ログ、対象プロジェクト、任意の表示名・基準日を指定して生成します。
  const WordCountChartPage({
    super.key,
    required this.wordCountLog,
    required this.project,
    this.projectTitle,
    this.asOf,
    this.recordOnOpen = true,
  });

  /// 日別の文字数スナップショットを管理するログです。
  final WordCountLog wordCountLog;

  /// 集計対象となるプロジェクトディレクトリです。
  final Directory project;

  /// アプリバーに表示する作品名です。
  final String? projectTitle;

  /// 表示・テスト用の基準日です（省略時は現在日時を使用します）。
  final DateTime? asOf;

  /// 画面を開いた時点で最新の文字数を集計・記録するかどうかを指定します。
  final bool recordOnOpen;

  @override
  State<WordCountChartPage> createState() => _WordCountChartPageState();
}

class _WordCountChartPageState extends State<WordCountChartPage> {
  WordCountPeriod _period = WordCountPeriod.sevenDays;
  WordCountChartMode _mode = WordCountChartMode.line;

  late WordCountSummary _summary;
  late List<WordCountPoint> _points;
  String? _storageNotice;

  @override
  void initState() {
    super.initState();
    if (widget.recordOnOpen) {
      _tryRecordSnapshot();
    }
    _reloadData();
  }

  void _tryRecordSnapshot() {
    try {
      widget.wordCountLog.recordDirectorySnapshot(
        widget.project,
        date: widget.asOf,
      );
      _storageNotice = null;
    } on FileSystemException {
      _storageNotice = '最新の文字数スナップショットを保存できませんでした。保存済みの履歴のみ表示しています。';
    } on FormatException {
      _storageNotice = '最新の文字数スナップショットを保存できませんでした。保存済みの履歴のみ表示しています。';
    }
  }

  void _reloadData() {
    _summary = widget.wordCountLog.summary(widget.project, asOf: widget.asOf);
    _points = widget.wordCountLog.series(
      widget.project,
      _period,
      asOf: widget.asOf,
    );
  }

  void _refreshSnapshot() {
    _tryRecordSnapshot();
    setState(_reloadData);
    final notice = _storageNotice;
    if (notice != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NovellogTokens.of(context);
    final title = widget.projectTitle?.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          title != null && title.isNotEmpty ? '$title の文字数推移' : '文字数推移',
        ),
        actions: [
          IconButton(
            tooltip: '最新の文字数を集計',
            onPressed: _refreshSnapshot,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.all(tokens.spacing.lg),
        children: [
          Row(
            children: [
              Expanded(
                child: _SummaryCard(
                  label: '総文字数',
                  value: '${_formatInt(_summary.totalCharacters)} 文字',
                ),
              ),
              SizedBox(width: tokens.spacing.sm),
              Expanded(
                child: _SummaryCard(
                  label: '本日の増減',
                  value: '${_formatSignedInt(_summary.todayDelta)} 文字',
                  accentColor: _summary.todayDelta > 0
                      ? tokens.status.saved
                      : (_summary.todayDelta < 0 ? tokens.status.error : null),
                ),
              ),
              SizedBox(width: tokens.spacing.sm),
              Expanded(
                child: _SummaryCard(
                  label: '7日間平均',
                  value:
                      '${_formatSignedDecimal(_summary.sevenDayAverageDelta)} 文字/日',
                ),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.lg),
          SegmentedButton<WordCountPeriod>(
            segments: const [
              ButtonSegment(
                value: WordCountPeriod.sevenDays,
                label: Text('7日'),
              ),
              ButtonSegment(
                value: WordCountPeriod.thirtyDays,
                label: Text('30日'),
              ),
              ButtonSegment(value: WordCountPeriod.allTime, label: Text('全期間')),
            ],
            selected: {_period},
            onSelectionChanged: (selection) {
              setState(() {
                _period = selection.first;
                _reloadData();
              });
            },
          ),
          SizedBox(height: tokens.spacing.md),
          SegmentedButton<WordCountChartMode>(
            segments: const [
              ButtonSegment(
                value: WordCountChartMode.line,
                icon: Icon(Icons.show_chart),
                label: Text('累積推移'),
              ),
              ButtonSegment(
                value: WordCountChartMode.bar,
                icon: Icon(Icons.bar_chart),
                label: Text('日別増減'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (selection) {
              setState(() => _mode = selection.first);
            },
          ),
          SizedBox(height: tokens.spacing.lg),
          NovellogSectionCard(
            padding: EdgeInsets.all(tokens.spacing.cardPadding),
            child: _points.isEmpty
                ? ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 220),
                    child: const NovellogEmptyState(
                      icon: Icons.show_chart,
                      title: 'まだ文字数の記録がありません。',
                    ),
                  )
                : SizedBox(
                    height: 240,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: WordCountChartPainter(
                        points: _points,
                        mode: _mode,
                        colorScheme: scheme,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  static String _formatInt(int value) {
    final negative = value < 0;
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final remaining = digits.length - i;
      if (i > 0 && remaining % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(digits[i]);
    }
    return negative ? '-${buffer.toString()}' : buffer.toString();
  }

  static String _formatSignedInt(int value) {
    if (value > 0) return '+${_formatInt(value)}';
    return _formatInt(value);
  }

  static String _formatSignedDecimal(double value) {
    final rounded = (value * 10).round() / 10;
    if (rounded == 0) return '0.0';
    final prefix = rounded > 0 ? '+' : '-';
    final abs = rounded.abs();
    final whole = abs.truncate();
    final tenth = ((abs - whole) * 10).round() % 10;
    return '$prefix${_formatInt(whole)}.$tenth';
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    this.accentColor,
  });

  final String label;
  final String value;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NovellogTokens.of(context);
    return NovellogSectionCard(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.md,
        vertical: tokens.spacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          SizedBox(height: tokens.spacing.xs + 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: accentColor ?? scheme.onSurface,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// 日別文字数の折れ線グラフまたは増減棒グラフを描画するカスタムペインターです。
class WordCountChartPainter extends CustomPainter {
  /// 描画対象のデータ列、描画モード、配色を指定して生成します。
  const WordCountChartPainter({
    required this.points,
    required this.mode,
    required this.colorScheme,
  });

  /// 日付昇順のポイント一覧です。
  final List<WordCountPoint> points;

  /// 折れ線または棒グラフの描画モードです。
  final WordCountChartMode mode;

  /// テーマに合わせた配色スキームです。
  final ColorScheme colorScheme;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 0) return;

    const leftPad = 52.0;
    const rightPad = 12.0;
    const topPad = 12.0;
    const bottomPad = 28.0;
    final chartWidth = math.max(1.0, size.width - leftPad - rightPad);
    final chartHeight = math.max(1.0, size.height - topPad - bottomPad);
    final chartRect = Rect.fromLTWH(leftPad, topPad, chartWidth, chartHeight);

    final gridPaint = Paint()
      ..color = colorScheme.outlineVariant.withValues(alpha: 0.6)
      ..strokeWidth = 1;

    if (mode == WordCountChartMode.line) {
      _paintLineChart(canvas, chartRect, gridPaint);
    } else {
      _paintBarChart(canvas, chartRect, gridPaint);
    }
    _paintXAxisLabels(canvas, chartRect);
  }

  void _paintLineChart(Canvas canvas, Rect rect, Paint gridPaint) {
    var maxValue = 0;
    for (final point in points) {
      if (point.totalCharacters > maxValue) maxValue = point.totalCharacters;
    }
    final upper = maxValue == 0 ? 100.0 : _niceUpperBound(maxValue.toDouble());

    for (var i = 0; i <= 4; i++) {
      final ratio = i / 4.0;
      final y = rect.bottom - rect.height * ratio;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), gridPaint);
      _drawYLabel(canvas, (upper * ratio).round().toString(), rect.left - 6, y);
    }

    final offsets = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final x = points.length == 1
          ? rect.center.dx
          : rect.left + rect.width * (i / (points.length - 1));
      final y =
          rect.bottom -
          rect.height * (points[i].totalCharacters / upper).clamp(0.0, 1.0);
      offsets.add(Offset(x, y));
    }

    if (offsets.length >= 2) {
      final areaPath = Path()..moveTo(offsets.first.dx, rect.bottom);
      for (final offset in offsets) {
        areaPath.lineTo(offset.dx, offset.dy);
      }
      areaPath
        ..lineTo(offsets.last.dx, rect.bottom)
        ..close();

      final fillPaint = Paint()
        ..color = colorScheme.primary.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill;
      canvas.drawPath(areaPath, fillPaint);

      final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (var i = 1; i < offsets.length; i++) {
        linePath.lineTo(offsets[i].dx, offsets[i].dy);
      }
      final linePaint = Paint()
        ..color = colorScheme.primary
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(linePath, linePaint);
    }

    final dotPaint = Paint()..color = colorScheme.primary;
    final radius = points.length > 20 ? 2.5 : 4.0;
    for (final offset in offsets) {
      canvas.drawCircle(offset, radius, dotPaint);
    }
  }

  void _paintBarChart(Canvas canvas, Rect rect, Paint gridPaint) {
    var maxAbs = 0;
    var hasNegative = false;
    for (final point in points) {
      if (point.delta < 0) hasNegative = true;
      final abs = point.delta.abs();
      if (abs > maxAbs) maxAbs = abs;
    }
    final upper = maxAbs == 0 ? 100.0 : _niceUpperBound(maxAbs.toDouble());
    final zeroY = hasNegative ? rect.center.dy : rect.bottom;
    final positiveHeight = zeroY - rect.top;
    final negativeHeight = rect.bottom - zeroY;

    final gridSteps = hasNegative
        ? [-1.0, -0.5, 0.0, 0.5, 1.0]
        : [0.0, 0.5, 1.0];
    for (final step in gridSteps) {
      final y = step >= 0
          ? zeroY - positiveHeight * step
          : zeroY + negativeHeight * (-step);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), gridPaint);
      _drawYLabel(canvas, (upper * step).round().toString(), rect.left - 6, y);
    }

    final slotWidth = rect.width / points.length;
    final barWidth = math.max(2.0, math.min(24.0, slotWidth * 0.62));
    final positivePaint = Paint()..color = colorScheme.primary;
    final negativePaint = Paint()..color = colorScheme.error;

    for (var i = 0; i < points.length; i++) {
      final delta = points[i].delta;
      if (delta == 0) continue;
      final cx = rect.left + slotWidth * (i + 0.5);
      final left = cx - barWidth / 2;
      final right = cx + barWidth / 2;
      if (delta > 0) {
        final h = positiveHeight * (delta / upper).clamp(0.0, 1.0);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(left, zeroY - h, right, zeroY),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          positivePaint,
        );
      } else {
        final h = negativeHeight * ((-delta) / upper).clamp(0.0, 1.0);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(left, zeroY, right, zeroY + h),
            bottomLeft: const Radius.circular(3),
            bottomRight: const Radius.circular(3),
          ),
          negativePaint,
        );
      }
    }
  }

  void _paintXAxisLabels(Canvas canvas, Rect rect) {
    final count = points.length;
    final step = count <= 7
        ? 1
        : count <= 16
        ? 3
        : math.max(1, (count / 5).ceil());

    for (var i = 0; i < count; i++) {
      final isEdge = i == 0 || i == count - 1;
      if (!isEdge && i % step != 0) continue;
      if (!isEdge && count - 1 - i < step / 2) continue;

      final x = mode == WordCountChartMode.line && count > 1
          ? rect.left + rect.width * (i / (count - 1))
          : rect.left + (rect.width / count) * (i + 0.5);
      final date = points[i].date;
      final painter = TextPainter(
        text: TextSpan(
          text: '${date.month}/${date.day}',
          style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x - painter.width / 2)
          .clamp(rect.left, math.max(rect.left, rect.right - painter.width))
          .toDouble();
      painter.paint(canvas, Offset(dx, rect.bottom + 6));
    }
  }

  void _drawYLabel(Canvas canvas, String text, double rightX, double centerY) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(math.max(0, rightX - painter.width), centerY - painter.height / 2),
    );
  }

  static double _niceUpperBound(double rawMax) {
    if (rawMax <= 10) return 10;
    final magnitude = math.pow(10, (math.log(rawMax) / math.ln10).floor());
    final normalized = rawMax / magnitude;
    final nice = normalized <= 1
        ? 1
        : normalized <= 2
        ? 2
        : normalized <= 5
        ? 5
        : 10;
    return nice * magnitude.toDouble();
  }

  @override
  bool shouldRepaint(covariant WordCountChartPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.mode != mode ||
      oldDelegate.colorScheme != colorScheme;
}
