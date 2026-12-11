import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';

class DeviceModel {
  final String deviceId;
  final String name;
  final String ownerUid;
  final String ownerEmail;
  final List<String> authorizedViewers;
  final bool isOnline;
  final DateTime lastPing;
  final DateTime pairedAt;
  final String firmwareVersion;

  const DeviceModel({
    required this.deviceId,
    required this.name,
    required this.ownerUid,
    required this.ownerEmail,
    required this.authorizedViewers,
    required this.isOnline,
    required this.lastPing,
    required this.pairedAt,
    this.firmwareVersion = 'v1.0.0',
  });

  /// Evaluates whether the hardware terminal is currently active.
  /// Requires isOnline == true and a verifiable ping strictly within the last 10 minutes.
  bool get isEffectivelyActive {
    if (!isOnline) return false;
    final now = DateTime.now();
    final difference = now.difference(lastPing);
    return !difference.isNegative && difference.inMinutes < 10;
  }

  factory DeviceModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};

    DateTime parseTimestampStrict(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is String) {
        final parsed = DateTime.tryParse(value);
        if (parsed != null) return parsed;
      }
      // Never fall back to DateTime.now() to prevent false ACTIVE states
      return DateTime.fromMillisecondsSinceEpoch(0);
    }

    final viewersRaw = data['authorizedViewers'];
    final List<String> viewers = viewersRaw is List
        ? viewersRaw.map((e) => e.toString().trim().toLowerCase()).toList()
        : <String>[];

    return DeviceModel(
      deviceId: doc.id,
      name: (data['name'] as String? ?? data['terminalName'] as String? ?? doc.id).trim(),
      ownerUid: (data['ownerUid'] as String? ?? '').trim(),
      ownerEmail: (data['ownerEmail'] as String? ?? '').trim(),
      authorizedViewers: viewers,
      isOnline: data['isOnline'] as bool? ?? false,
      lastPing: parseTimestampStrict(data['lastPing']),
      pairedAt: parseTimestampStrict(data['pairedAt'] ?? data['createdAt']),
      firmwareVersion: (data['firmwareVersion'] as String? ?? 'v1.0.0').trim(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'deviceId': deviceId,
      'name': name,
      'terminalName': name,
      'ownerUid': ownerUid,
      'ownerEmail': ownerEmail,
      'authorizedViewers': authorizedViewers,
      'isOnline': isOnline,
      'lastPing': Timestamp.fromDate(lastPing),
      'pairedAt': Timestamp.fromDate(pairedAt),
      'firmwareVersion': firmwareVersion,
    };
  }

  DeviceModel copyWith({
    String? deviceId,
    String? name,
    String? ownerUid,
    String? ownerEmail,
    List<String>? authorizedViewers,
    bool? isOnline,
    DateTime? lastPing,
    DateTime? pairedAt,
    String? firmwareVersion,
  }) {
    return DeviceModel(
      deviceId: deviceId ?? this.deviceId,
      name: name ?? this.name,
      ownerUid: ownerUid ?? this.ownerUid,
      ownerEmail: ownerEmail ?? this.ownerEmail,
      authorizedViewers: authorizedViewers ?? this.authorizedViewers,
      isOnline: isOnline ?? this.isOnline,
      lastPing: lastPing ?? this.lastPing,
      pairedAt: pairedAt ?? this.pairedAt,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
    );
  }
}

/// Reactive dual-stream provider complying strictly with Firestore rules:
/// 1. Owned devices: .where('ownerUid', isEqualTo: user.uid)
/// 2. Delegated devices: .where('authorizedViewers', arrayContains: user.email)
final devicesStreamProvider = StreamProvider<List<DeviceModel>>((ref) {
  final authUser = ref.watch(authStateChangesProvider).value;
  if (authUser == null) {
    return Stream.value(const <DeviceModel>[]);
  }

  final firestore = FirebaseFirestore.instance;
  final userEmail = authUser.email?.trim().toLowerCase() ?? '';

  final Stream<QuerySnapshot> ownedStream = firestore
      .collection('devices')
      .where('ownerUid', isEqualTo: authUser.uid)
      .snapshots();

  final Stream<QuerySnapshot>? viewerStream = userEmail.isNotEmpty
      ? firestore
      .collection('devices')
      .where('authorizedViewers', arrayContains: userEmail)
      .snapshots()
      : null;

  final controller = StreamController<List<DeviceModel>>();
  List<DeviceModel> latestOwned = [];
  List<DeviceModel> latestViewer = [];

  void emitMerged() {
    final Map<String, DeviceModel> mergedMap = {};
    for (final d in latestOwned) {
      mergedMap[d.deviceId] = d;
    }
    for (final d in latestViewer) {
      mergedMap[d.deviceId] = d;
    }
    if (!controller.isClosed) {
      controller.add(mergedMap.values.toList());
    }
  }

  final subOwned = ownedStream.listen((snapshot) {
    latestOwned = snapshot.docs.map((doc) => DeviceModel.fromFirestore(doc)).toList();
    emitMerged();
  }, onError: (err) {
    if (!controller.isClosed) controller.addError(err);
  });

  StreamSubscription? subViewer;
  if (viewerStream != null) {
    subViewer = viewerStream.listen((snapshot) {
      latestViewer = snapshot.docs.map((doc) => DeviceModel.fromFirestore(doc)).toList();
      emitMerged();
    }, onError: (_) {
      // Non-fatal if viewer query has temporary latency
    });
  }

  ref.onDispose(() {
    subOwned.cancel();
    subViewer?.cancel();
    controller.close();
  });

  return controller.stream;
});

class SelectedDeviceNotifier extends StateNotifier<String?> {
  SelectedDeviceNotifier() : super(null);

  void selectDevice(String deviceId) {
    state = deviceId;
  }

  void clearSelection() {
    state = null;
  }
}

final selectedDeviceIdProvider =
StateNotifierProvider<SelectedDeviceNotifier, String?>((ref) {
  return SelectedDeviceNotifier();
});

/// Returns the currently active DeviceModel based on selectedDeviceIdProvider
final currentDeviceProvider = Provider<DeviceModel?>((ref) {
  final devices = ref.watch(devicesStreamProvider).value ?? const [];
  final selectedId = ref.watch(selectedDeviceIdProvider);

  if (devices.isEmpty) return null;
  if (selectedId == null) return devices.first;

  return devices.firstWhere(
        (d) => d.deviceId == selectedId,
    orElse: () => devices.first,
  );
});

class DevicesNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref _ref;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  DevicesNotifier(this._ref) : super(const AsyncValue.data(null));

  Future<void> renameDevice(String deviceId, String newName) async {
    state = const AsyncValue.loading();
    try {
      final cleanName = newName.trim();
      await _firestore.collection('devices').doc(deviceId).update({
        'name': cleanName,
        'terminalName': cleanName,
      });
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> addAuthorizedViewer(String deviceId, String viewerEmail) async {
    state = const AsyncValue.loading();
    try {
      final cleanEmail = viewerEmail.trim().toLowerCase();
      await _firestore.collection('devices').doc(deviceId).update({
        'authorizedViewers': FieldValue.arrayUnion([cleanEmail]),
      });
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> removeAuthorizedViewer(String deviceId, String viewerEmail) async {
    state = const AsyncValue.loading();
    try {
      final cleanEmail = viewerEmail.trim().toLowerCase();
      await _firestore.collection('devices').doc(deviceId).update({
        'authorizedViewers': FieldValue.arrayRemove([cleanEmail]),
      });
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> deleteDevice(String deviceId) async {
    state = const AsyncValue.loading();
    try {
      await _firestore.collection('devices').doc(deviceId).delete();
      final currentSelected = _ref.read(selectedDeviceIdProvider);
      if (currentSelected == deviceId) {
        _ref.read(selectedDeviceIdProvider.notifier).clearSelection();
      }
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }
}

final devicesNotifierProvider =
StateNotifierProvider<DevicesNotifier, AsyncValue<void>>((ref) {
  return DevicesNotifier(ref);
});