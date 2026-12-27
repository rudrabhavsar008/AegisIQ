import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/access_log.dart';
import '../services/local_log_cache_service.dart';
import 'auth_provider.dart';
import 'devices_provider.dart';

final firestoreInstanceProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

class GateStats {
  final int totalScans;
  final int totalEntries;
  final int totalDenied;

  const GateStats({
    this.totalScans = 0,
    this.totalEntries = 0,
    this.totalDenied = 0,
  });
}

class FetchLimitNotifier extends StateNotifier<int> {
  FetchLimitNotifier() : super(100);

  void setLimit(int limit) {
    if (limit >= 100 && limit != state) {
      state = limit;
    }
  }
}

final fetchLimitProvider = StateNotifierProvider<FetchLimitNotifier, int>((
  ref,
) {
  return FetchLimitNotifier();
});

class AccessLogsNotifier extends StateNotifier<List<AccessLog>> {
  final Ref _ref;
  StreamSubscription? _liveSub;
  bool _isFetchingAll = false;
  String? _lastDeviceId;

  AccessLogsNotifier(this._ref) : super(const []) {
    _initDeviceLogPipeline();
    // Re-bind whenever the operator switches active hardware terminals
    _ref.listen<DeviceModel?>(currentDeviceProvider, (prev, next) {
      if (prev?.deviceId != next?.deviceId) {
        _initDeviceLogPipeline();
      }
    });
  }

  Future<void> _initDeviceLogPipeline() async {
    final activeDevice = _ref.read(currentDeviceProvider);
    final authUser = _ref.read(authStateChangesProvider).value;

    if (authUser == null || activeDevice == null) {
      _liveSub?.cancel();
      _liveSub = null;
      _lastDeviceId = null;
      state = const [];
      return;
    }

    if (_lastDeviceId == activeDevice.deviceId && state.isNotEmpty) {
      return;
    }

    _lastDeviceId = activeDevice.deviceId;

    // 1. Instantly restore from offline local disk
    final cached = await LocalLogCacheService.loadCachedLogs();
    if (cached.isNotEmpty) {
      state = List<AccessLog>.unmodifiable(cached);
    }

    // 2. Delta Sync: Agar cache hai to sirf latest timestamp ke baad ke logs lao
    final DateTime? newestCachedTime = cached.isNotEmpty
        ? cached.first.timestamp
        : null;
    await _fetchDeviceLogs(activeDevice.deviceId, since: newestCachedTime);
  }

  Future<void> _fetchDeviceLogs(String deviceId, {DateTime? since}) async {
    if (_isFetchingAll) return;
    _isFetchingAll = true;

    final firestore = _ref.read(firestoreInstanceProvider);
    final batchSize = _ref.read(fetchLimitProvider);

    try {
      final deviceLogsRef = firestore
          .collection('devices')
          .doc(deviceId)
          .collection('logs');

      if (since != null) {
        // --- DELTA SYNC MODE (Only fetch logs newer than cache) ---
        final querySnapshot = await deviceLogsRef
            .where('timestamp', isGreaterThan: Timestamp.fromDate(since))
            .orderBy('timestamp', descending: true)
            .get();

        if (querySnapshot.docs.isNotEmpty) {
          final current = List<AccessLog>.from(state);
          bool changed = false;

          for (final doc in querySnapshot.docs.reversed) {
            final newLog = AccessLog.fromFirestore(doc);
            final exists = current.any((l) => l.logId == newLog.logId);
            if (!exists) {
              current.insert(0, newLog);
              changed = true;
            }
          }

          if (changed) {
            final updated = List<AccessLog>.unmodifiable(current);
            state = updated;
            await LocalLogCacheService.saveLogs(updated);
          }
        }
      } else {
        // --- FULL INITIAL SYNC (Only runs when cache is empty / fresh install) ---
        final List<AccessLog> accumulated = [];
        DocumentSnapshot? lastVisibleDoc;
        bool hasMore = true;

        while (hasMore) {
          Query query = deviceLogsRef
              .orderBy('timestamp', descending: true)
              .limit(batchSize);

          if (lastVisibleDoc != null) {
            query = query.startAfterDocument(lastVisibleDoc);
          }

          final querySnapshot = await query.get();

          if (querySnapshot.docs.isEmpty) {
            hasMore = false;
            break;
          }

          accumulated.addAll(
            querySnapshot.docs.map((doc) => AccessLog.fromFirestore(doc)),
          );
          lastVisibleDoc = querySnapshot.docs.last;

          if (querySnapshot.docs.length < batchSize) {
            hasMore = false;
          }
          await Future.delayed(Duration.zero);
        }

        if (accumulated.isNotEmpty) {
          final fullList = List<AccessLog>.unmodifiable(accumulated);
          state = fullList;
          await LocalLogCacheService.saveLogs(fullList);
        }
      }

      _attachRealtimeListener(deviceId, firestore);
    } catch (_) {
      // Keep cached records if offline
    } finally {
      _isFetchingAll = false;
    }
  }

  void _attachRealtimeListener(String deviceId, FirebaseFirestore firestore) {
    _liveSub?.cancel();
    _liveSub = firestore
        .collection('devices')
        .doc(deviceId)
        .collection('logs')
        .orderBy('timestamp', descending: true)
        .limit(5)
        .snapshots()
        .listen((snapshot) {
          if (snapshot.docs.isEmpty) return;

          final current = List<AccessLog>.from(state);
          bool stateChanged = false;

          for (final doc in snapshot.docs.reversed) {
            final newLog = AccessLog.fromFirestore(doc);
            final exists = current.any(
              (l) =>
                  l.logId == newLog.logId ||
                  (l.timestamp.isAtSameMomentAs(newLog.timestamp) &&
                      l.enrollment == newLog.enrollment &&
                      l.action == newLog.action),
            );

            if (!exists) {
              current.insert(0, newLog);
              stateChanged = true;
            }
          }

          if (stateChanged) {
            final updated = List<AccessLog>.unmodifiable(current);
            state = updated;
            LocalLogCacheService.saveLogs(updated);
          }
        });
  }

  @override
  void dispose() {
    _liveSub?.cancel();
    super.dispose();
  }
}

final accessLogsProvider =
    StateNotifierProvider<AccessLogsNotifier, List<AccessLog>>((ref) {
      return AccessLogsNotifier(ref);
    });

final gateStatsProvider = Provider<GateStats>((ref) {
  final logs = ref.watch(accessLogsProvider);
  if (logs.isEmpty) return const GateStats();

  int entries = 0;
  int denied = 0;

  for (int i = 0; i < logs.length; i++) {
    final action = logs[i].action.toUpperCase();
    if (action == 'ENTRY') {
      entries++;
    } else if (action == 'DENIED') {
      denied++;
    }
  }

  return GateStats(
    totalScans: logs.length,
    totalEntries: entries,
    totalDenied: denied,
  );
});
