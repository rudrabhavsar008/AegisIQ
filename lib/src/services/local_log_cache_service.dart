import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/access_log.dart';

class LocalLogCacheService {
  static const String _cacheKey = 'aegisiq_cached_logs_v1';
  static const int _maxCachedEntries = 2500;

  /// Static method matching legacy firestore_provider calls
  static Future<List<AccessLog>> loadCachedLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(_cacheKey);
      if (cachedJson == null || cachedJson.isEmpty) {
        return const [];
      }

      final List<dynamic> decoded = jsonDecode(cachedJson) as List<dynamic>;
      return decoded.map((item) {
        final map = item as Map<String, dynamic>;
        final tsString = map['timestamp'] as String?;
        final parsedDate = tsString != null
            ? DateTime.tryParse(tsString) ?? DateTime.now()
            : DateTime.now();

        return AccessLog.fromMap({
          ...map,
          'timestamp': Timestamp.fromDate(parsedDate),
        }, map['logId']?.toString() ?? map['id']?.toString() ?? '');
      }).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Instance method for Riverpod service consumption
  Future<List<AccessLog>> loadLogs() => loadCachedLogs();

  /// Static method matching legacy firestore_provider calls
  static Future<void> saveLogs(List<AccessLog> logs) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final toPersist = logs.take(_maxCachedEntries).map((l) {
        return {
          'logId': l.logId,
          'id': l.logId,
          'uid': l.uid,
          'enrollment': l.enrollment,
          'name': l.name,
          'department': l.department,
          'sem': l.sem,
          'semester': l.sem,
          'action': l.action,
          'gateId': l.gateId,
          'status': l.status,
          'isRegistered': l.isRegistered,
          'timestamp': l.timestamp.toIso8601String(),
        };
      }).toList(growable: false);

      await prefs.setString(_cacheKey, jsonEncode(toPersist));
    } catch (_) {
      // Non-fatal disk write error
    }
  }

  /// Instance method for Riverpod service consumption
  Future<void> save(List<AccessLog> logs) => saveLogs(logs);

  /// Clears in-memory and local disk caches on session sign-out
  Future<void> clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheKey);
    } catch (_) {
      // Non-fatal cache clearing error
    }
  }

  /// Static clear method for direct invocation
  static Future<void> clearStaticCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheKey);
    } catch (_) {}
  }
}