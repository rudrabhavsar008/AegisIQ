import 'package:cloud_firestore/cloud_firestore.dart';

enum ClaimTokenStatus { pending, claimed, expired }

class ClaimToken {
  final String tokenId;
  final String ownerUid;
  final String ownerEmail;
  final ClaimTokenStatus status;
  final DateTime createdAt;
  final DateTime expiresAt;

  const ClaimToken({
    required this.tokenId,
    required this.ownerUid,
    required this.ownerEmail,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
  bool get isValid => status == ClaimTokenStatus.pending && !isExpired;

  factory ClaimToken.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};

    ClaimTokenStatus parseStatus(String? raw) {
      switch (raw?.toUpperCase()) {
        case 'CLAIMED':
          return ClaimTokenStatus.claimed;
        case 'EXPIRED':
          return ClaimTokenStatus.expired;
        case 'PENDING':
        default:
          return ClaimTokenStatus.pending;
      }
    }

    DateTime parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
      return DateTime.now();
    }

    return ClaimToken(
      tokenId: doc.id,
      ownerUid: data['ownerUid'] ?? '',
      ownerEmail: data['ownerEmail'] ?? '',
      status: parseStatus(data['status'] as String?),
      createdAt: parseDate(data['createdAt']),
      expiresAt: parseDate(data['expiresAt']),
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'ownerUid': ownerUid,
      'ownerEmail': ownerEmail,
      'status': status.name.toUpperCase(),
      'createdAt': Timestamp.fromDate(createdAt),
      'expiresAt': Timestamp.fromDate(expiresAt),
    };
  }
}