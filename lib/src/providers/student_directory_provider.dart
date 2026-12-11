import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'firestore_provider.dart';
import 'students_provider.dart';
import '../utils/session_pairing_engine.dart';

final directorySearchQueryProvider = StateProvider.autoDispose<String>((ref) => '');
final directoryPresenceFilterProvider = StateProvider.autoDispose<String>((ref) => 'All');
final directoryDeptFilterProvider = StateProvider.autoDispose<String>((ref) => 'All');

/// Aggregated metrics for ALL registered students combined with access log telemetry
final allStudentsMetricsProvider = Provider.autoDispose<List<StudentMetrics>>((ref) {
  final logs = ref.watch(accessLogsProvider);
  final studentsAsync = ref.watch(deviceStudentsStreamProvider);
  final enrolledStudents = studentsAsync.value ?? const <StudentModel>[];

  // 1. Gather all student enrollments from registered students
  final Map<String, StudentModel> enrolledMap = {};
  for (final s in enrolledStudents) {
    if (s.studentId.isNotEmpty && s.studentId.toUpperCase() != 'N/A') {
      enrolledMap[s.studentId] = s;
    }
  }

  // 2. Gather unique enrollment numbers from access logs
  final Set<String> allEnrollments = Set<String>.from(enrolledMap.keys);
  for (final l in logs) {
    final e = l.enrollment.trim();
    if (e.isNotEmpty && e.toUpperCase() != 'N/A' && e.toUpperCase() != 'UNKNOWN') {
      allEnrollments.add(e);
    }
  }

  if (allEnrollments.isEmpty) return const [];

  final List<StudentMetrics> directory = [];

  for (final enrollment in allEnrollments) {
    final metrics = SessionPairingEngine.computeStudentMetrics(
      enrollment: enrollment,
      allLogs: logs,
    );

    // If student has no scan history yet, backfill registered profile info
    if (enrolledMap.containsKey(enrollment)) {
      final enrolled = enrolledMap[enrollment]!;
      if (metrics.name == 'UNKNOWN' || metrics.department == 'N/A' || metrics.sem == 0) {
        directory.add(StudentMetrics(
          enrollment: enrolled.studentId,
          name: enrolled.name.isNotEmpty && enrolled.name != 'Unknown' ? enrolled.name : metrics.name,
          department: enrolled.department.isNotEmpty && enrolled.department != 'General' ? enrolled.department : metrics.department,
          sem: enrolled.sem > 0 ? enrolled.sem : metrics.sem,
          totalDaysPresent: metrics.totalDaysPresent,
          totalCampusDuration: metrics.totalCampusDuration,
          averageCampusDuration: metrics.averageCampusDuration,
          isOnCampusToday: metrics.isOnCampusToday,
          currentActiveSession: metrics.currentActiveSession,
          allSessions: metrics.allSessions,
          dailyActivities: metrics.dailyActivities,
        ));
        continue;
      }
    }

    directory.add(metrics);
  }

  // Sort: On-campus students first, then alphabetically by name
  directory.sort((a, b) {
    if (a.isOnCampusToday && !b.isOnCampusToday) return -1;
    if (!a.isOnCampusToday && b.isOnCampusToday) return 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });

  return directory;
});

/// Dynamic department list based on indexed students
final directoryDeptOptionsProvider = Provider.autoDispose<List<String>>((ref) {
  final students = ref.watch(allStudentsMetricsProvider);
  final depts = students
      .map((s) => s.department.trim())
      .where((d) => d.isNotEmpty && d != 'N/A')
      .toSet()
      .toList()
    ..sort();
  return ['All', ...depts];
});

/// Filtered student list based on active search, status, and department selections
final filteredStudentDirectoryProvider = Provider.autoDispose<List<StudentMetrics>>((ref) {
  final all = ref.watch(allStudentsMetricsProvider);
  final query = ref.watch(directorySearchQueryProvider).trim().toLowerCase();
  final presence = ref.watch(directoryPresenceFilterProvider);
  final dept = ref.watch(directoryDeptFilterProvider);

  return all.where((student) {
    final matchesSearch = query.isEmpty ||
        student.name.toLowerCase().contains(query) ||
        student.enrollment.toLowerCase().contains(query);

    final matchesPresence = presence == 'All' ||
        (presence == 'On Campus' && student.isOnCampusToday) ||
        (presence == 'Checked Out' && !student.isOnCampusToday);

    final matchesDept = dept == 'All' ||
        student.department.toLowerCase().contains(dept.toLowerCase());

    return matchesSearch && matchesPresence && matchesDept;
  }).toList();
});