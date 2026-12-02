import 'package:planner/planner.dart';
import 'package:test/test.dart';

import 'planner_test.dart' show plan, h, km, haris;
import 'fakes.dart';

final tea = Stop(
    id: 'tea',
    name: 'Tea break',
    type: StopType.tea,
    location: km(20),
    dwell: const Duration(minutes: 45),
    userAdded: true);

void main() {
  test('tea_break_pushes_maghrib_notice', () async {
    final a = await plan(haris, dep: h(11), driveKm: 440) as Planned;
    final b = await plan(haris, dep: h(11), driveKm: 440, userStops: [tea])
        as Planned;
    expect(diffNotices(a, b), contains(matches(RegExp(r'Tea.*Maghrib'))));
  });

  test('removed_stop_notice', () async {
    final a = await plan(haris, dep: h(11), driveKm: 440, userStops: [tea])
        as Planned;
    final b = await plan(haris, dep: h(11), driveKm: 440) as Planned;
    expect(diffNotices(a, b), contains(contains('Removed stop Tea break')));
  });

  test('at_risk_notice', () async {
    final a = await plan(haris, dep: h(11), driveKm: 440) as Planned;
    final b =
        await plan(haris, dep: h(11), driveKm: 440, places: FakePlaceSearch())
            as Planned;
    expect(diffNotices(a, b), contains(startsWith('Dhuhr is now at risk: ')));
  });

  test('no_before_no_notices', () async {
    final a = await plan(haris, dep: h(11), driveKm: 440);
    expect(diffNotices(null, a), isEmpty);
  });

  // Maghrib alone, 18:00-19:30: a 60-min drive at 18:00 arrives in time.
  final masjid = FakePlaceSearch(mosques: [
    PlaceCandidate(placeId: 'm', name: 'Masjid Y', location: km(10))
  ]);
  Future<PlanResult> evening(List<Stop> stops) =>
      plan(haris, dep: h(18), driveKm: 60, userStops: stops, places: masjid);

  test('from_no_prayer_at_risk_tea_pushes_maghrib', () async {
    final a = await evening([]);
    expect(a, isA<NoPrayerAtRisk>());
    final b = await evening([tea]);
    expect(diffNotices(a, b),
        contains(matches(RegExp(r'Tea.*Maghrib.*Masjid Y'))));
  });

  test('to_no_prayer_at_risk_keeps_user_stops', () async {
    final a = await evening([tea]) as Planned;
    final short = Stop(
        id: 'tea',
        name: 'Tea break',
        type: StopType.tea,
        location: km(20),
        dwell: const Duration(minutes: 10),
        userAdded: true);
    final b = await evening([short]);
    expect(b, isA<NoPrayerAtRisk>());
    final n = diffNotices(a, b);
    expect(n, contains('Removed stop Masjid Y (no longer needed)'));
    expect(n, isNot(contains(contains('Tea break'))));
  });
}
