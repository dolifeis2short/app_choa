import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// Standard color palette for Moving Average (이동평균선) lines.
const List<Color> kMaColorPalette = [
  Color(0xFF22C55E), // Green (MA5)
  Color(0xFFF59E0B), // Amber (MA20)
  Color(0xFFA855F7), // Purple (MA60)
  Color(0xFF06B6D4), // Cyan (MA120)
  Color(0xFFEC4899), // Pink
  Color(0xFFEF4444), // Red
];

/// Configuration for a single Simple Moving Average (SMA) overlay line.
class MovingAverageConfig {
  const MovingAverageConfig({
    required this.period,
    required this.color,
    this.enabled = true,
  });

  final int period;
  final Color color;
  final bool enabled;

  MovingAverageConfig copyWith({
    int? period,
    Color? color,
    bool? enabled,
  }) {
    return MovingAverageConfig(
      period: period ?? this.period,
      color: color ?? this.color,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'period': period,
        'color': color.toARGB32(),
        'enabled': enabled,
      };

  static MovingAverageConfig? fromJson(dynamic raw, int fallbackIndex) {
    if (raw is! Map) return null;
    final rawPeriod = raw['period'];
    final period = rawPeriod is int
        ? rawPeriod
        : int.tryParse(rawPeriod?.toString() ?? '');
    if (period == null || period < 2 || period > 500) return null;
    final rawColor = raw['color'];
    final colorValue = rawColor is int
        ? rawColor
        : int.tryParse(rawColor?.toString() ?? '');
    final color = colorValue != null
        ? Color(colorValue)
        : kMaColorPalette[fallbackIndex % kMaColorPalette.length];
    final enabled = raw['enabled'] != false;
    return MovingAverageConfig(
      period: period,
      color: color,
      enabled: enabled,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MovingAverageConfig &&
        other.period == period &&
        other.color.toARGB32() == color.toARGB32() &&
        other.enabled == enabled;
  }

  @override
  int get hashCode => Object.hash(period, color.toARGB32(), enabled);
}

const List<MovingAverageConfig> kDefaultMovingAverages = [
  MovingAverageConfig(period: 5, color: Color(0xFF22C55E), enabled: true),
  MovingAverageConfig(period: 20, color: Color(0xFFF59E0B), enabled: true),
  MovingAverageConfig(period: 60, color: Color(0xFFA855F7), enabled: true),
  MovingAverageConfig(period: 120, color: Color(0xFF06B6D4), enabled: true),
];

/// Computes Simple Moving Average values aligned with [candles], optionally
/// seeded with preceding [warmupCandles] so zoomed/short-range viewports retain
/// continuous rolling averages from the very first visible candle.
List<double?> computeSmaSeries(
  List<CandlePointData> candles,
  int period, {
  List<CandlePointData> warmupCandles = const [],
}) {
  final result = List<double?>.filled(candles.length, null);
  if (period < 2 || candles.isEmpty) return result;

  final firstVisibleEpoch = candles.first.epochSeconds;
  final validWarmup = warmupCandles.isEmpty
      ? const <CandlePointData>[]
      : warmupCandles
          .where((c) => c.epochSeconds < firstVisibleEpoch && c.close.isFinite)
          .toList(growable: false);

  final warmupLen = validWarmup.length;
  final totalLen = warmupLen + candles.length;
  if (totalLen < period) return result;

  double closeAt(int idx) =>
      idx < warmupLen ? validWarmup[idx].close : candles[idx - warmupLen].close;

  double sum = 0;
  for (int i = 0; i < totalLen; i++) {
    sum += closeAt(i);
    if (i >= period) {
      sum -= closeAt(i - period);
    }
    if (i >= period - 1 && i >= warmupLen) {
      result[i - warmupLen] = sum / period;
    }
  }
  return result;
}

class _RenderedMaLine {
  const _RenderedMaLine({
    required this.period,
    required this.color,
    required this.values,
  });

  final int period;
  final Color color;
  final List<double?> values;
}

/// Native interactive candlestick + moving average + volume histogram chart
/// built with CustomPainter for smooth 120Hz rendering on Galaxy S24.
class CandlestickChart extends StatefulWidget {
  const CandlestickChart({
    super.key,
    required this.candles,
    this.warmupCandles = const [],
    required this.interval,
    required this.currency,
    this.movingAverages = kDefaultMovingAverages,
    this.onCandleSelected,
  });

  final List<CandlePointData> candles;
  final List<CandlePointData> warmupCandles;
  final String interval;
  final String currency;
  final List<MovingAverageConfig> movingAverages;
  final ValueChanged<CandlePointData?>? onCandleSelected;

  @override
  State<CandlestickChart> createState() => _CandlestickChartState();
}

class _CandlestickChartState extends State<CandlestickChart> {
  static const double _rightAxisWidth = 64.0;
  static const double _bottomAxisHeight = 22.0;

  int? _selectedIndex;
  int _visibleCount = 60;
  int _endIndex = 0;

  @override
  void initState() {
    super.initState();
    _resetViewport();
  }

  @override
  void didUpdateWidget(covariant CandlestickChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.candles != widget.candles ||
        oldWidget.interval != widget.interval) {
      _resetViewport();
    }
  }

  void _resetViewport() {
    final len = widget.candles.length;
    _endIndex = len;
    _visibleCount = len.clamp(10, 90);
    _selectedIndex = null;
  }

  int get _startIndex => math.max(0, _endIndex - _visibleCount);

  List<CandlePointData> get _visibleCandles {
    if (widget.candles.isEmpty) return const [];
    return widget.candles.sublist(
      _startIndex.clamp(0, widget.candles.length),
      _endIndex.clamp(0, widget.candles.length),
    );
  }

  List<_RenderedMaLine> _computeVisibleMaLines() {
    if (widget.candles.isEmpty) return const [];
    final start = _startIndex.clamp(0, widget.candles.length);
    final end = _endIndex.clamp(0, widget.candles.length);
    final out = <_RenderedMaLine>[];
    for (final cfg in widget.movingAverages) {
      if (!cfg.enabled || cfg.period < 2) continue;
      final full = computeSmaSeries(
        widget.candles,
        cfg.period,
        warmupCandles: widget.warmupCandles,
      );
      final sliced = full.sublist(start, end);
      if (sliced.any((v) => v != null)) {
        out.add(
          _RenderedMaLine(
            period: cfg.period,
            color: cfg.color,
            values: sliced,
          ),
        );
      }
    }
    return out;
  }

  void _zoomIn() {
    if (widget.candles.length <= 15) return;
    setState(() {
      _visibleCount = (_visibleCount * 0.7).round().clamp(
        15,
        widget.candles.length,
      );
      _selectedIndex = null;
    });
  }

  void _zoomOut() {
    setState(() {
      _visibleCount = (_visibleCount * 1.4).round().clamp(
        15,
        math.max(15, widget.candles.length),
      );
      if (_endIndex < _visibleCount) {
        _endIndex = math.min(widget.candles.length, _visibleCount);
      }
      _selectedIndex = null;
    });
  }

  void _fitAll() {
    setState(() {
      _endIndex = widget.candles.length;
      _visibleCount = math.max(10, widget.candles.length);
      _selectedIndex = null;
    });
    widget.onCandleSelected?.call(
      widget.candles.isNotEmpty ? widget.candles.last : null,
    );
  }

  void _panBy(int deltaCandles) {
    if (widget.candles.isEmpty) return;
    final minEnd = math.min(widget.candles.length, _visibleCount);
    final nextEnd = (_endIndex + deltaCandles).clamp(
      minEnd,
      widget.candles.length,
    );
    if (nextEnd != _endIndex) {
      setState(() {
        _endIndex = nextEnd;
        _selectedIndex = null;
      });
    }
  }

  void _selectAtDx(double dx, double plotWidth) {
    final visible = _visibleCandles;
    if (visible.isEmpty || plotWidth <= 0) return;

    final clampedX = dx.clamp(0.0, plotWidth - 0.01);
    final idx = ((clampedX / plotWidth) * visible.length).floor().clamp(
      0,
      visible.length - 1,
    );

    if (idx != _selectedIndex) {
      HapticFeedback.selectionClick();
      setState(() => _selectedIndex = idx);
      widget.onCandleSelected?.call(visible[idx]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final visible = _visibleCandles;
    final visibleMaLines = _computeVisibleMaLines();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact zoom / pan toolbar
        Row(
          children: [
            Expanded(
              child: Text(
                '터치·드래그로 봉별 시세 확인',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 4),
            _ChartMiniButton(
              icon: Icons.chevron_left_rounded,
              tooltip: '이전 봉',
              onTap: _startIndex > 0
                  ? () => _panBy(-math.max(5, _visibleCount ~/ 4))
                  : null,
            ),
            _ChartMiniButton(
              icon: Icons.chevron_right_rounded,
              tooltip: '최근 봉',
              onTap: _endIndex < widget.candles.length
                  ? () => _panBy(math.max(5, _visibleCount ~/ 4))
                  : null,
            ),
            const SizedBox(width: 4),
            _ChartMiniButton(
              icon: Icons.add_rounded,
              tooltip: '확대',
              onTap: _visibleCount > 15 ? _zoomIn : null,
            ),
            _ChartMiniButton(
              icon: Icons.remove_rounded,
              tooltip: '축소',
              onTap: _visibleCount < widget.candles.length ? _zoomOut : null,
            ),
            _ChartMiniButton(
              icon: Icons.fit_screen_rounded,
              tooltip: '전체 보기',
              onTap: _fitAll,
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final plotWidth = math.max(
              1.0,
              constraints.maxWidth - _rightAxisWidth,
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _selectAtDx(d.localPosition.dx, plotWidth),
              onHorizontalDragStart: (d) =>
                  _selectAtDx(d.localPosition.dx, plotWidth),
              onHorizontalDragUpdate: (d) =>
                  _selectAtDx(d.localPosition.dx, plotWidth),
              onLongPressStart: (d) =>
                  _selectAtDx(d.localPosition.dx, plotWidth),
              onLongPressMoveUpdate: (d) =>
                  _selectAtDx(d.localPosition.dx, plotWidth),
              child: SizedBox(
                height: 290,
                width: constraints.maxWidth,
                child: CustomPaint(
                  painter: _CandlestickPainter(
                    candles: visible,
                    maLines: visibleMaLines,
                    maSignature: widget.movingAverages,
                    interval: widget.interval,
                    currency: widget.currency,
                    selectedIndex: _selectedIndex,
                    isDark: isDark,
                    rightAxisWidth: _rightAxisWidth,
                    bottomAxisHeight: _bottomAxisHeight,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ChartMiniButton extends StatelessWidget {
  const _ChartMiniButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(
            icon,
            size: 18,
            color: onTap != null
                ? cs.onSurfaceVariant
                : cs.onSurfaceVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }
}

class _CandlestickPainter extends CustomPainter {
  const _CandlestickPainter({
    required this.candles,
    required this.maLines,
    required this.maSignature,
    required this.interval,
    required this.currency,
    required this.selectedIndex,
    required this.isDark,
    required this.rightAxisWidth,
    required this.bottomAxisHeight,
  });

  final List<CandlePointData> candles;
  final List<_RenderedMaLine> maLines;
  final List<MovingAverageConfig> maSignature;
  final String interval;
  final String currency;
  final int? selectedIndex;
  final bool isDark;
  final double rightAxisWidth;
  final double bottomAxisHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) return;

    final plotWidth = size.width - rightAxisWidth;
    final totalPlotHeight = size.height - bottomAxisHeight;
    final priceTop = 8.0;
    final priceHeight = totalPlotHeight * 0.74 - priceTop;
    final volumeTop = totalPlotHeight * 0.78;
    final volumeHeight = totalPlotHeight - volumeTop - 2.0;

    final gridColor = isDark
        ? const Color(0xFF1F2937)
        : const Color(0xFFE2E8F0);
    final labelColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);
    final crosshairColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF475569);

    double minPrice = double.infinity;
    double maxPrice = -double.infinity;
    double maxVol = 0;

    for (final c in candles) {
      if (c.low < minPrice) minPrice = c.low;
      if (c.high > maxPrice) maxPrice = c.high;
      if (c.volume > maxVol) maxVol = c.volume;
    }
    for (final ma in maLines) {
      for (final val in ma.values) {
        if (val == null) continue;
        if (val < minPrice) minPrice = val;
        if (val > maxPrice) maxPrice = val;
      }
    }

    if (minPrice == maxPrice) {
      minPrice -= 1;
      maxPrice += 1;
    } else {
      final pad = (maxPrice - minPrice) * 0.08;
      minPrice -= pad;
      maxPrice += pad;
    }

    double priceToY(double price) {
      final ratio = (maxPrice - price) / (maxPrice - minPrice);
      return priceTop + ratio * priceHeight;
    }

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    // Horizontal price grid + right axis labels
    const gridSteps = 4;
    for (int i = 0; i <= gridSteps; i++) {
      final t = i / gridSteps;
      final y = priceTop + t * priceHeight;
      canvas.drawLine(Offset(0, y), Offset(plotWidth, y), gridPaint);

      final priceVal = maxPrice - t * (maxPrice - minPrice);
      final priceText = currency.toUpperCase() == 'KRW'
          ? priceVal.round().toString()
          : priceVal.toStringAsFixed(priceVal >= 100 ? 1 : 2);

      _drawText(
        canvas,
        priceText,
        Offset(plotWidth + 6, y - 6),
        TextStyle(fontSize: 10, color: labelColor, fontWeight: FontWeight.w500),
      );
    }

    // Divider line separating price and volume
    canvas.drawLine(
      Offset(0, volumeTop - 4),
      Offset(plotWidth, volumeTop - 4),
      gridPaint,
    );

    // Draw candles and volume bars
    final step = plotWidth / candles.length;
    final bodyWidth = (step * 0.66).clamp(1.6, 12.0);

    for (int i = 0; i < candles.length; i++) {
      final c = candles[i];
      final cx = (i + 0.5) * step;
      final color = c.isUp ? ChoaColors.priceUp : ChoaColors.priceDown;

      final wickPaint = Paint()
        ..color = color
        ..strokeWidth = math.max(1.0, math.min(1.6, step * 0.16));

      final highY = priceToY(c.high);
      final lowY = priceToY(c.low);
      final openY = priceToY(c.open);
      final closeY = priceToY(c.close);

      canvas.drawLine(Offset(cx, highY), Offset(cx, lowY), wickPaint);

      final topY = math.min(openY, closeY);
      final botY = math.max(openY, closeY);
      final bodyHeight = math.max(1.3, botY - topY);

      final bodyPaint = Paint()..color = color;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(cx, topY + bodyHeight / 2),
          width: bodyWidth,
          height: bodyHeight,
        ),
        bodyPaint,
      );

      // Volume bar
      if (maxVol > 0 && c.volume > 0) {
        final volH = (c.volume / maxVol) * volumeHeight;
        final volPaint = Paint()..color = color.withValues(alpha: 0.30);
        canvas.drawRect(
          Rect.fromLTWH(
            cx - bodyWidth / 2,
            volumeTop + (volumeHeight - volH),
            bodyWidth,
            volH,
          ),
          volPaint,
        );
      }
    }

    // Overlay Moving Average (MA) lines with subtle contrast halo for legibility over candles
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, priceTop - 2, plotWidth, priceHeight + 4));
    final haloColor = isDark
        ? Colors.black.withValues(alpha: 0.48)
        : Colors.white.withValues(alpha: 0.72);
    for (final ma in maLines) {
      final path = Path();
      bool started = false;
      int pointsCount = 0;
      Offset? singlePoint;
      for (int i = 0; i < ma.values.length && i < candles.length; i++) {
        final val = ma.values[i];
        if (val == null || !val.isFinite) {
          started = false;
          continue;
        }
        final cx = (i + 0.5) * step;
        final cy = priceToY(val);
        if (!started) {
          path.moveTo(cx, cy);
          started = true;
          singlePoint = Offset(cx, cy);
        } else {
          path.lineTo(cx, cy);
        }
        pointsCount++;
      }
      if (pointsCount >= 2) {
        final haloPaint = Paint()
          ..color = haloColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true;
        final maPaint = Paint()
          ..color = ma.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true;
        canvas.drawPath(path, haloPaint);
        canvas.drawPath(path, maPaint);
      } else if (pointsCount == 1 && singlePoint != null) {
        canvas.drawCircle(singlePoint, 2.8, Paint()..color = ma.color);
      }
    }
    canvas.restore();

    // Bottom X-axis time labels (3 points: start, middle, end)
    final labelIndices = <int>{
      0,
      candles.length ~/ 2,
      candles.length - 1,
    }.toList()..sort();
    for (final idx in labelIndices) {
      final c = candles[idx];
      final label = formatCandleLabel(c.timestamp, interval);
      final cx = (idx + 0.5) * step;
      final dx = (cx - 28).clamp(0.0, math.max(0.0, plotWidth - 62)).toDouble();
      _drawText(
        canvas,
        label,
        Offset(dx, totalPlotHeight + 4),
        TextStyle(fontSize: 10, color: labelColor),
      );
    }

    // Current (last) close price badge on right axis
    final activeIdx = selectedIndex ?? (candles.length - 1);
    final active = candles[activeIdx.clamp(0, candles.length - 1)];
    final activeY = priceToY(active.close);

    // Crosshair when user explicitly selects a candle
    if (selectedIndex != null) {
      final cx = (activeIdx + 0.5) * step;
      final dashPaint = Paint()
        ..color = crosshairColor.withValues(alpha: 0.7)
        ..strokeWidth = 1.0;
      _drawDashedLine(
        canvas,
        Offset(cx, priceTop),
        Offset(cx, totalPlotHeight),
        dashPaint,
      );
      _drawDashedLine(
        canvas,
        Offset(0, activeY),
        Offset(plotWidth, activeY),
        dashPaint,
      );

      // Highlight MA crosshair markers on the selected bar
      for (final ma in maLines) {
        if (activeIdx >= 0 && activeIdx < ma.values.length) {
          final val = ma.values[activeIdx];
          if (val != null && val.isFinite) {
            final cy = priceToY(val);
            if (cy >= priceTop && cy <= priceTop + priceHeight) {
              canvas.drawCircle(
                Offset(cx, cy),
                4.4,
                Paint()..color = isDark ? const Color(0xFF171C26) : Colors.white,
              );
              canvas.drawCircle(
                Offset(cx, cy),
                3.2,
                Paint()..color = ma.color,
              );
            }
          }
        }
      }
    }

    // Active price pill on right axis
    final pillColor = active.isUp ? ChoaColors.priceUp : ChoaColors.priceDown;
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(plotWidth + 2, activeY - 9, rightAxisWidth - 4, 18),
      const Radius.circular(4),
    );
    canvas.drawRRect(pillRect, Paint()..color = pillColor);
    final activeLabel = currency.toUpperCase() == 'KRW'
        ? active.close.round().toString()
        : active.close.toStringAsFixed(active.close >= 100 ? 1 : 2);
    _drawText(
      canvas,
      activeLabel,
      Offset(plotWidth + 6, activeY - 6),
      const TextStyle(
        fontSize: 10,
        color: Colors.white,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const dash = 4.0;
    const gap = 3.0;
    final total = (p2 - p1).distance;
    if (total <= 0) return;
    final dir = (p2 - p1) / total;
    double dist = 0;
    while (dist < total) {
      final next = math.min(dist + dash, total);
      canvas.drawLine(p1 + dir * dist, p1 + dir * next, paint);
      dist += dash + gap;
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, offset);
  }

  bool _sameMaConfigs(
    List<MovingAverageConfig> a,
    List<MovingAverageConfig> b,
  ) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant _CandlestickPainter oldDelegate) {
    return oldDelegate.candles != candles ||
        !_sameMaConfigs(oldDelegate.maSignature, maSignature) ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.isDark != isDark ||
        oldDelegate.interval != interval;
  }
}
