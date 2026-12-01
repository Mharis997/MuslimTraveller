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
}
