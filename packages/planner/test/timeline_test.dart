import 'package:planner/planner.dart';
import 'package:test/test.dart';

void main() {
  const a = LatLng(0, 0), b = LatLng(0, 0.1), c = LatLng(0, 0.2);
  final dep = DateTime.utc(2026, 6, 1, 11);
  const leg2Mid = LatLng(0, 0.15);
  final route = RouteResult([
    Leg([a, const LatLng(0, 0.05), b], const Duration(minutes: 60), 11000),
    Leg([b, leg2Mid, c], const Duration(minutes: 60), 11000),
  ]);
  final stop = Stop(
      id: 'b',
      type: StopType.mosque,
      name: 'B',
      location: b,
      dwell: const Duration(minutes: 20));
  final t = Timeline(route, [stop], dep);

  test('stop times', () {
    expect(t.arrivalAt(0), DateTime.utc(2026, 6, 1, 12));
    expect(t.departureFrom(0), DateTime.utc(2026, 6, 1, 12, 20));
    expect(t.arrival, DateTime.utc(2026, 6, 1, 13, 20));
  });

  test('positionAt', () {
    expect(t.positionAt(DateTime.utc(2026, 6, 1, 12, 10)).lat, b.lat);
    expect(t.positionAt(DateTime.utc(2026, 6, 1, 12, 10)).lng, b.lng);
    final p = t.positionAt(DateTime.utc(2026, 6, 1, 11, 30));
    expect(distanceMeters(p, const LatLng(0, 0.05)), lessThan(1));
    final q = t.positionAt(DateTime.utc(2026, 6, 1, 10));
    expect(distanceMeters(q, a), 0);
  });

  test('timeAtNearest', () {
    final x = t.timeAtNearest(const LatLng(0, 0.175));
    expect(x.difference(DateTime.utc(2026, 6, 1, 13, 5)).inSeconds.abs(),
        lessThan(60));
  });
}
