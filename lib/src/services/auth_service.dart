import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
  );

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  /// Checks if a username is already claimed in Firestore
  Future<bool> isUsernameAvailable(String username) async {
    final cleanUsername = username.trim().toLowerCase();
    final query = await _firestore
        .collection('users')
        .where('username_lowercase', isEqualTo: cleanUsername)
        .limit(1)
        .get();

    return query.docs.isEmpty;
  }

  /// Resolves an email address from either an email input or username
  Future<String> resolveEmailFromIdentifier(String identifier) async {
    final clean = identifier.trim().toLowerCase();
    if (clean.contains('@')) {
      return clean;
    }

    // Lookup username in Firestore
    final query = await _firestore
        .collection('users')
        .where('username_lowercase', isEqualTo: clean)
        .limit(1)
        .get();

    if (query.docs.isEmpty) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No operator account found with username "$identifier".',
      );
    }

    final data = query.docs.first.data();
    final email = data['email'] as String?;
    if (email == null || email.isEmpty) {
      throw FirebaseAuthException(
        code: 'invalid-email',
        message: 'No registered email found for this username.',
      );
    }

    return email;
  }

  /// Sign In with Email/Username and Password
  Future<UserCredential> signInWithCredentials({
    required String identifier,
    required String password,
  }) async {
    final email = await resolveEmailFromIdentifier(identifier);
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    final user = credential.user;
    if (user != null) {
      await _firestore.collection('users').doc(user.uid).set({
        'lastActive': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    return credential;
  }

  /// Register a new operator with Username, Email, and Password
  Future<UserCredential> registerWithEmailAndPassword({
    required String username,
    required String email,
    required String password,
  }) async {
    final cleanUsername = username.trim();
    final cleanEmail = email.trim().toLowerCase();
    final displayEmail = email.trim();

    // 1. Attempt account creation.
    // Firebase Auth natively throws a FirebaseAuthException with code
    // 'email-already-in-use' if an account with this email already exists.
    final UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        throw FirebaseAuthException(
          code: 'email-already-in-use',
          message: 'This email is already registered. Please sign in instead.',
        );
      }
      rethrow;
    }

    final user = credential.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'user-creation-failed',
        message: 'Failed to initialize operator credentials.',
      );
    }

    try {
      // 2. Set display name
      await user.updateDisplayName(cleanUsername);

      // 3. Save profile to Firestore with normalized and display email
      await _firestore.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'email': cleanEmail,
        'displayEmail': displayEmail,
        'username': cleanUsername,
        'username_lowercase': cleanUsername.toLowerCase(),
        'displayName': cleanUsername,
        'role': 'OPERATOR',
        'createdAt': FieldValue.serverTimestamp(),
        'lastActive': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return credential;
    } catch (e) {
      if (user.uid.isNotEmpty) {
        try {
          await user.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Sign in with Google Account
  Future<UserCredential> signInWithGoogle() async {
    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      throw FirebaseAuthException(
        code: 'ERROR_ABORTED_BY_USER',
        message: 'Sign in aborted by user.',
      );
    }

    final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCredential = await _auth.signInWithCredential(credential);
    final user = userCredential.user;

    if (user != null) {
      final docRef = _firestore.collection('users').doc(user.uid);
      final doc = await docRef.get();

      if (!doc.exists) {
        final generatedUsername = (user.email?.split('@').first ?? 'operator')
            .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');

        await docRef.set({
          'uid': user.uid,
          'email': user.email?.trim().toLowerCase() ?? '',
          'displayEmail': user.email?.trim() ?? '',
          'username': generatedUsername,
          'username_lowercase': generatedUsername.toLowerCase(),
          'displayName': user.displayName ?? generatedUsername,
          'role': 'OPERATOR',
          'createdAt': FieldValue.serverTimestamp(),
          'lastActive': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        await docRef.set({
          'lastActive': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    }

    return userCredential;
  }

  /// Complete sign out decoupling
  Future<void> signOut() async {
    try {
      if (await _googleSignIn.isSignedIn()) {
        await _googleSignIn.signOut();
      }
    } catch (_) {}

    await _auth.signOut();
  }
}