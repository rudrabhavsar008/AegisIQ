import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

// BLE UUID definitions
final serviceUuid = Uuid.parse("AE615100-0001-1000-8000-00805F9B34FB");
final writeCharUuid = Uuid.parse("AE615101-0001-1000-8000-00805F9B34FB");
final notifyCharUuid = Uuid.parse("AE615102-0001-1000-8000-00805F9B34FB");

enum WifiReconfigStep {
  instruction,
  scanning,
  credentialsInput,
  transmitting,
  connecting,
  success,
  error,
}

class WifiReconfigState {
  final WifiReconfigStep step;
  final DiscoveredDevice? targetDevice;
  final String? statusMessage;
  final String? errorMessage;
  final bool isBusy;

  const WifiReconfigState({
    this.step = WifiReconfigStep.instruction,
    this.targetDevice,
    this.statusMessage,
    this.errorMessage,
    this.isBusy = false,
  });

  WifiReconfigState copyWith({
    WifiReconfigStep? step,
    DiscoveredDevice? targetDevice,
    String? statusMessage,
    String? errorMessage,
    bool? isBusy,
    bool clearError = false,
  }) {
    return WifiReconfigState(
      step: step ?? this.step,
      targetDevice: targetDevice ?? this.targetDevice,
      statusMessage: statusMessage ?? this.statusMessage,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isBusy: isBusy ?? this.isBusy,
    );
  }
}

class WifiReconfigNotifier extends StateNotifier<WifiReconfigState> {
  final FlutterReactiveBle _ble = FlutterReactiveBle();
  StreamSubscription<DiscoveredDevice>? _scanSub;
  StreamSubscription<ConnectionStateUpdate>? _connectionSub;
  StreamSubscription<List<int>>? _notifySub;

  WifiReconfigNotifier() : super(const WifiReconfigState());

  void reset() {
    _cleanUpSubscriptions();
    state = const WifiReconfigState();
  }

  void _cleanUpSubscriptions() {
    _scanSub?.cancel();
    _scanSub = null;
    _notifySub?.cancel();
    _notifySub = null;
    _connectionSub?.cancel();
    _connectionSub = null;
  }

  /// Request runtime permissions required for BLE scanning on Android & iOS
  Future<bool> _requestPermissions() async {
    if (Platform.isAndroid) {
      // 1. Check & Request Bluetooth permissions (Android 12+)
      final scanStatus = await Permission.bluetoothScan.request();
      await Permission.bluetoothConnect.request();

      // 2. Check & Request Location permission (Required for BLE beacon detection)
      final locationStatus = await Permission.locationWhenInUse.request();

      if (locationStatus.isPermanentlyDenied ||
          scanStatus.isPermanentlyDenied) {
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage:
              'Permissions are permanently denied. Please enable Location and Bluetooth in App Settings.',
          isBusy: false,
        );
        return false;
      }

      if (!locationStatus.isGranted) {
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage:
              'Location permission is required for Bluetooth scanning.',
          isBusy: false,
        );
        return false;
      }
    }
    return true;
  }

  /// Step 1: Check Bluetooth power, permissions, and scan for terminal
  Future<void> startTerminalScan(String deviceId) async {
    _cleanUpSubscriptions();

    // 1. Check permissions first
    final hasPermissions = await _requestPermissions();
    if (!hasPermissions) return;

    // 2. Check if Bluetooth is turned on
    final bleStatus = _ble.status;
    if (bleStatus == BleStatus.poweredOff) {
      // Request Bluetooth enable
      await Permission.bluetooth.request();
      if (_ble.status == BleStatus.poweredOff) {
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage:
              'Bluetooth is turned off. Please turn on Bluetooth to connect to the terminal.',
          isBusy: false,
        );
        return;
      }
    } else if (bleStatus == BleStatus.unauthorized) {
      state = state.copyWith(
        step: WifiReconfigStep.error,
        errorMessage:
            'Bluetooth authorization denied. Check your app permissions.',
        isBusy: false,
      );
      return;
    } else if (bleStatus == BleStatus.locationServicesDisabled) {
      state = state.copyWith(
        step: WifiReconfigStep.error,
        errorMessage:
            'Device Location service (GPS) is turned off. Please enable Location in phone settings.',
        isBusy: false,
      );
      return;
    }

    state = state.copyWith(
      step: WifiReconfigStep.scanning,
      statusMessage: 'Scanning for terminal BLE beacon...',
      clearError: true,
      isBusy: true,
    );

    final cleanId = deviceId.replaceAll(':', '').toUpperCase();

    _scanSub = _ble
        .scanForDevices(
          withServices: [serviceUuid],
          scanMode: ScanMode.lowLatency,
        )
        .listen(
          (device) {
            final matchesName =
                device.name.toUpperCase().contains(cleanId) ||
                device.name.toUpperCase().contains("AEGISIQ");
            if (matchesName ||
                device.id.replaceAll(':', '').toUpperCase() == cleanId) {
              _scanSub?.cancel();
              _scanSub = null;
              state = state.copyWith(
                step: WifiReconfigStep.credentialsInput,
                targetDevice: device,
                statusMessage:
                    'Connected to terminal. Enter Wi-Fi credentials.',
                isBusy: false,
              );
            }
          },
          onError: (err) {
            state = state.copyWith(
              step: WifiReconfigStep.error,
              errorMessage: 'Bluetooth scan error: $err',
              isBusy: false,
            );
          },
        );

    // Timeout scan after 20 seconds
    Future.delayed(const Duration(seconds: 20), () {
      if (state.step == WifiReconfigStep.scanning) {
        _scanSub?.cancel();
        _scanSub = null;
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage:
              'Terminal not found. Ensure the green LED is blinking and retry.',
          isBusy: false,
        );
      }
    });
  }

  /// Step 2: Push credentials and observe notification status
  Future<void> pushWifiCredentials({
    required String deviceId,
    required String ssid,
    required String password,
  }) async {
    final bleDevice = state.targetDevice;
    if (bleDevice == null) {
      state = state.copyWith(
        step: WifiReconfigStep.error,
        errorMessage: 'Target device lost. Please scan again.',
      );
      return;
    }

    state = state.copyWith(
      step: WifiReconfigStep.transmitting,
      statusMessage: 'Establishing secure BLE link...',
      isBusy: true,
      clearError: true,
    );

    final connCompleter = Completer<void>();

    _connectionSub = _ble
        .connectToDevice(
          id: bleDevice.id,
          connectionTimeout: const Duration(seconds: 15),
        )
        .listen(
          (connState) {
            if (connState.connectionState == DeviceConnectionState.connected) {
              if (!connCompleter.isCompleted) connCompleter.complete();
            } else if (connState.connectionState ==
                DeviceConnectionState.disconnected) {
              if (!connCompleter.isCompleted) {
                connCompleter.completeError(
                  'BLE connection lost before completion.',
                );
              }
            }
          },
          onError: (err) {
            if (!connCompleter.isCompleted) connCompleter.completeError(err);
          },
        );

    try {
      await connCompleter.future;

      state = state.copyWith(
        statusMessage: 'Subscribing to terminal feedback channel...',
      );

      final notifyChar = QualifiedCharacteristic(
        serviceId: serviceUuid,
        characteristicId: notifyCharUuid,
        deviceId: bleDevice.id,
      );

      _notifySub = _ble
          .subscribeToCharacteristic(notifyChar)
          .listen(
            (data) => _handleTerminalResponse(data, deviceId, ssid),
            onError: (err) {
              state = state.copyWith(
                step: WifiReconfigStep.error,
                errorMessage: 'Feedback error: $err',
                isBusy: false,
              );
            },
          );

      final payload = jsonEncode({
        "wifi_ssid": ssid.trim(),
        "wifi_pass": password.trim(),
      });

      final writeChar = QualifiedCharacteristic(
        serviceId: serviceUuid,
        characteristicId: writeCharUuid,
        deviceId: bleDevice.id,
      );

      state = state.copyWith(
        statusMessage: 'Transmitting credentials to hardware...',
      );

      await _ble.writeCharacteristicWithResponse(
        writeChar,
        value: utf8.encode(payload),
      );
    } catch (e) {
      state = state.copyWith(
        step: WifiReconfigStep.error,
        errorMessage: 'Transmission error: $e',
        isBusy: false,
      );
      _cleanUpSubscriptions();
    }
  }

  void _handleTerminalResponse(
    List<int> rawBytes,
    String deviceId,
    String newSsid,
  ) async {
    try {
      final codeStr = utf8.decode(rawBytes).trim();
      final statusCode = int.tryParse(codeStr);

      if (statusCode == 100) {
        state = state.copyWith(
          step: WifiReconfigStep.connecting,
          statusMessage: 'Connecting to new network...',
        );
      } else if (statusCode == 200) {
        await _updateFirestoreDeviceDoc(deviceId, newSsid);
        state = state.copyWith(
          step: WifiReconfigStep.success,
          statusMessage: 'Wi-Fi updated successfully.',
          isBusy: false,
        );
        _cleanUpSubscriptions();
      } else if (statusCode == 401) {
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage: 'Incorrect password or network not found.',
          isBusy: false,
        );
        _cleanUpSubscriptions();
      }
    } catch (_) {
      // Ignored malformed byte frame
    }
  }

  Future<void> _updateFirestoreDeviceDoc(
    String deviceId,
    String newSsid,
  ) async {
    try {
      await FirebaseFirestore.instance
          .collection('devices')
          .doc(deviceId)
          .update({
            'lastConfiguredAt': FieldValue.serverTimestamp(),
            'activeSsid': newSsid,
          });
    } catch (_) {}
  }

  @override
  void dispose() {
    _cleanUpSubscriptions();
    super.dispose();
  }
}

final wifiReconfigProvider =
    StateNotifierProvider.autoDispose<WifiReconfigNotifier, WifiReconfigState>((
      ref,
    ) {
      return WifiReconfigNotifier();
    });
