import 'dart:async';
import 'dart:convert';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/ble_permission_service.dart';
import '../services/ble_provisioning_service.dart';

enum BleStep { idle, scanning, connecting, transporting, verified, failed }

class BleProvisioningState {
  final BleStep step;
  final List<DiscoveredDevice> discoveredTerminals;
  final DiscoveredDevice? selectedTerminal;
  final String statusMessage;
  final String? errorMessage;

  const BleProvisioningState({
    this.step = BleStep.idle,
    this.discoveredTerminals = const [],
    this.selectedTerminal,
    this.statusMessage = '',
    this.errorMessage,
  });

  BleProvisioningState copyWith({
    BleStep? step,
    List<DiscoveredDevice>? discoveredTerminals,
    DiscoveredDevice? selectedTerminal,
    String? statusMessage,
    String? errorMessage,
  }) {
    return BleProvisioningState(
      step: step ?? this.step,
      discoveredTerminals: discoveredTerminals ?? this.discoveredTerminals,
      selectedTerminal: selectedTerminal ?? this.selectedTerminal,
      statusMessage: statusMessage ?? this.statusMessage,
      errorMessage: errorMessage,
    );
  }
}

final bleProvisioningProvider =
StateNotifierProvider.autoDispose<BleProvisioningNotifier, BleProvisioningState>((ref) {
  return BleProvisioningNotifier();
});

class BleProvisioningNotifier extends StateNotifier<BleProvisioningState> {
  final BleProvisioningService _service = BleProvisioningService();
  StreamSubscription? _scanSub;
  StreamSubscription? _connSub;
  StreamSubscription? _statusSub;

  BleProvisioningNotifier() : super(const BleProvisioningState());

  Future<void> startScan() async {
    final hasPermissions = await BlePermissionService.requestBlePermissions();
    if (!hasPermissions) {
      state = state.copyWith(
        step: BleStep.failed,
        errorMessage: 'Bluetooth or Location permissions denied.',
      );
      return;
    }

    state = state.copyWith(
      step: BleStep.scanning,
      discoveredTerminals: [],
      statusMessage: 'Scanning for AegisIQ terminals in pairing mode...',
    );

    _scanSub?.cancel();
    _scanSub = _service.scanForTerminals().listen(
          (device) {
        if (!state.discoveredTerminals.any((d) => d.id == device.id)) {
          state = state.copyWith(
            discoveredTerminals: [...state.discoveredTerminals, device],
          );
        }
      },
      onError: (err) {
        state = state.copyWith(
          step: BleStep.failed,
          errorMessage: 'BLE scan error: $err',
        );
      },
    );
  }

  void selectTerminal(DiscoveredDevice device) {
    _scanSub?.cancel();
    state = state.copyWith(selectedTerminal: device);
  }

  Future<void> provisionTerminal({
    required String ssid,
    required String password,
    required String claimToken,
    required String ownerUid,
  }) async {
    final device = state.selectedTerminal;
    if (device == null) return;

    state = state.copyWith(
      step: BleStep.connecting,
      statusMessage: 'Connecting to terminal ${device.name.isEmpty ? device.id : device.name}...',
    );

    _connSub?.cancel();
    _connSub = _service.connectToTerminal(device.id).listen((connState) async {
      if (connState.connectionState == DeviceConnectionState.connected) {
        state = state.copyWith(
          step: BleStep.transporting,
          statusMessage: 'Sending Wi-Fi & claim token to hardware...',
        );

        _listenToTerminalStatus(device.id);

        try {
          await _service.sendProvisioningPayload(
            deviceId: device.id,
            ssid: ssid,
            password: password,
            claimToken: claimToken,
            ownerUid: ownerUid,
          );
        } catch (e) {
          state = state.copyWith(
            step: BleStep.failed,
            errorMessage: 'Failed to write credentials: $e',
          );
        }
      } else if (connState.connectionState == DeviceConnectionState.disconnected &&
          state.step != BleStep.verified) {
        state = state.copyWith(
          step: BleStep.failed,
          errorMessage: 'Terminal connection closed prematurely.',
        );
      }
    });
  }

  void _listenToTerminalStatus(String deviceId) {
    _statusSub?.cancel();
    _statusSub = _service.subscribeToTerminalStatus(deviceId).listen((data) {
      final msg = utf8.decode(data);
      if (msg.contains("WIFI_CONNECTED") || msg.contains("CLAIM_OK")) {
        state = state.copyWith(
          step: BleStep.verified,
          statusMessage: 'Terminal successfully claimed & connected to Wi-Fi!',
        );
      } else if (msg.contains("WIFI_FAILED") || msg.contains("TOKEN_INVALID")) {
        state = state.copyWith(
          step: BleStep.failed,
          errorMessage: 'Terminal reported error: $msg',
        );
      }
    });
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _connSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }
}