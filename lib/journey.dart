import 'dart:convert';

import 'config.dart';
import 'ice_sets.dart';

typedef Stop = ({String name, int arrival, int delay});
typedef Standing = ({String name, int departure});
typedef TrainSet = ({String series, String number, int maxSpeed});

DateTime? _time(dynamic value) =>
    value is String ? DateTime.tryParse(value) : null;

List<dynamic> _list(dynamic value) => value is List ? value : const [];

int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

dynamic activeCheckin(dynamic feed, DateTime now) {
  final checkins = [
    for (final day in _list(feed['items']))
      for (final trip in _list(day['checkIns'])) ..._list(trip['checkIns']),
  ];

  for (final checkin in checkins) {
    final category = (checkin['displayName'] as String?)?.split(' ').first;
    final departure = _time(checkin['checkIn']?['plannedDeparture']);
    final isAfter = departure != null && !departure.isAfter(now);
    if (highspeed.contains(category) && isAfter) {
      return checkin;
    }
  }

  return null;
}

Stop? nextStop(dynamic journey, String destination, DateTime now) {
  final arrivals = _list(journey['events'])
      .where((event) => event['type'] == 'ARRIVAL');

  for (final arrival in arrivals) {
    final arrives = _time(arrival['time']);
    final planned = _time(arrival['timeSchedule']);
    if (arrives == null || planned == null) {
      return null;
    }

    final isStop =
        arrival['cancelled'] != true && arrival['noPassengerChange'] != true;
    if (arrives.isAfter(now) && isStop) {
      final delay = arrives.difference(planned).inMinutes;
      return (
        name: arrival['stopPlace']['name'] as String,
        arrival: _seconds(arrives),
        delay: delay,
      );
    }

    if (arrival['stopPlace']['evaNumber'] == destination) {
      return null;
    }
  }
  return null;
}

Standing? standingAt(dynamic journey, DateTime now) {
  final events = _list(journey['events']);
  for (var i = 0; i + 1 < events.length; i++) {
    final (arrival, departure) = (events[i], events[i + 1]);
    final isStop =
        arrival['type'] == 'ARRIVAL' &&
        departure['type'] == 'DEPARTURE' &&
        arrival['stopPlace']['evaNumber'] ==
            departure['stopPlace']['evaNumber'] &&
        arrival['cancelled'] != true;
    final arrived = _time(arrival['time']);
    final departs = _time(departure['time']);
    if (isStop &&
        arrived != null &&
        departs != null &&
        !arrived.isAfter(now) &&
        now.isBefore(departs)) {
      return (
        name: arrival['stopPlace']['name'] as String,
        departure: _seconds(departs),
      );
    }
  }
  return null;
}

String? stationName(dynamic journey, String evaNumber) =>
    _list(journey['events'])
            .where((event) => event['stopPlace']['evaNumber'] == evaNumber)
            .firstOrNull?['stopPlace']['name']
        as String?;

dynamic departureFrom(dynamic journey, dynamic station) =>
    _list(journey['events']).firstWhere(
      (event) =>
          event['type'] == 'DEPARTURE' &&
          event['stopPlace']['evaNumber'] == station,
    );

TrainSet? parseTrainSet(dynamic sequence, String journeyId) {
  final group = _list(sequence['groups'])
      .where((group) => group['journeyID'] == journeyId)
      .firstOrNull;
  final name = group?['name'];
  if (name is! String) {
    return null;
  }

  final number = name.replaceFirst(RegExp('^[^1-9]*'), '');
  final known = iceSets[number];
  if (known == null) {
    return null;
  }

  return (series: known.series, number: number, maxSpeed: known.maxSpeed);
}
