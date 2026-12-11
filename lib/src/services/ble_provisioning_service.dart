import 'dart:async';
import 'dart:convert';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

class BleProvisioningService {
  final FlutterReactiveBle _ble = FlutterReactiveBle();

  // AegisIQ Provisioning GATT Service & Characteristic UUIDs
  static final Uuid serviceUuid =
  Uuid.parse("AE615100-0001-1000-8000-00805F9B34FB");
  static final Uuid payloadCharUuid =
  Uuid.parse("AE615101-0001-1000-8000-00805F9B34FB");
  static final Uuid statusCharUuid =
  Uuid.parse("AE615102-0001-1000-8000-00805F9B34FB");

  Stream<DiscoveredDevice> scanForTerminals() {
    return _ble.scanForDevices(
      withServices: [serviceUuid],
      scanMode: ScanMode.lowLatency,
    );
  }

  Stream<ConnectionStateUpdate> connectToTerminal(String deviceId) {
    return _ble.connectToDevice(
      id: deviceId,
      connectionTimeout: const Duration(seconds: 15),
    );
  }

  Future<void> sendProvisioningPayload({
    required String deviceId,
    required String ssid,
    required String password,
    required String claimToken,
    required String ownerUid,
  }) async {
    final characteristic = QualifiedCharacteristic(
      serviceId: serviceUuid,
      characteristicId: payloadCharUuid,
      deviceId: deviceId,
    );

    final payloadMap = {
      "wifi_ssid": ssid,
      "wifi_pass": password,
      "claim_token": claimToken,
      "owner_uid": ownerUid,
    };

    final bytes = utf8.encode(jsonEncode(payloadMap));
    await _ble.writeCharacteristicWithResponse(characteristic, value: bytes);
  }

  Stream<List<int>> subscribeToTerminalStatus(String deviceId) {
    final characteristic = QualifiedCharacteristic(
      serviceId: serviceUuid,
      characteristicId: statusCharUuid,
      deviceId: deviceId,
    );
    return _ble.subscribeToCharacteristic(characteristic);
  }
}