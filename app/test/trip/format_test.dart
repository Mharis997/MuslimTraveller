import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/trip/format.dart';
import 'package:planner/planner.dart';

void main() {
  test('hhmm_uses_offset', () {
    expect(
      hhmm(DateTime.utc(2026, 6, 1, 11, 5), offset: const Duration(hours: 5)),
      '16:05',
    );
  });

  test('coverage_labels', () {
    final w = PrayerWindow(
      Prayer.asr,
      DateTime.utc(2026, 6, 1, 9),
      DateTime.utc(2026, 6, 1, 10),
    );
    const stops = [
      Stop(
        id: 'm',
        type: StopType.mosque,
        name: 'Masjid Noor',
        location: LatLng(0, 0),
        dwell: Duration(minutes: 20),
      ),
    ];
    String label(CoverageKind k, {int? i, String? reason}) => coverageLabel(
      PrayerCoverage(w, k, stopIndex: i, reason: reason),
      stops,
    );
    expect(label(CoverageKind.stop, i: 0), 'At Masjid Noor');
    expect(label(CoverageKind.destination), 'At destination');
    expect(label(CoverageKind.alreadyPrayed), 'Already prayed');
    expect(
      label(CoverageKind.atRisk, reason: 'No mosque on route for Asr'),
      'At risk: No mosque on route for Asr',
    );
  });
}
