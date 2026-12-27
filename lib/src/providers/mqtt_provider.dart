import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import '../models/access_log.dart';

class MqttProvider with ChangeNotifier {
  MqttServerClient? client;
  List<AccessLog> logs = [];
  bool isConnected = false;

  final String broker = 'broker.hivemq.com';
  final String topic = 'rcti/gate51/access_logs';

  MqttProvider() {
    _connect();
  }

  Future<void> _connect() async {
    // Generate a unique client ID to prevent connection drops
    client = MqttServerClient(
      broker,
      'FlutterApp_${DateTime.now().millisecondsSinceEpoch}',
    );
    client!.port = 1883;
    client!.logging(on: false);
    client!.keepAlivePeriod = 60;
    client!.onDisconnected = _onDisconnected;

    final connMess = MqttConnectMessage()
        .withClientIdentifier(
          'FlutterApp_${DateTime.now().millisecondsSinceEpoch}',
        )
        .startClean();
    client!.connectionMessage = connMess;

    try {
      await client!.connect();
    } on NoConnectionException catch (e) {
      debugPrint('MQTT Client exception: $e');
      client!.disconnect();
    } on SocketException catch (e) {
      debugPrint('MQTT Socket exception: $e');
      client!.disconnect();
    }

    if (client!.connectionStatus!.state == MqttConnectionState.connected) {
      isConnected = true;
      notifyListeners();

      client!.subscribe(topic, MqttQos.atLeastOnce);
      client!.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
        // final MqttPublishMessage recMess = c[0].payload as MqttPublishMessage;
        // final String pt = MqttPublishPayload.bytesToStringAsString(
        //   recMess.payload.message,
        // );

        try {
          // final jsonData = jsonDecode(pt);
          // final newLog = AccessLog.fromJson(jsonData);
          // Insert new logs at the top of the list
          // logs.insert(0, newLog);
          notifyListeners();
        } catch (e) {
          debugPrint("Failed to parse JSON: $e");
        }
      });
    }
  }

  void _onDisconnected() {
    isConnected = false;
    notifyListeners();
    // Attempt reconnect after 5 seconds
    Future.delayed(const Duration(seconds: 5), _connect);
  }
}
