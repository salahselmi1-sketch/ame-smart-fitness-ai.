import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';

/// Simple time-series line chart. [points] are (date, value) sorted ascending.
class TrendChart extends StatelessWidget {
  final List<(DateTime, double)> points;
  final Color color;
  final double height;
  final String? unit;
  const TrendChart(this.points, {super.key, this.color = AmeColors.green, this.height = 180, this.unit});

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return SizedBox(height: 60, child: Center(child: Text(points.isEmpty ? '—' : '${points.first.$2}${unit ?? ''}')));
    }
    final t0 = points.first.$1;
    final spots = [
      for (final p in points) FlSpot(p.$1.difference(t0).inHours / 24.0, p.$2),
    ];
    final ys = points.map((p) => p.$2);
    final minY = ys.reduce((a, b) => a < b ? a : b), maxY = ys.reduce((a, b) => a > b ? a : b);
    final pad = (maxY - minY).abs() < 1e-6 ? 1.0 : (maxY - minY) * 0.15;
    return SizedBox(
      height: height,
      child: LineChart(LineChartData(
        minY: minY - pad,
        maxY: maxY + pad,
        gridData: FlGridData(show: true, drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(color: Colors.white10, strokeWidth: 1)),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  interval: (spots.last.x / 4).clamp(1, 365).toDouble(),
                  getTitlesWidget: (v, m) {
                    final d = t0.add(Duration(hours: (v * 24).round()));
                    return Text('${d.day}/${d.month}', style: const TextStyle(fontSize: 9));
                  })),
          leftTitles: AxisTitles(
              sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 36,
                  getTitlesWidget: (v, m) => Text(v.toStringAsFixed(v.abs() >= 100 ? 0 : 1),
                      style: const TextStyle(fontSize: 9)))),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            preventCurveOverShooting: true,
            color: color,
            barWidth: 3,
            dotData: FlDotData(show: spots.length < 25),
            belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.15)),
          ),
        ],
      )),
    );
  }
}

class SimpleBars extends StatelessWidget {
  final List<(String, double)> bars;
  final Color color;
  const SimpleBars(this.bars, {super.key, this.color = AmeColors.green});
  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox(height: 40, child: Center(child: Text('—')));
    return SizedBox(
      height: 170,
      child: BarChart(BarChartData(
        borderData: FlBorderData(show: false),
        gridData: const FlGridData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 30)),
          bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 26,
                  getTitlesWidget: (v, m) {
                    final i = v.toInt();
                    if (i < 0 || i >= bars.length) return const SizedBox();
                    final s = bars[i].$1;
                    return Text(s.length > 6 ? s.substring(0, 6) : s, style: const TextStyle(fontSize: 9));
                  })),
        ),
        barGroups: [
          for (var i = 0; i < bars.length; i++)
            BarChartGroupData(x: i, barRods: [BarChartRodData(toY: bars[i].$2, color: color, width: 14)]),
        ],
      )),
    );
  }
}
