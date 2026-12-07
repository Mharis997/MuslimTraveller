import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:planner/planner.dart';

import 'trip_record.dart';
import 'trip_store.dart';

class LegProgress {
  final int doneMeters, remainingMeters;
  final DateTime Function() _eta;
  const LegProgress(this.doneMeters, this.remainingMeters, this._eta);

  /// Read from the clock each time, so it moves on between GPS fixes.
  DateTime get eta => _eta();
}

/// The live state of a trip being driven. Fed positions by the screen.
class TripSession extends ChangeNotifier {
  final TripRecord trip;
  final TripStore store;
  final DateTime Function() now;
  LegProgress? progress;
  DateTime? _qualifying;

  /// Set when saving to storage failed; the trip goes on in memory. The
  /// screen shows it once and clears it.
  bool saveFailed = false;

  TripSession(this.trip, this.store, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  TripLeg get leg => trip.legs[trip.current];
  bool get finished => trip.endedAt != null;

  /// The next stop with a prayer deadline: the first unreached leg with a
  /// covered prayer.
  TripLeg? get nextPrayerLeg {
    for (final l in trip.legs.skip(trip.current)) {
      if (l.actualArrival == null && l.deadline != null) return l;
    }
    return null;
  }

  /// The prayer whose stop the projected arrival misses (after its
  /// [TripLeg.deadline]). Later legs keep their planned spacing after the
  /// current ETA. Never while parked at a reached stop.
  Prayer? get atRisk {
    final p = progress, d = nextPrayerLeg;
    if (p == null || d == null || leg.actualArrival != null) return null;
    final eta = p.eta.add(d.plannedArrival.difference(leg.plannedArrival));
    return eta.isAfter(d.deadline!) ? d.deadlinePrayer : null;
  }

  void onPosition(LatLng p, double speedMps) {
    if (finished) return;
    final l = leg;
    progress = _progress(l, p);
    if (l.actualArrival == null &&
        distanceMeters(p, l.to) <= 150 &&
        speedMps < 5 / 3.6) {
      // slower than 5 km/h
      final t = now();
      _qualifying ??= t;
      if (t.difference(_qualifying!) >= const Duration(seconds: 60)) {
        _qualifying = null;
        arrived(); // saves and notifies
        return;
      }
    } else {
      _qualifying = null;
    }
    notifyListeners();
  }

  LegProgress _progress(TripLeg l, LatLng p) {
    final pts = l.points;
    // Equirectangular metres around p; fine at leg scale.
    final k = cos(p.lat * pi / 180);
    (double, double) xy(LatLng q) =>
        ((q.lng - p.lng) * 111320 * k, (q.lat - p.lat) * 110540);
    var total = 0.0, bestD = double.infinity, bestAlong = 0.0, cum = 0.0;
    for (var i = 0; i + 1 < pts.length; i++) {
      final (ax, ay) = xy(pts[i]);
      final (bx, by) = xy(pts[i + 1]);
      final dx = bx - ax, dy = by - ay, len2 = dx * dx + dy * dy;
      final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
      final d = sqrt(pow(ax + t * dx, 2) + pow(ay + t * dy, 2));
      final len = sqrt(len2);
      if (d < bestD) {
        bestD = d;
        bestAlong = cum + t * len;
      }
      cum += len;
    }
    total = cum;
    final scale = total > 0 ? l.distanceMeters / total : 1.0;
    final done = (bestAlong * scale).round().clamp(0, l.distanceMeters);
    final remaining = max(0, l.distanceMeters - done);
    final secs = l.plannedArrival.difference(l.plannedStart).inSeconds;
    final speed = secs > 0 ? l.distanceMeters / secs : 0.0;
    final left = Duration(seconds: speed > 0 ? (remaining / speed).round() : 0);
    return LegProgress(
      done,
      remaining,
      speed > 0 ? () => now().add(left) : () => l.plannedArrival,
    );
  }

  /// Never throws: a failed save must not stop the trip or crash a button.
  Future<void> _commit() async {
    notifyListeners();
    try {
      await store.save(trip);
    } catch (_) {
      saveFailed = true;
      notifyListeners();
    }
  }

  Future<void> arrived() {
    leg.actualArrival = now();
    if (trip.current == trip.legs.length - 1) {
      trip.completed = true;
      trip.endedAt = now();
    }
    return _commit();
  }

  Future<void> startJourney() {
    if (trip.current >= trip.legs.length - 1 || leg.actualArrival == null) {
      return Future.value();
    }
    leg.actualDeparture = now();
    trip.current++;
    progress = null;
    _qualifying = null;
    return _commit();
  }

  Future<void> endTrip() {
    trip.endedAt = now();
    trip.completed = false;
    return _commit();
  }

  /// Prayers of legs reached count as prayed while their window is still
  /// open (the planner skips only windows open at planning time). Unreached
  /// tea and fuel stops stay; planner-chosen mosques are dropped.
  TripRequest replanRequest(LatLng here) {
    final t = now();
    return TripRequest(
      origin: here,
      destination: trip.destination.location,
      departure: t,
      alreadyPrayed: {
        for (final w in trip.prayed)
          if (w.end.isAfter(t)) w.prayer,
        for (final l in trip.legs)
          if (l.actualArrival != null)
            for (var k = 0; k < l.covers.length; k++)
              if (l.coversUntil[k].isAfter(t)) l.covers[k],
      },
      userStops: [
        for (var i = trip.current; i < trip.legs.length; i++)
          if (trip.legs[i].actualArrival == null &&
              (trip.legs[i].type == StopType.tea ||
                  trip.legs[i].type == StopType.fuel))
            Stop(
              id: 'user-$i',
              type: trip.legs[i].type!,
              name: trip.legs[i].name,
              location: trip.legs[i].to,
              dwell: trip.legs[i].plannedDeparture!.difference(
                trip.legs[i].plannedArrival,
              ),
              userAdded: true,
            ),
      ],
    );
  }

  /// Keeps a reached current leg (the user is parked there) and moves on to
  /// the next; an unreached one is replaced.
  void _leaveReached() {
    if (leg.actualArrival == null || trip.current >= trip.legs.length - 1) {
      return;
    }
    leg.actualDeparture ??= now();
    trip.current++;
  }

  /// [p], planned with [settings], starts at the current position, so its
  /// first leg replaces the current one unless that is already reached.
  Future<void> continueWith(Planned p, PlannerSettings settings) {
    _leaveReached();
    trip.legs = [
      ...trip.legs.sublist(0, trip.current),
      ...TripRecord.legsFromPlan(p, trip.destination, settings),
    ];
    progress = null;
    _qualifying = null;
    return _commit();
  }

  /// Drops the planner's mosques and prayer stops still ahead; unreached tea
  /// and fuel stops stay (the planner only ever adds mosques and prayer
  /// stops). A dropped leg's route merges into the next kept leg, and every
  /// later time moves earlier by the dropped dwell.
  Future<void> continueToDestination() {
    _leaveReached();
    final rest = trip.legs.sublist(trip.current);
    final kept = <TripLeg>[];
    var run = <TripLeg>[]; // dropped legs waiting for the next kept one
    var shift = Duration.zero, runShift = Duration.zero;
    for (var i = 0; i < rest.length; i++) {
      final l = rest[i], dest = i == rest.length - 1;
      if (run.isEmpty) runShift = shift;
      if (!dest &&
          l.actualArrival == null &&
          (l.type == StopType.mosque || l.type == StopType.prayerStop)) {
        run.add(l);
        shift += l.plannedDeparture!.difference(l.plannedArrival);
        continue;
      }
      final merged = [...run, l];
      kept.add(
        TripLeg(
          name: l.name,
          to: l.to,
          type: l.type,
          covers: dest ? const [] : l.covers,
          coversUntil: dest ? const [] : l.coversUntil,
          latestArrival: dest ? const [] : l.latestArrival,
          plannedStart: merged.first.plannedStart.subtract(runShift),
          plannedArrival: l.plannedArrival.subtract(shift),
          plannedDeparture: l.plannedDeparture?.subtract(shift),
          points: [
            for (var k = 0; k < merged.length; k++)
              ...merged[k].points.skip(k == 0 ? 0 : 1),
          ],
          distanceMeters: merged.fold(0, (a, x) => a + x.distanceMeters),
          actualArrival: l.actualArrival,
          actualDeparture: l.actualDeparture,
        ),
      );
      run = [];
    }
    trip.legs = [...trip.legs.sublist(0, trip.current), ...kept];
    progress = null;
    _qualifying = null;
    return _commit();
  }
}
