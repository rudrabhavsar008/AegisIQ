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
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      final scanStatus = statuses[Permission.bluetoothScan];
      final connectStatus = statuses[Permission.bluetoothConnect];
      final locationStatus = statuses[Permission.locationWhenInUse];

      if (scanStatus?.isPermanentlyDenied == true ||
          connectStatus?.isPermanentlyDenied == true ||
          locationStatus?.isPermanentlyDenied == true) {
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage:
              'Permissions are permanently denied. Please enable Bluetooth & Location in App Settings.',
          isBusy: false,
        );
        return false;
      }

      if (scanStatus?.isGranted != true || connectStatus?.isGranted != true) {
        state = state.copyWith(
          step: WifiReconfigStep.error,
          errorMessage:
              'Bluetooth (Nearby Devices) permission is required to scan the terminal.',
          isBusy: false,
        );
        return false;
      }

      if (locationStatus?.isGranted != true) {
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
      state = state.copyWith(
        step: WifiReconfigStep.error,
        errorMessage: 'BLUETOOTH_OFF',
        isBusy: false,
      );
      return;
    } else if (bleStatus == BleStatus.unauthorized) {
      state = state.copyWith(
        step: WifiReconfigStep.error,
        errorMessage:
            'Bluetooth authorization denied. Please allow Nearby Devices permission in App Settings.',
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

  /// Step 2: Push credentials and observe JSON/numeric notification status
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
    bool credentialsSent = false;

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
              } else if (credentialsSent &&
                  state.step == WifiReconfigStep.connecting) {
                // Only treat disconnect as success if ESP32 had already moved to connecting
                _updateFirestoreDeviceDoc(deviceId, ssid);
                state = state.copyWith(
                  step: WifiReconfigStep.success,
                  statusMessage:
                      'Credentials sent! Terminal is online on new Wi-Fi.',
                  isBusy: false,
                );
                _cleanUpSubscriptions();
              } else if (credentialsSent &&
                  state.step == WifiReconfigStep.transmitting) {
                state = state.copyWith(
                  step: WifiReconfigStep.error,
                  errorMessage:
                      'Connection dropped before terminal confirmed Wi-Fi update.',
                  isBusy: false,
                );
                _cleanUpSubscriptions();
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
              if (!credentialsSent) {
                state = state.copyWith(
                  step: WifiReconfigStep.error,
                  errorMessage: 'Feedback error: $err',
                  isBusy: false,
                );
              }
            },
          );

      // Give Android BLE stack time to register the CCCD notification descriptor
      await Future.delayed(const Duration(milliseconds: 350));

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
      credentialsSent = true;

      // Safety fallback timeout: NEVER assume success blindly
      Future.delayed(const Duration(seconds: 20), () {
        if (state.step == WifiReconfigStep.transmitting ||
            state.step == WifiReconfigStep.connecting) {
          state = state.copyWith(
            step: WifiReconfigStep.error,
            errorMessage:
                'No confirmation from terminal. Please verify Wi-Fi SSID/password and ensure the green LED is blinking.',
            isBusy: false,
          );
          _cleanUpSubscriptions();
        }
      });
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
      final rawStr = utf8.decode(rawBytes).trim();
      int? statusCode;

      // 1. Parse JSON payload sent by ESP32 (e.g., {"status":"CLAIM_OK","code":200})
      if (rawStr.startsWith('{')) {
        final decoded = jsonDecode(rawStr);
        if (decoded is Map<String, dynamic>) {
          final codeVal = decoded['code'];
          statusCode = codeVal is int ? codeVal : int.tryParse('$codeVal');
        }
      } else {
        // 2. Fallback for plain integer response
        statusCode = int.tryParse(rawStr);
      }

      if (statusCode == 100 || statusCode == 102) {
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
      } else if (statusCode == 400 || statusCode == 401 || statusCode == 422) {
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
