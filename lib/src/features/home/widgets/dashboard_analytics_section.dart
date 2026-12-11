import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../../theme/app_theme.dart';
import '../../../models/access_log.dart';

class DashboardAnalyticsSection extends StatelessWidget {
  final List<AccessLog> logs;
  final bool isDark;

  const DashboardAnalyticsSection({
    super.key,
    required this.logs,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    if (logs.isEmpty) return const SizedBox.shrink();

    // 1. Ratio Breakdown
    final entriesCount = logs.where((l) => l.action == 'ENTRY').length;
    final exitsCount = logs.where((l) => l.action == 'EXIT').length;
    final deniedCount = logs.where((l) => l.action == 'DENIED').length;
    final totalScans = logs.length;

    // 2. Hourly Distribution (0..23)
    final List<int> hourlyBins = List.filled(24, 0);
    for (final log in logs) {
      final hour = log.timestamp.hour;
      hourlyBins[hour]++;
    }

    int maxHourCount = 1;
    for (final count in hourlyBins) {
      if (count > maxHourCount) maxHourCount = count;
    }

    final cardBg = isDark ? AppTheme.darkCardBg : Colors.white;
    final cardBorder = isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: cardBorder, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'CAMPUS TRAFFIC ANALYTICS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                  color: Color(0xFF9CA3AF),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primaryPurple.withAlpha(35),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$totalScans Filtered Scans',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primaryPurple,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Donut Chart & Legend Row
          Row(
            children: [
              SizedBox(
                width: 90,
                height: 90,
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 24,
                    sections: [
                      if (entriesCount > 0)
                        PieChartSectionData(
                          value: entriesCount.toDouble(),
                          color: AppTheme.colorEntry,
                          showTitle: false,
                          radius: 18,
                        ),
                      if (exitsCount > 0)
                        PieChartSectionData(
                          value: exitsCount.toDouble(),
                          color: AppTheme.colorExit,
                          showTitle: false,
                          radius: 18,
                        ),
                      if (deniedCount > 0)
                        PieChartSectionData(
                          value: deniedCount.toDouble(),
                          color: AppTheme.colorDenied,
                          showTitle: false,
                          radius: 18,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  children: [
                    _buildLegendRow(
                      label: 'Entries',
                      count: entriesCount,
                      percentage: totalScans > 0 ? (entriesCount / totalScans) * 100 : 0,
                      color: AppTheme.colorEntry,
                    ),
                    const SizedBox(height: 6),
                    _buildLegendRow(
                      label: 'Exits',
                      count: exitsCount,
                      percentage: totalScans > 0 ? (exitsCount / totalScans) * 100 : 0,
                      color: AppTheme.colorExit,
                    ),
                    if (deniedCount > 0) ...[
                      const SizedBox(height: 6),
                      _buildLegendRow(
                        label: 'Denied',
                        count: deniedCount,
                        percentage: (deniedCount / totalScans) * 100,
                        color: AppTheme.colorDenied,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          const Divider(height: 1),
          const SizedBox(height: 14),

          const Text(
            'HOURLY SCAN VOLUME (00:00 - 23:00)',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              color: Color(0xFF9CA3AF),
            ),
          ),

          const SizedBox(height: 12),

          // 24-Hour Distribution Histogram
          SizedBox(
            height: 100,
            child: BarChart(
              BarChartData(
                maxY: maxHourCount.toDouble() * 1.15,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 18,
                      getTitlesWidget: (val, meta) {
                        final hour = val.toInt();
                        if (hour == 6 || hour == 10 || hour == 14 || hour == 18 || hour == 22) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text(
                              '${hour}h',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Theme.of(context).colorScheme.secondary,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
                barGroups: List.generate(24, (index) {
                  final val = hourlyBins[index].toDouble();
                  return BarChartGroupData(
                    x: index,
                    barRods: [
                      BarChartRodData(
                        toY: val,
                        color: val > 0 ? AppTheme.primaryPurple : Colors.transparent,
                        width: 7,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendRow({
    required String label,
    required int count,
    required double percentage,
    required Color color,
  }) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
        ),
        const Spacer(),
        Text(
          '$count (${percentage.toStringAsFixed(0)}%)',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 12,
            color: color,
          ),
        ),
      ],
    );
  }
}