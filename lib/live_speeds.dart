import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import 'config.dart';

class LiveSpeeds {
  LiveSpeeds._(this.journeyId, this._client);

  final String journeyId;
  final MqttServerClient _client;

  bool get isConnected => _client.connectionStatus?.state == .connected;

  static Future<LiveSpeeds> connect(
    String token,
    String journeyId,
    void Function(double speed) onSpeed,
  ) async {
    final client = MqttServerClient.withPort(liveUrl, 'laim-rpc-$pid', 443)
      ..useWebSocket = true
      ..websocketProtocols = MqttClientConstants.protocolsSingleDefault
      ..keepAlivePeriod = 30
      ..logging(on: false)
      ..onDisconnected = () => stderr.writeln('Live socket closed');

    await client.connect('trainy-api-key', token);
    client.subscribe(
      'RISSERVICES/PROD/journey-positions/filtered/v1/$journeyId/+',
      .atMostOnce,
    );
    client.updates!.listen((messages) {
      for (final message in messages) {
        final publish = message.payload as MqttPublishMessage;
        final position = jsonDecode(utf8.decode(publish.payload.message));
        if (position['speed'] case final num speed) {
          onSpeed(speed.toDouble());
        }
      }
    });
    return LiveSpeeds._(journeyId, client);
  }

  void close() => _client.disconnect();
}
