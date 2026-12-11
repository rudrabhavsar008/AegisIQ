import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/access_log.dart';
import '../utils/session_pairing_engine.dart';

class CsvExportService {
  static String _formatDuration(Duration d) {
    if (d.inSeconds <= 0) return '0m';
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

  /// Pure Dart RFC 4180 CSV serializer with quote escaping
  static String _convertToCsv(List<List<dynamic>> rows) {
    return rows.map((row) {
      return row.map((field) {
        final val = field?.toString() ?? '';
        if (val.contains(',') || val.contains('"') || val.contains('\n') || val.contains('\r')) {
          return '"${val.replaceAll('"', '""')}"';
        }
        return val;
      }).join(',');
    }).join('\r\n');
  }

  /// Generates the CSV file with progress notification without locking the UI
  static Future<File?> generateAuditCsvFile({
    required List<AccessLog> allLogs,
    required DateTimeRange dateRange,
    void Function(int current, int total)? onProgress,
  }) async {
    final startDate = DateTime(
      dateRange.start.year,
      dateRange.start.month,
      dateRange.start.day,
    );
    final endDate = DateTime(
      dateRange.end.year,
      dateRange.end.month,
      dateRange.end.day,
      23, 59, 59, 999,
    );

    // 1. Filter logs within the selected boundary
    final scopedLogs = allLogs.where((l) {
      return !l.timestamp.isBefore(startDate) && !l.timestamp.isAfter(endDate);
    }).toList();

    if (scopedLogs.isEmpty) {
      return null;
    }

    // 2. Identify unique students
    final uniqueEnrollments = scopedLogs
        .map((l) => l.enrollment.trim())
        .where((e) => e.isNotEmpty && e != 'N/A')
        .toSet()
        .toList()
      ..sort();

    final totalStudents = uniqueEnrollments.length;

    // 3. Header row
    final List<List<dynamic>> csvRows = [
      [
        'Student Name',
        'Enrollment Number',
        'Semester',
        'Department',
        'Total Days Present',
        'Average Campus Duration',
        'Total Campus Duration',
      ],
    ];

    // 4. Compute metrics and yield to event loop for fluid UI progress
    for (int i = 0; i < totalStudents; i++) {
      final enrollment = uniqueEnrollments[i];
      final metrics = SessionPairingEngine.computeStudentMetrics(
        enrollment: enrollment,
        allLogs: scopedLogs,
      );

      csvRows.add([
        metrics.name,
        metrics.enrollment,
        metrics.sem > 0 ? 'Sem ${metrics.sem}' : 'N/A',
        metrics.department,
        metrics.totalDaysPresent,
        metrics.averageCampusDuration.inSeconds > 0
            ? _formatDuration(metrics.averageCampusDuration)
            : '0m',
        metrics.totalCampusDuration.inSeconds > 0
            ? _formatDuration(metrics.totalCampusDuration)
            : '0m',
      ]);

      onProgress?.call(i + 1, totalStudents);

      // Yield frame every 2 students to keep the progress bar responsive
      if (i % 2 == 0) {
        await Future.delayed(const Duration(milliseconds: 2));
      }
    }

    // 5. Serialize and write to cache
    final csvString = _convertToCsv(csvRows);
    final tempDir = await getTemporaryDirectory();
    final startStr = DateFormat('yyyyMMdd').format(dateRange.start);
    final endStr = DateFormat('yyyyMMdd').format(dateRange.end);
    final fileName = 'AegisIQ_Audit_Report_${startStr}_to_$endStr.csv';
    final filePath = '${tempDir.path}/$fileName';

    final file = File(filePath);
    await file.writeAsString(csvString);
    return file;
  }

  /// Modern share call replacing deprecated shareFiles
  static Future<void> shareCsvFile({
    required File file,
    required DateTimeRange dateRange,
    String gateName = 'Main Gate 51',
    Rect? sharePositionOrigin,
  }) async {
    final dateDisplay = DateFormat('dd MMM yyyy').format(dateRange.start) ==
        DateFormat('dd MMM yyyy').format(dateRange.end)
        ? DateFormat('dd MMM yyyy').format(dateRange.start)
        : '${DateFormat('dd MMM yyyy').format(dateRange.start)} - ${DateFormat('dd MMM yyyy').format(dateRange.end)}';

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/csv', name: file.uri.pathSegments.last)],
      subject: 'GateWatch Attendance Audit ($dateDisplay)',
      text: 'Attached attendance and campus stay audit report for $gateName ($dateDisplay).',
      sharePositionOrigin: sharePositionOrigin,
    );
  }
}