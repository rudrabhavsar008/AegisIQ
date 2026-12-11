import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/local_log_cache_service.dart';
import 'devices_provider.dart';
import 'firestore_provider.dart';
import 'navigation_provider.dart';

final authServiceProvider = Provider<AuthService>((ref) => AuthService());
final localLogCacheServiceProvider = Provider<LocalLogCacheService>((ref) => LocalLogCacheService());

final authStateChangesProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

final currentOperatorProfileProvider = StreamProvider<UserProfile?>((ref) {
  final authUser = ref.watch(authStateChangesProvider).value;
  if (authUser == null) return Stream.value(null);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(authUser.uid)
      .snapshots()
      .map((snapshot) {
    if (!snapshot.exists || snapshot.data() == null) return null;
    return UserProfile.fromFirestore(snapshot);
  });
});

final currentUserProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

class AuthControllerState {
  final bool isLoading;
  final bool isGoogleLoading;
  final String? errorMessage;
  final String? successMessage;

  const AuthControllerState({
    this.isLoading = false,
    this.isGoogleLoading = false,
    this.errorMessage,
    this.successMessage,
  });

  AuthControllerState copyWith({
    bool? isLoading,
    bool? isGoogleLoading,
    String? errorMessage,
    String? successMessage,
    bool clearError = false,
    bool clearSuccess = false,
  }) {
    return AuthControllerState(
      isLoading: isLoading ?? this.isLoading,
      isGoogleLoading: isGoogleLoading ?? this.isGoogleLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      successMessage: clearSuccess ? null : (successMessage ?? this.successMessage),
    );
  }
}

class AuthController extends StateNotifier<AuthControllerState> {
  final Ref _ref;
  final AuthService _authService;
  final LocalLogCacheService _cacheService;

  AuthController(this._ref, this._authService, this._cacheService)
      : super(const AuthControllerState());

  String _sanitizeAuthError(dynamic error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'ERROR_ABORTED_BY_USER':
        case 'popup-closed-by-user':
          return '';
        case 'network-request-failed':
          return 'Network unreachable. Check your internet connection.';
        case 'user-not-found':
          return 'No operator registered with this email or username.';
        case 'wrong-password':
        case 'invalid-credential':
          return 'Invalid credentials. Please check your password.';
        case 'email-already-in-use':
          return 'This email address is already registered.';
        case 'username-already-in-use':
          return error.message ?? 'This username is already taken.';
        case 'invalid-email':
          return 'Invalid email address format.';
        default:
          return error.message ?? 'Authentication failed. Please try again.';
      }
    }
    return error.toString().replaceAll('Exception:', '').trim();
  }

  Future<bool> signInWithCredentials({
    required String identifier,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _authService.signInWithCredentials(
        identifier: identifier,
        password: password,
      );

      _ref.read(homeTabNavigationProvider.notifier).reset();
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      final msg = _sanitizeAuthError(e);
      state = state.copyWith(
        isLoading: false,
        errorMessage: msg.isEmpty ? null : msg,
      );
      return false;
    }
  }

  Future<bool> registerWithEmailAndPassword({
    required String username,
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _authService.registerWithEmailAndPassword(
        username: username,
        email: email,
        password: password,
      );

      _ref.read(homeTabNavigationProvider.notifier).reset();
      state = state.copyWith(
        isLoading: false,
        successMessage: 'Account created successfully.',
      );
      return true;
    } catch (e) {
      final msg = _sanitizeAuthError(e);
      state = state.copyWith(
        isLoading: false,
        errorMessage: msg.isEmpty ? null : msg,
      );
      return false;
    }
  }

  Future<bool> signInWithGoogle() async {
    state = state.copyWith(isGoogleLoading: true, clearError: true);
    try {
      await _authService.signInWithGoogle();
      _ref.read(homeTabNavigationProvider.notifier).reset();
      state = state.copyWith(isGoogleLoading: false);
      return true;
    } catch (e) {
      final msg = _sanitizeAuthError(e);
      state = state.copyWith(
        isGoogleLoading: false,
        errorMessage: msg.isEmpty ? null : msg,
      );
      return false;
    }
  }

  Future<void> signOut() async {
    state = state.copyWith(isLoading: true, clearError: true);

    _ref.read(homeTabNavigationProvider.notifier).reset();
    await _cacheService.clearCache();
    await _authService.signOut();

    _ref.read(selectedDeviceIdProvider.notifier).clearSelection();
    _ref.invalidate(devicesStreamProvider);
    _ref.invalidate(accessLogsProvider);
    _ref.invalidate(gateStatsProvider);
    _ref.invalidate(currentOperatorProfileProvider);

    state = const AuthControllerState();
  }

  Future<void> logout() => signOut();
}

final authControllerProvider =
StateNotifierProvider<AuthController, AuthControllerState>((ref) {
  return AuthController(
    ref,
    ref.watch(authServiceProvider),
    ref.watch(localLogCacheServiceProvider),
  );
});