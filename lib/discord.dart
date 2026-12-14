import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'ipc_pipe.dart';
import 'journey.dart';
import 'ride.dart';

class DiscordIpc {
  DiscordIpc._(this._pipe);

  final IpcPipe _pipe;

  static Future<DiscordIpc> connect(String appId) async {
    final discord = DiscordIpc._(await IpcPipe.open());
    await discord._send(0, {'v': 1, 'client_id': appId});
    return discord;
  }

  Future<void> setActivity(Map<String, dynamic>? activity) => _send(1, {
    'cmd': 'SET_ACTIVITY',
    'args': {'pid': pid, 'activity': ?activity},
    'nonce': '${DateTime.now().microsecondsSinceEpoch}',
  });

  Future<void> clearActivity() => setActivity(null);

  Future<void> close() => _pipe.close();

  Future<void> _send(int opcode, Map<String, dynamic> payload) {
    final body = utf8.encode(jsonEncode(payload));
    final header = ByteData(8)
      ..setUint32(0, opcode, .little)
      ..setUint32(4, body.length, .little);

    return _pipe.send(
      Uint8List.fromList([...header.buffer.asUint8List(), ...body]),
    );
  }

  String _buildTrainSpeedText(double speed, TrainSet trainSet) {
    final speedText = '${speed.round()} km/h';
    return '$speedText (max ${trainSet.maxSpeed})';
  }

  Future<void> show(Ride ride, double? speed) {
    final now = DateTime.now();
    final stop = nextStop(ride.journey, ride.destination, now);
    if (stop == null) {
      return clearActivity();
    }

    final (details, countdownEnd) = switch (standingAt(ride.journey, now)) {
      (:final name, :final departure) => ('Stopped at $name', departure),
      null when stop.delay > 0 => (
        'Next stop: ${stop.name} (+${stop.delay})',
        stop.arrival,
      ),
      null => ('Next stop: ${stop.name}', stop.arrival),
    };
    final trainSet = ride.trainSet;
    final state = switch ((speed, trainSet)) {
      (final double speed, final TrainSet trainSet) => _buildTrainSpeedText(
        speed,
        trainSet,
      ),
      (final double speed, null) => '${speed.round()} km/h',
      (null, _) => null,
    };

    return setActivity({
      'name': ride.train,
      'status_display_type': 0,
      'details': details,
      'state': ?state,
      'timestamps': {'end': countdownEnd},
      if (trainSet != null)
        'assets': {
          'large_image': trainSet.series,
          'large_text': 'Series ${trainSet.series}, Tz ${trainSet.number}',
        },
    });
  }
}
