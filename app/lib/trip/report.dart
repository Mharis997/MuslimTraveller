import 'package:planner/planner.dart';

import '../strings.dart';
import 'format.dart';
import 'trip_record.dart';

/// One covered prayer at one stop. [inTime] is null when the stop was never
/// reached (the trip ended early).
class PrayerResult {
  final Prayer prayer;
  final String stopName;
  final bool? inTime;
  const PrayerResult(this.prayer, this.stopName, this.inTime);

  String get label => switch (inTime) {
    true => S.reachedInTime,
    false => S.late,
    null => S.notReached,
  };
}

/// What happened on [t]: totals and a verdict per prayer stop.
class TripReport {
  final TripRecord t;
  final Duration prayerDwell;
  TripReport(this.t, {required this.prayerDwell});

  Duration get total => (t.endedAt ?? t.startedAt).difference(t.startedAt);

  /// Time parked, over the stops that have both an arrival and a departure.
  Duration get stopped => t.legs.fold(Duration.zero, (a, l) {
    final x = l.actualArrival, y = l.actualDeparture;
    return x == null || y == null ? a : a + y.difference(x);
  });

  Duration get driving => total - stopped;

  int get distanceMeters => t.legs.fold(0, (a, l) => a + l.distanceMeters);

  /// In time when the arrival plus the prayer dwell fits that prayer's window.
  List<PrayerResult> get prayers => [
    for (final l in t.legs)
      for (final (i, p) in l.covers.indexed)
        PrayerResult(
          p,
          l.name,
          l.actualArrival == null
              ? null
              : !l.actualArrival!.add(prayerDwell).isAfter(l.coversUntil[i]),
        ),
  ];

  /// Plain text for sharing; [offset] replaces the device zone (tests).
  String asText({Duration? offset}) {
    String h(DateTime? d) =>
        d == null ? S.notRecorded : hhmm(d, offset: offset);
    final first = t.legs.isEmpty ? null : t.legs.first.plannedStart;
    return [
      S.tripReport,
      '${t.origin.name} -> ${t.destination.name}',
      S.startEnd(h(t.startedAt), h(t.endedAt)),
      if (first != null)
        S.planned(S.startEnd(h(first), h(t.legs.last.plannedArrival))),
      S.totalLine(hoursMinutes(total)),
      S.drivingStopped(hoursMinutes(driving), hoursMinutes(stopped)),
      S.distanceLine(km(distanceMeters)),
      for (final p in prayers)
        S.prayerResult(S.prayerName(p.prayer), p.stopName, p.label),
    ].join('\n');
  }
}
