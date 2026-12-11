import 'package:cloud_firestore/cloud_firestore.dart';

class AccessLog {
  final String logId;
  final String gateId;
  final String name;
  final String enrollment;
  final String department;
  final int sem;
  final String action;
  final String status;
  final String uid;
  final bool isRegistered;
  final DateTime timestamp;

  const AccessLog({
    required this.logId,
    required this.gateId,
    required this.name,
    required this.enrollment,
    required this.department,
    required this.sem,
    required this.action,
    required this.status,
    required this.uid,
    required this.isRegistered,
    required this.timestamp,
  });

  factory AccessLog.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return AccessLog.fromMap(data, doc.id);
  }

  factory AccessLog.fromMap(Map<String, dynamic> map, String logId) {
    DateTime parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
      if (val is String) return DateTime.tryParse(val) ?? DateTime.now();
      return DateTime.now();
    }

    final rawSem = map['sem'] ?? map['semester'];
    final int semValue = (rawSem is num) ? rawSem.toInt() : (int.tryParse('$rawSem') ?? 0);

    final rawAction = (map['action'] as String? ?? 'DENIED').toUpperCase();
    final rawStatus = (map['status'] as String? ?? (rawAction == 'DENIED' ? 'DENIED' : 'GRANTED')).toUpperCase();

    return AccessLog(
      logId: logId,
      gateId: (map['gate'] as String? ?? map['gateId'] as String? ?? 'GATE_1').trim(),
      name: (map['name'] as String? ?? 'UNKNOWN').trim(),
      enrollment: (map['enrollment'] as String? ?? 'N/A').trim(),
      department: (map['department'] as String? ?? 'N/A').trim(),
      sem: semValue,
      action: rawAction,
      status: rawStatus,
      uid: (map['uid'] as String? ?? 'UNKNOWN UID').trim(),
      isRegistered: map['isRegistered'] as bool? ?? false,
      timestamp: parseDate(map['timestamp']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'logId': logId,
      'gate': gateId,
      'gateId': gateId,
      'name': name,
      'enrollment': enrollment,
      'department': department,
      'sem': sem,
      'action': action,
      'status': status,
      'uid': uid,
      'isRegistered': isRegistered,
      'timestamp': Timestamp.fromDate(timestamp),
    };
  }
}