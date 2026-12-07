import 'package:planner/planner.dart';

import 'trip_controller.dart' show NamedPlace;

String? _t(DateTime? d) => d?.toUtc().toIso8601String();
DateTime? _d(Object? s) =>
    s == null ? null : DateTime.parse(s as String).toUtc();
List<double> _ll(LatLng p) => [p.lat, p.lng];
LatLng _unll(Object? l) {
  final a = l as List;
  return LatLng((a[0] as num).toDouble(), (a[1] as num).toDouble());
}

Map<String, dynamic> _place(NamedPlace p) => {
  'name': p.name,
  'at': _ll(p.location),
};
NamedPlace _unplace(Object? j) {
  final m = j as Map;
  return NamedPlace(m['name'] as String, _unll(m['at']));
}

const _pair = {
  Prayer.dhuhr: Prayer.asr,
  Prayer.asr: Prayer.dhuhr,
  Prayer.maghrib: Prayer.isha,
  Prayer.isha: Prayer.maghrib,
};

/// A prayer already prayed before the trip, with the end of its window.
class PrayedWindow {
  final Prayer prayer;
  final DateTime end;
  const PrayedWindow(this.prayer, this.end);
}

/// One hop of a trip: driving to [to], then a stop there (none at the end).
class TripLeg {
  final String name;
  final LatLng to;

  /// Null for the destination.
  final StopType? type;
  final List<Prayer> covers;

  /// The end of each covered window, parallel to [covers].
  final List<DateTime> coversUntil;

  /// The latest arrival that still makes each covered prayer, parallel to
  /// [covers], by the planner's own coverage rule (see [legsFromPlan]).
  final List<DateTime> latestArrival;

  /// When the leg's driving was planned to start (previous departure, or the
  /// trip's departure for the first leg).
  final DateTime plannedStart;
  final DateTime plannedArrival;
  final DateTime? plannedDeparture;

  final List<LatLng> points;
  final int distanceMeters;
  DateTime? actualArrival, actualDeparture;

  /// The earliest [latestArrival]: arriving later misses a prayer.
  DateTime? get deadline => latestArrival.isEmpty
      ? null
      : latestArrival.reduce((a, b) => b.isBefore(a) ? b : a);

  /// The prayer that [deadline] is for.
  Prayer? get deadlinePrayer =>
      deadline == null ? null : covers[latestArrival.indexOf(deadline!)];

  TripLeg({
    required this.name,
    required this.to,
    required this.type,
    required this.covers,
    required this.coversUntil,
    required this.latestArrival,
    required this.plannedStart,
    required this.plannedArrival,
    required this.plannedDeparture,
    required this.points,
    required this.distanceMeters,
    this.actualArrival,
    this.actualDeparture,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'to': _ll(to),
    'type': type?.name,
    'covers': [for (final c in covers) c.name],
    'coversUntil': [for (final d in coversUntil) _t(d)],
    'latestArrival': [for (final d in latestArrival) _t(d)],
    'plannedStart': _t(plannedStart),
    'plannedArrival': _t(plannedArrival),
    'plannedDeparture': _t(plannedDeparture),
    'points': [for (final p in points) _ll(p)],
    'distanceMeters': distanceMeters,
    'actualArrival': _t(actualArrival),
    'actualDeparture': _t(actualDeparture),
  };

  factory TripLeg.fromJson(Map<String, dynamic> j) => TripLeg(
    name: j['name'] as String,
    to: _unll(j['to']),
    type: j['type'] == null ? null : StopType.values.byName(j['type']),
    covers: [for (final c in j['covers'] as List) Prayer.values.byName(c)],
    coversUntil: [for (final d in j['coversUntil'] as List) _d(d)!],
    latestArrival: [for (final d in j['latestArrival'] as List) _d(d)!],
    plannedStart: _d(j['plannedStart'])!,
    plannedArrival: _d(j['plannedArrival'])!,
    plannedDeparture: _d(j['plannedDeparture']),
    points: [for (final p in j['points'] as List) _unll(p)],
    distanceMeters: j['distanceMeters'] as int,
    actualArrival: _d(j['actualArrival']),
    actualDeparture: _d(j['actualDeparture']),
  );
}

/// A trip in progress or finished, with what actually happened on it.
class TripRecord {
  final String id;
  final NamedPlace origin, destination;
  final DateTime startedAt;
  DateTime? endedAt;
  bool completed;
  List<TripLeg> legs;
  int current;
  final List<LatLng> route;

  /// Windows ticked as already prayed when the trip was planned.
  final List<PrayedWindow> prayed;

  TripRecord({
    required this.id,
    required this.origin,
    required this.destination,
    required this.startedAt,
    required this.legs,
    required this.route,
    this.endedAt,
    this.completed = false,
    this.current = 0,
    this.prayed = const [],
  });

  factory TripRecord.fromPlan(
    Planned p,
    NamedPlace origin,
    NamedPlace destination,
    PlannerSettings settings, {
    required String id,
    required DateTime startedAt,
  }) => TripRecord(
    id: id,
    origin: origin,
    destination: destination,
    startedAt: startedAt,
    legs: legsFromPlan(p, destination, settings),
    route: p.timeline.polyline,
    prayed: [
      for (final c in p.coverage)
        if (c.kind == CoverageKind.alreadyPrayed)
          PrayedWindow(c.window.prayer, c.window.end),
    ],
  );

  /// One leg per stop plus the destination. A prayer's latest arrival
  /// follows the planner's coverage: a combined pair (combining on, both
  /// prayers at this stop) until the later end minus the combined dwell; one
  /// prayer until its end minus the prayer dwell; the destination until the
  /// end minus the margin.
  static List<TripLeg> legsFromPlan(
    Planned p,
    NamedPlace destination,
    PlannerSettings s,
  ) {
    final n = p.stops.length;
    final tl = p.timeline;
    return [
      for (var i = 0; i <= n; i++)
        () {
          final leg = p.route.legs[i];
          // Coverage is the source of truth; atRisk entries cover nothing.
          final cov = [
            for (final c in p.coverage)
              if (i < n
                  ? c.kind == CoverageKind.stop && c.stopIndex == i
                  : c.kind == CoverageKind.destination)
                c.window,
          ];
          DateTime latest(PrayerWindow w) {
            if (i == n) return w.end.subtract(s.margin);
            final pw = s.combine
                ? cov.where((x) => x.prayer == _pair[w.prayer]).firstOrNull
                : null;
            if (pw == null) return w.end.subtract(s.prayerDwell);
            final end = pw.end.isAfter(w.end) ? pw.end : w.end;
            return end.subtract(s.combinedDwell);
          }

          return TripLeg(
            name: i < n ? p.stops[i].name : destination.name,
            to: i < n ? p.stops[i].location : leg.points.last,
            type: i < n ? p.stops[i].type : null,
            covers: [for (final w in cov) w.prayer],
            coversUntil: [for (final w in cov) w.end],
            latestArrival: [for (final w in cov) latest(w)],
            plannedStart: i == 0 ? tl.departure : tl.departureFrom(i - 1),
            plannedArrival: i < n ? tl.arrivalAt(i) : tl.arrival,
            plannedDeparture: i < n ? tl.departureFrom(i) : null,
            points: leg.points,
            distanceMeters: leg.distanceMeters,
          );
        }(),
    ];
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'origin': _place(origin),
    'destination': _place(destination),
    'startedAt': _t(startedAt),
    'endedAt': _t(endedAt),
    'completed': completed,
    'legs': [for (final l in legs) l.toJson()],
    'current': current,
    'route': [for (final p in route) _ll(p)],
    'prayed': [
      for (final w in prayed) {'prayer': w.prayer.name, 'end': _t(w.end)},
    ],
  };

  factory TripRecord.fromJson(Map<String, dynamic> j) => TripRecord(
    id: j['id'] as String,
    origin: _unplace(j['origin']),
    destination: _unplace(j['destination']),
    startedAt: _d(j['startedAt'])!,
    endedAt: _d(j['endedAt']),
    completed: j['completed'] as bool,
    legs: [
      for (final l in j['legs'] as List)
        TripLeg.fromJson(Map<String, dynamic>.from(l as Map)),
    ],
    current: j['current'] as int,
    route: [for (final p in j['route'] as List) _unll(p)],
    prayed: [
      for (final w in j['prayed'] as List)
        PrayedWindow(Prayer.values.byName(w['prayer']), _d(w['end'])!),
    ],
  );
}
