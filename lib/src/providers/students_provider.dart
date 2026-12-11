import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/access_log.dart';
import 'devices_provider.dart';

class StudentModel {
  final String studentId;
  final String cardUid;
  final String name;
  final String department;
  final int sem;
  final DateTime enrolledAt;

  const StudentModel({
    required this.studentId,
    required this.cardUid,
    required this.name,
    required this.department,
    required this.sem,
    required this.enrolledAt,
  });

  factory StudentModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};

    DateTime parseTs(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
      return DateTime.now();
    }

    final rawSem = data['sem'] ?? data['semester'];
    final semInt = (rawSem is num) ? rawSem.toInt() : (int.tryParse('$rawSem') ?? 1);

    return StudentModel(
      studentId: (data['studentId'] as String? ?? doc.id).trim(),
      cardUid: (data['cardUid'] as String? ?? data['uid'] as String? ?? '').trim(),
      name: (data['name'] as String? ?? data['studentName'] as String? ?? 'Unknown').trim(),
      department: (data['department'] as String? ?? 'General').trim(),
      sem: semInt,
      enrolledAt: parseTs(data['enrolledAt'] ?? data['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentId': studentId,
      'cardUid': cardUid,
      'uid': cardUid,
      'name': name,
      'department': department,
      'sem': sem,
      'enrolledAt': Timestamp.fromDate(enrolledAt),
    };
  }
}

final deviceStudentsStreamProvider = StreamProvider<List<StudentModel>>((ref) {
  final activeDevice = ref.watch(currentDeviceProvider);
  if (activeDevice == null) {
    return Stream.value(const <StudentModel>[]);
  }

  return FirebaseFirestore.instance
      .collection('devices')
      .doc(activeDevice.deviceId)
      .collection('students')
      .orderBy('name')
      .snapshots()
      .map((snapshot) {
    final Map<String, StudentModel> uniqueStudents = {};
    for (final doc in snapshot.docs) {
      final student = StudentModel.fromFirestore(doc);
      if (!uniqueStudents.containsKey(student.studentId)) {
        uniqueStudents[student.studentId] = student;
      }
    }
    return uniqueStudents.values.toList();
  });
});

class StudentsNotifier extends StateNotifier<AsyncValue<void>> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  StudentsNotifier() : super(const AsyncValue.data(null));

  String _sanitizeFirestoreError(dynamic error) {
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'Access denied: You do not have operator authorization on this terminal.';
        case 'unavailable':
          return 'Database service unreachable. Check your internet connection.';
        case 'not-found':
          return 'The requested terminal document was not found.';
        default:
          return 'Operation failed (${error.code}). Please try again.';
      }
    }
    return error.toString().replaceAll('Exception:', '').trim();
  }

  Future<StudentModel?> checkCardUidEnrolled(String deviceId, String cardUid) async {
    final cleanUid = cardUid.trim();
    if (cleanUid.isEmpty) return null;

    final query = await _firestore
        .collection('devices')
        .doc(deviceId)
        .collection('students')
        .where('cardUid', isEqualTo: cleanUid)
        .limit(1)
        .get();

    if (query.docs.isNotEmpty) {
      return StudentModel.fromFirestore(query.docs.first);
    }
    return null;
  }

  Future<StudentModel?> checkStudentIdEnrolled(String deviceId, String studentId) async {
    final cleanStudentId = studentId.trim();
    if (cleanStudentId.isEmpty) return null;

    final doc = await _firestore
        .collection('devices')
        .doc(deviceId)
        .collection('students')
        .doc(cleanStudentId)
        .get();

    if (doc.exists) {
      return StudentModel.fromFirestore(doc);
    }
    return null;
  }

  Future<void> quickEnrollStudent({
    required String deviceId,
    required AccessLog sourceLog,
    required String studentId,
    required String name,
    required String department,
    required int sem,
  }) async {
    state = const AsyncValue.loading();

    try {
      final cleanStudentId = studentId.trim();
      final cleanCardUid = sourceLog.uid.isNotEmpty ? sourceLog.uid.trim() : sourceLog.enrollment.trim();

      if (cleanStudentId.isEmpty) throw Exception('Student ID cannot be empty.');
      if (cleanCardUid.isEmpty) throw Exception('Card UID cannot be empty.');

      // 1. Uniqueness Checks
      final existingCardOwner = await checkCardUidEnrolled(deviceId, cleanCardUid);
      if (existingCardOwner != null && existingCardOwner.studentId != cleanStudentId) {
        throw Exception('Card UID is already enrolled to ${existingCardOwner.name} (${existingCardOwner.studentId}).');
      }

      final existingStudent = await checkStudentIdEnrolled(deviceId, cleanStudentId);
      if (existingStudent != null && existingStudent.cardUid.isNotEmpty && existingStudent.cardUid != cleanCardUid) {
        throw Exception('Student ID is already registered with Card UID ${existingStudent.cardUid}.');
      }

      final batch = _firestore.batch();

      // 2. Commit Student Document
      final studentRef = _firestore
          .collection('devices')
          .doc(deviceId)
          .collection('students')
          .doc(cleanStudentId);

      batch.set(
        studentRef,
        {
          'studentId': cleanStudentId,
          'cardUid': cleanCardUid,
          'uid': cleanCardUid,
          'name': name.trim(),
          'department': department.trim(),
          'sem': sem,
          'enrolledAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      // 3. Resolve historical denied access logs
      final logsCollection = _firestore.collection('devices').doc(deviceId).collection('logs');
      final queryByUid = await logsCollection.where('uid', isEqualTo: cleanCardUid).get();
      final Set<String> touchedLogDocIds = {};

      for (final doc in queryByUid.docs) {
        touchedLogDocIds.add(doc.id);
        batch.update(doc.reference, {
          'status': 'RESOLVED_ENROLLED',
          'isRegistered': true,
          'enrollment': cleanStudentId,
          'name': name.trim(),
          'department': department.trim(),
          'sem': sem,
        });
      }

      // Also ensure the initiating log document is resolved
      if (!touchedLogDocIds.contains(sourceLog.logId)) {
        final sourceDocRef = logsCollection.doc(sourceLog.logId);
        batch.update(sourceDocRef, {
          'status': 'RESOLVED_ENROLLED',
          'isRegistered': true,
          'enrollment': cleanStudentId,
          'name': name.trim(),
          'department': department.trim(),
          'sem': sem,
        });
      }

      await batch.commit();
      state = const AsyncValue.data(null);
    } catch (e, st) {
      final sanitizedMessage = _sanitizeFirestoreError(e);
      final sanitizedException = Exception(sanitizedMessage);
      state = AsyncValue.error(sanitizedException, st);
      throw sanitizedException;
    }
  }
}

final studentsNotifierProvider = StateNotifierProvider<StudentsNotifier, AsyncValue<void>>((ref) {
  return StudentsNotifier();
});