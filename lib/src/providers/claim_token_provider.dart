import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/claim_token.dart';
import '../services/claim_token_service.dart';

final claimTokenServiceProvider = Provider<ClaimTokenService>((ref) {
  return ClaimTokenService();
});

final activeClaimTokenProvider =
StateNotifierProvider<ActiveClaimTokenNotifier, AsyncValue<ClaimToken?>>((ref) {
  return ActiveClaimTokenNotifier(ref.watch(claimTokenServiceProvider));
});

class ActiveClaimTokenNotifier extends StateNotifier<AsyncValue<ClaimToken?>> {
  final ClaimTokenService _service;

  ActiveClaimTokenNotifier(this._service) : super(const AsyncValue.data(null));

  Future<ClaimToken> generateNewToken() async {
    state = const AsyncValue.loading();
    try {
      final token = await _service.generateClaimToken();
      state = AsyncValue.data(token);
      return token;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  /// Forces state back to null so the user can generate a fresh token
  void reset() {
    state = const AsyncValue.data(null);
  }

  /// Checks if current token has passed its 10-minute window
  bool checkAndClearIfExpired() {
    final current = state.value;
    if (current != null && current.isExpired) {
      state = const AsyncValue.data(null);
      return true;
    }
    return false;
  }
}