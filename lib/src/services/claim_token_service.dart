import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/claim_token.dart';

class ClaimTokenService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  ClaimTokenService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  static const String _charset = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // Base32 unambiguous

  String _generateSecureCode([int length = 6]) {
    final random = Random.secure();
    return List.generate(length, (_) => _charset[random.nextInt(_charset.length)]).join();
  }

  /// Creates a new 10-minute ephemeral claim token in Cloud Firestore
  Future<ClaimToken> generateClaimToken() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('User must be authenticated to generate a claim token.');
    }

    final tokenId = _generateSecureCode(6);
    final now = DateTime.now();
    final expiresAt = now.add(const Duration(minutes: 10));

    final token = ClaimToken(
      tokenId: tokenId,
      ownerUid: user.uid,
      ownerEmail: user.email ?? '',
      status: ClaimTokenStatus.pending,
      createdAt: now,
      expiresAt: expiresAt,
    );

    await _firestore
        .collection('claim_tokens')
        .doc(tokenId)
        .set(token.toFirestore());

    return token;
  }

  /// Real-time stream watching the token status (listening for ESP32 'CLAIMED' transition)
  Stream<ClaimToken?> watchClaimToken(String tokenId) {
    return _firestore
        .collection('claim_tokens')
        .doc(tokenId)
        .snapshots()
        .map((doc) => doc.exists ? ClaimToken.fromFirestore(doc) : null);
  }

  /// Invalidates/deletes a claim token if cancelled
  Future<void> revokeClaimToken(String tokenId) async {
    try {
      await _firestore.collection('claim_tokens').doc(tokenId).delete();
    } catch (_) {}
  }
}