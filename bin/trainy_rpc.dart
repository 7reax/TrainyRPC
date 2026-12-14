import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:trainy_rpc/api.dart';
import 'package:trainy_rpc/config.dart';
import 'package:trainy_rpc/discord.dart';
import 'package:trainy_rpc/live_speeds.dart';
import 'package:trainy_rpc/ride.dart';
import 'package:trainy_rpc/trainy_auth.dart';

Future<void> main() async {
  final missing = missingDefines();
  if (missing.isNotEmpty) {
    stderr.writeln('Missing build defines: ${missing.join(', ')}');
    exit(1);
  }

  final client = http.Client();
  final auth = TrainyAuth.load();
  final token = await auth.accessToken(client);
  final me = await getJson(
    client.get(
      Uri.parse('$trainyUrl/users/@me'),
      headers: {'Authorization': 'Bearer $token'},
    ),
  );
  final userId = me['user']['_id'] as String;
  print('Logged in as ${me['user']['username']}');

  print('Connecting to discord ipc...');
  final discord = await DiscordIpc.connect(discordAppId);
  print(
    'Connected! Trainy rich presence is running. Stop it by pressing Ctrl + C',
  );

  Ride? ride;
  double? speed;
  LiveSpeeds? live;

  void redraw() {
    final current = ride;
    current == null ? discord.clearActivity() : discord.show(current, speed);
  }

  Future<void> checkRide() async {
    print('Checking for a ride...');
    try {
      ride = await currentRide(client, userId, ride?.trainSet);
    } catch (e) {
      stderr.writeln('Error while updating the ride: $e');
    }

    final journeyId = ride?.journeyId;
    final current = live;
    if (current != null &&
        current.journeyId == journeyId &&
        current.isConnected) {
      return;
    }

    if (current != null) {
      print('Closing live speeds for ${current.journeyId}');
      current.close();
    }
    live = null;
    speed = null;
    if (journeyId == null) {
      return;
    }

    print('Connecting live speeds for $journeyId...');

    try {
      final token = await auth.accessToken(client);
      live = await LiveSpeeds.connect(token, journeyId, (newSpeed) {
        speed = newSpeed;
        redraw();
      });
      print('Live speeds connected');
    } catch (e) {
      stderr.writeln('Error while connecting the live socket: $e');
    }
  }

  await checkRide();
  redraw();
  Timer.periodic(const Duration(minutes: 5), (_) => checkRide());
  Timer.periodic(const Duration(seconds: 15), (_) => redraw());

  await ProcessSignal.sigint.watch().first;
  print('Received Ctrl + C');
  await discord.clearActivity();
  await discord.close();
  exit(0);
}
