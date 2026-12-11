import '../models/access_log.dart';

enum SessionStatus {
  completed,
  incomplete, // Entry with no exit before 23:59:59
  orphanedExit, // Exit with no preceding entry
}

class CampusSession {
  final String sessionId;
  final String enrollment;
  final DateTime date;
  final AccessLog? entryLog;
  final AccessLog? exitLog;
  final SessionStatus status;

  DateTime? get entryTime => entryLog?.timestamp;
  DateTime? get exitTime => exitLog?.timestamp;

  const CampusSession({
    required this.sessionId,
    required this.enrollment,
    required this.date,
    this.entryLog,
    this.exitLog,
    required this.status,
  });

  Duration? get duration {
    if (entryTime != null && exitTime != null && status == SessionStatus.completed) {
      final diff = exitTime!.difference(entryTime!);
      return diff.isNegative ? Duration.zero : diff;
    }
    return null;
  }
}

class DailyCampusActivity {
  final DateTime date;
  final List<CampusSession> sessions;
  final List<AccessLog> logs;
  final Duration totalCompletedDuration;
  final bool hasActiveSession;

  const DailyCampusActivity({
    required this.date,
    required this.sessions,
    required this.logs,
    required this.totalCompletedDuration,
    required this.hasActiveSession,
  });
}

class StudentMetrics {
  final String enrollment;
  final String name;
  final String department;
  final int sem;
  final int totalDaysPresent;
  final Duration totalCampusDuration;
  final Duration averageCampusDuration;
  final bool isOnCampusToday;
  final CampusSession? currentActiveSession;
  final List<CampusSession> allSessions;
  final List<DailyCampusActivity> dailyActivities;

  const StudentMetrics({
    required this.enrollment,
    required this.name,
    required this.department,
    required this.sem,
    required this.totalDaysPresent,
    required this.totalCampusDuration,
    required this.averageCampusDuration,
    required this.isOnCampusToday,
    required this.currentActiveSession,
    required this.allSessions,
    required this.dailyActivities,
  });
}

class SessionPairingEngine {
  static const int _debounceSeconds = 60;

  static List<AccessLog> applyDebounce(List<AccessLog> logs) {
    if (logs.isEmpty) return [];

    final sorted = List<AccessLog>.from(logs)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final List<AccessLog> debounced = [];
    final Map<String, AccessLog> lastSeenMap = {};

    for (final log in sorted) {
      final key = '${log.enrollment}_${log.action}';
      final lastLog = lastSeenMap[key];

      if (lastLog == null) {
        debounced.add(log);
        lastSeenMap[key] = log;
      } else {
        final diff = log.timestamp.difference(lastLog.timestamp).inSeconds;
        if (diff >= _debounceSeconds) {
          debounced.add(log);
          lastSeenMap[key] = log;
        }
      }
    }
    return debounced;
  }

  static StudentMetrics computeStudentMetrics({
    required String enrollment,
    required List<AccessLog> allLogs,
  }) {
    final studentLogs = allLogs.where((l) => l.enrollment == enrollment).toList();

    if (studentLogs.isEmpty) {
      return StudentMetrics(
        enrollment: enrollment,
        name: 'UNKNOWN',
        department: 'N/A',
        sem: 0,
        totalDaysPresent: 0,
        totalCampusDuration: Duration.zero,
        averageCampusDuration: Duration.zero,
        isOnCampusToday: false,
        currentActiveSession: null,
        allSessions: [],
        dailyActivities: [],
      );
    }

    final latestLog = studentLogs.reduce(
          (curr, next) => curr.timestamp.isAfter(next.timestamp) ? curr : next,
    );

    final cleanLogs = applyDebounce(studentLogs);

    // Group logs by unique calendar day (YYYY-MM-DD)
    final Map<String, List<AccessLog>> logsByDay = {};
    for (final log in cleanLogs) {
      if (log.action != 'ENTRY' && log.action != 'EXIT') continue;
      final dayKey = '${log.timestamp.year}-${log.timestamp.month.toString().padLeft(2, '0')}-${log.timestamp.day.toString().padLeft(2, '0')}';
      logsByDay.putIfAbsent(dayKey, () => []).add(log);
    }

    final List<DailyCampusActivity> dailyActivities = [];
    final List<CampusSession> allSessions = [];
    final now = DateTime.now();

    final sortedDayKeys = logsByDay.keys.toList()..sort((a, b) => b.compareTo(a));

    for (final dayKey in sortedDayKeys) {
      final dayLogs = logsByDay[dayKey]!;
      dayLogs.sort((a, b) => a.timestamp.compareTo(b.timestamp));

      final dayDate = DateTime(
        dayLogs.first.timestamp.year,
        dayLogs.first.timestamp.month,
        dayLogs.first.timestamp.day,
      );

      final List<CampusSession> daySessions = [];
      AccessLog? activeEntry;
      int sessionCounter = 1;

      for (final log in dayLogs) {
        if (log.action == 'ENTRY') {
          if (activeEntry != null) {
            // Unclosed prior entry
            daySessions.add(CampusSession(
              sessionId: '${dayKey}_s$sessionCounter',
              enrollment: enrollment,
              date: dayDate,
              entryLog: activeEntry,
              exitLog: null,
              status: SessionStatus.incomplete,
            ));
            sessionCounter++;
          }
          activeEntry = log;
        } else if (log.action == 'EXIT') {
          if (activeEntry != null) {
            // Matched Entry -> Exit pair
            daySessions.add(CampusSession(
              sessionId: '${dayKey}_s$sessionCounter',
              enrollment: enrollment,
              date: dayDate,
              entryLog: activeEntry,
              exitLog: log,
              status: SessionStatus.completed,
            ));
            sessionCounter++;
            activeEntry = null;
          } else {
            // Orphaned exit with no prior entry
            daySessions.add(CampusSession(
              sessionId: '${dayKey}_s$sessionCounter',
              enrollment: enrollment,
              date: dayDate,
              entryLog: null,
              exitLog: log,
              status: SessionStatus.orphanedExit,
            ));
            sessionCounter++;
          }
        }
      }

      if (activeEntry != null) {
        daySessions.add(CampusSession(
          sessionId: '${dayKey}_s$sessionCounter',
          enrollment: enrollment,
          date: dayDate,
          entryLog: activeEntry,
          exitLog: null,
          status: SessionStatus.incomplete,
        ));
      }

      Duration dayCompletedDuration = Duration.zero;
      for (final s in daySessions) {
        final dur = s.duration;
        if (dur != null) {
          dayCompletedDuration += dur;
        }
      }

      final isToday = dayDate.year == now.year &&
          dayDate.month == now.month &&
          dayDate.day == now.day;

      final hasActiveSession = isToday &&
          daySessions.isNotEmpty &&
          daySessions.last.status == SessionStatus.incomplete &&
          daySessions.last.entryTime != null;

      final reverseLogs = List<AccessLog>.from(dayLogs)
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      dailyActivities.add(DailyCampusActivity(
        date: dayDate,
        sessions: daySessions,
        logs: reverseLogs,
        totalCompletedDuration: dayCompletedDuration,
        hasActiveSession: hasActiveSession,
      ));

      allSessions.addAll(daySessions);
    }

    final totalDaysPresent = dailyActivities.length;

    Duration totalCampusDuration = Duration.zero;
    int daysWithCompletedSessions = 0;

    for (final day in dailyActivities) {
      if (day.totalCompletedDuration > Duration.zero) {
        totalCampusDuration += day.totalCompletedDuration;
        daysWithCompletedSessions++;
      }
    }

    final averageCampusDuration = daysWithCompletedSessions > 0
        ? Duration(seconds: totalCampusDuration.inSeconds ~/ daysWithCompletedSessions)
        : Duration.zero;

    CampusSession? currentActiveSession;
    bool isOnCampusToday = false;

    if (dailyActivities.isNotEmpty && dailyActivities.first.hasActiveSession) {
      isOnCampusToday = true;
      currentActiveSession = dailyActivities.first.sessions.last;
    }

    return StudentMetrics(
      enrollment: enrollment,
      name: latestLog.name,
      department: latestLog.department,
      sem: latestLog.sem,
      totalDaysPresent: totalDaysPresent,
      totalCampusDuration: totalCampusDuration,
      averageCampusDuration: averageCampusDuration,
      isOnCampusToday: isOnCampusToday,
      currentActiveSession: currentActiveSession,
      allSessions: allSessions,
      dailyActivities: dailyActivities,
    );
  }
}