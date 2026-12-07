import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/trip/format.dart';
import 'package:muslim_traveller/trip/report.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:planner/planner.dart';

import 'trip_fixtures.dart';

const dwell = Duration(minutes: 20);

DateTime at(int h, [int m = 0]) => DateTime.utc(2026, 6, 1, h, m);

/// The fixture trip with m1 (Dhuhr, to 15:00) reached at [m1] and m2 (Asr,
/// to 18:00) at [m2]; null leaves a stop unreached.
TripRecord trip({DateTime? m1, DateTime? m2, DateTime? end, bool done = true}) {
  final r = TripRecord.fromPlan(
    fixturePlan(),
    home,
    away,
    id: 'x',
    startedAt: t0,
  );
  for (final (i, a) in [(0, m1), (2, m2)]) {
    if (a == null) continue;
    r.legs[i]
      ..actualArrival = a
      ..actualDeparture = a.add(const Duration(minutes: 30));
  }
  r.endedAt = end ?? at(21);
  r.completed = done;
  return r;
}

void main() {
  test('report_totals', () {
    final r = TripReport(
      trip(m1: at(11), m2: at(14)),
      prayerDwell: dwell,
    );
    expect(r.total, const Duration(hours: 11));
    expect(r.stopped, const Duration(hours: 1));
    expect(r.driving, const Duration(hours: 10));
    expect(
      r.distanceMeters,
      trip().legs.fold<int>(0, (a, l) => a + l.distanceMeters),
    );
  });

  test('prayer_in_time_rule', () {
    List<bool?> run(DateTime a) => [
      for (final p in TripReport(trip(m1: a), prayerDwell: dwell).prayers)
        if (p.prayer == Prayer.dhuhr) p.inTime,
    ];
    expect(run(at(14, 30)), [true]); // 14:30 + 20 min <= 15:00
    expect(run(at(14, 45)), [false]);
    final text = TripReport(trip(m1: at(14, 30)), prayerDwell: dwell).asText();
    expect(text, contains('Reached in time'));
    expect(text, isNot(contains('prayed')));
    expect(text, isNot(contains('Prayed')));
  });

  test('prayer_uses_each_covered_window_end', () {
    final t = trip(m1: at(14, 30));
    final l = t.legs[0];
    // A combined stop: Dhuhr until 15:00, Asr until 18:00.
    final c = TripLeg(
      name: l.name,
      to: l.to,
      type: l.type,
      covers: [Prayer.dhuhr, Prayer.asr],
      coversUntil: [at(14, 40), at(18)],
      plannedStart: l.plannedStart,
      plannedArrival: l.plannedArrival,
      plannedDeparture: l.plannedDeparture,
      windowEnd: at(14, 40),
      points: l.points,
      distanceMeters: l.distanceMeters,
      actualArrival: at(14, 30),
    );
    t.legs[0] = c;
    final r = [
      for (final p in TripReport(t, prayerDwell: dwell).prayers)
        if (p.stopName == c.name) p,
    ];
    expect(
      [for (final p in r) (p.prayer, p.inTime)],
      [(Prayer.dhuhr, false), (Prayer.asr, true)],
    );
  });

  test('ended_early_unreached_prayer_is_not_late', () {
    final t = trip(m1: at(11), end: at(12), done: false);
    final r = TripReport(t, prayerDwell: dwell);
    expect(r.total, const Duration(hours: 2));
    expect(r.stopped, const Duration(minutes: 30)); // only m1 has both times
    final asr = r.prayers.firstWhere((p) => p.prayer == Prayer.asr);
    expect(asr.inTime, isNull);
    expect(r.asText(), contains('Not reached'));
  });

  test('report_crosses_midnight', () {
    const off = Duration(hours: 1);
    final t = trip(
      end: DateTime.utc(2026, 6, 1, 0, 10).add(const Duration(days: 1)),
    );
    final late = TripRecord(
      id: 'm',
      origin: home,
      destination: away,
      startedAt: DateTime.utc(2026, 6, 1, 21, 30),
      endedAt: DateTime.utc(2026, 6, 2, 0, 10),
      legs: t.legs,
      route: const [],
    );
    final text = TripReport(late, prayerDwell: dwell).asText(offset: off);
    expect(text, contains('22:30'));
    expect(text, contains('01:10'));
    expect(hhmm(late.endedAt!, offset: off), '01:10');
  });
}
