import 'dart:io';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'config.dart';
import 'journey.dart';

class Ride {
  Ride({
    required this.train,
    required this.journeyId,
    required this.journey,
    required this.destination,
    required this.trainSet,
  });

  final String train;
  final String journeyId;
  final dynamic journey;
  final String destination;
  final TrainSet? trainSet;
}

Future<Ride?> currentRide(
  http.Client client,
  String userId,
  TrainSet? trainSet,
) async {
  final feed = await getJson(
    client.get(Uri.parse('$trainyUrl/users/$userId/checkins?page=0')),
  );
  if (feed == null) {
    print('No check-ins found');
    return null;
  }

  final now = DateTime.now();
  final feedCheckin = activeCheckin(feed, now);
  if (feedCheckin == null) {
    print('No active check-in found');
    return null;
  }

  final train = feedCheckin['displayName'] as String;
  final checkin = feedCheckin['checkIn'];
  final journeyId = checkin['journeyId'] as String;
  final destination = checkin['arrivalStationId'] as String;
  final journey = await getJson(utd2(client, 'ris-journeys/v2/$journeyId'));
  final destinationName = stationName(journey, destination) ?? destination;
  print('Found check-in: $train to $destinationName ($journeyId)');

  final stop = nextStop(journey, destination, now);
  if (stop == null) {
    print('$train has already arrived in $destinationName');
    return null;
  }
  print('Next stop: ${stop.name}${stop.delay > 0 ? ' (+${stop.delay})' : ''}');

  try {
    trainSet ??= await fetchTrainSet(client, journey, checkin);
  } catch (e) {
    stderr.writeln('Error while fetching the train set: $e');
  }

  if (trainSet != null) {
    print(
      'Train set: Series ${trainSet.series}, Tz ${trainSet.number}, max ${trainSet.maxSpeed} km/h',
    );
  }

  return Ride(
    train: train,
    journeyId: journeyId,
    journey: journey,
    destination: destination,
    trainSet: trainSet,
  );
}

String _getDateByJourneyId(String journeyId) {
  return '${journeyId.substring(0, 4)}-${journeyId.substring(4, 6)}-${journeyId.substring(6, 8)}';
}

Future<TrainSet?> fetchTrainSet(
  http.Client client,
  dynamic journey,
  dynamic checkin,
) async {
  print('Fetching train set...');
  final station = checkin['departureStationId'] as String;
  final departure = departureFrom(journey, station);
  final journeyId = journey['journeyID'] as String;
  final date = _getDateByJourneyId(journeyId);

  final sequence = await getJson(
    utd2(client, 'ris-transports/v3/vehicle-sequences/departures/unmatched', {
      'date': date,
      'journeyNumber': '${departure['transport']['number']}',
      'category': departure['transport']['category'] as String,
      'evaNumber': station,
      'timeSchedule': departure['timeSchedule'] as String,
      'includePosition': 'true',
      'includeAmenities': 'false',
    }),
  );
  return sequence == null ? null : parseTrainSet(sequence, journeyId);
}
