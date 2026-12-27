import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/session_pairing_engine.dart';
import '../../../providers/firestore_provider.dart';

class StudentProfilePage extends ConsumerWidget {
  final StudentMetrics student;

  const StudentProfilePage({super.key, required this.student});

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes % 60;
    final seconds = d.inSeconds % 60;

    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    if (minutes > 0) {
      return seconds > 0 ? '${minutes}m ${seconds}s' : '${minutes}m';
    }
    return '${seconds}s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allLogs = ref.watch(accessLogsProvider);
    final metrics = SessionPairingEngine.computeStudentMetrics(
      enrollment: student.enrollment,
      allLogs: allLogs,
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isOnCampus = metrics.isOnCampusToday;

    final now = DateTime.now();
    Duration todayStay = Duration.zero;
    for (final day in metrics.dailyActivities) {
      if (day.date.year == now.year &&
          day.date.month == now.month &&
          day.date.day == now.day) {
        todayStay = day.totalCompletedDuration;
        break;
      }
    }

    final statusColor = isOnCampus ? AppTheme.colorEntry : AppTheme.colorExit;

    final cardBg = isDark ? AppTheme.darkCardBg : Colors.white;
    final cardBorder = isDark
        ? AppTheme.darkCardBorder
        : AppTheme.lightCardBorder;

    return Scaffold(
      appBar: AppBar(title: const Text('STUDENT PROFILE')),
      body: SafeArea(
        child: CustomScrollView(
          physics: const ClampingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 12.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Profile Header Card
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: cardBorder, width: 2),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x14000000),
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: [
                                      statusColor.withAlpha(80),
                                      statusColor,
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.person,
                                  color: Colors.white,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      metrics.name,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      metrics.enrollment,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withAlpha(35),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: statusColor,
                                    width: 1.5,
                                  ),
                                ),
                                child: Text(
                                  isOnCampus ? 'IN CAMPUS' : 'OUT OF CAMPUS',
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1D143C)
                                  : const Color(0xFFF4F2FB),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.school_rounded,
                                  size: 16,
                                  color: AppTheme.primaryPurple,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${metrics.department}  •  Semester ${metrics.sem}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Summary Metrics Grid
                    Row(
                      children: [
                        Expanded(
                          child: _buildMetricTile(
                            title: 'TODAY STAY',
                            value: todayStay.inSeconds > 0
                                ? _formatDuration(todayStay)
                                : '--',
                            color: AppTheme.colorShield,
                            cardBg: cardBg,
                            cardBorder: cardBorder,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricTile(
                            title: 'AVG DAILY STAY',
                            value: metrics.averageCampusDuration.inSeconds > 0
                                ? _formatDuration(metrics.averageCampusDuration)
                                : '--',
                            color: AppTheme.colorEntry,
                            cardBg: cardBg,
                            cardBorder: cardBorder,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricTile(
                            title: 'TOTAL LOGGED',
                            value: metrics.totalCampusDuration.inSeconds > 0
                                ? _formatDuration(metrics.totalCampusDuration)
                                : '--',
                            color: AppTheme.primaryPurple,
                            cardBg: cardBg,
                            cardBorder: cardBorder,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    const Text(
                      'DAILY ATTENDANCE & SESSION BREAKDOWN',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),

            // Daily Grouped Multi-Session Feed
            metrics.dailyActivities.isEmpty
                ? const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Center(
                        child: Text(
                          'No individual activity registered',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ),
                    ),
                  )
                : SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.builder(
                      itemCount: metrics.dailyActivities.length,
                      itemBuilder: (context, index) {
                        final dayActivity = metrics.dailyActivities[index];
                        return _buildDailyActivitySection(
                          dayActivity,
                          isDark,
                          cardBg,
                          cardBorder,
                        );
                      },
                    ),
                  ),

            const SliverToBoxAdapter(child: SizedBox(height: 30)),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyActivitySection(
    DailyCampusActivity day,
    bool isDark,
    Color cardBg,
    Color cardBorder,
  ) {
    final dateStr = DateFormat('EEE, dd MMM yyyy').format(day.date);
    final hasDuration = day.totalCompletedDuration > Duration.zero;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cardBorder, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Calendar Day Total Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1F1545) : const Color(0xFFEEEAF8),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_month_rounded,
                      size: 15,
                      color: AppTheme.primaryPurple,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      dateStr,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: day.hasActiveSession
                        ? AppTheme.colorEntry.withAlpha(40)
                        : (hasDuration
                              ? AppTheme.primaryPurple.withAlpha(40)
                              : Colors.grey.withAlpha(30)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    day.hasActiveSession
                        ? 'Active • Total: ${_formatDuration(day.totalCompletedDuration)}'
                        : (hasDuration
                              ? 'Total Stay: ${_formatDuration(day.totalCompletedDuration)}'
                              : 'Single Tap'),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      color: day.hasActiveSession
                          ? AppTheme.colorEntry
                          : (hasDuration
                                ? AppTheme.primaryPurple
                                : const Color(0xFF9CA3AF)),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Log Events with Precise Session Badges
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: day.logs.map((log) {
                final isEntry = log.action == 'ENTRY';
                final isDenied = log.action == 'DENIED';

                final badgeColor = isDenied
                    ? AppTheme.colorDenied
                    : (isEntry ? AppTheme.colorEntry : AppTheme.colorExit);

                CampusSession? matchedSession;
                for (final s in day.sessions) {
                  final isExitMatch =
                      (s.exitLog?.logId.isNotEmpty == true &&
                          s.exitLog?.logId == log.logId) ||
                      (s.exitLog?.timestamp == log.timestamp &&
                          s.exitLog?.action == log.action);

                  if (isExitMatch) {
                    matchedSession = s;
                    break;
                  }
                }

                final showDurationBadge =
                    !isEntry &&
                    matchedSession != null &&
                    matchedSession.status == SessionStatus.completed &&
                    matchedSession.duration != null;

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        log.action,
                        style: TextStyle(
                          color: badgeColor,
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Gate: ${log.gateId}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
                      const Spacer(),
                      if (showDurationBadge) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.colorEntry.withAlpha(25),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: AppTheme.colorEntry,
                              width: 1,
                            ),
                          ),
                          child: Text(
                            'Session: ${_formatDuration(matchedSession.duration!)}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.colorEntry,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        DateFormat('hh:mm:ss a').format(log.timestamp),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required Color color,
    required Color cardBg,
    required Color cardBorder,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              color: Color(0xFF9CA3AF),
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
