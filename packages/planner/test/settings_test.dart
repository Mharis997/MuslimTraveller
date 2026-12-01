import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:planner/planner.dart';
import 'package:test/test.dart';

void main() {
  test('methodForCountry presets', () {
    for (final c in ['PK', 'IN']) {
      final p = methodForCountry(c);
      expect(p.fajrAngle, 18);
      expect(p.ishaAngle, 18);
    }
    expect(methodForCountry('US').fajrAngle,
        adhan.CalculationMethodParameters.moonsightingCommittee().fajrAngle);
    expect(methodForCountry('SA').ishaInterval, 90);
    expect(methodForCountry('TR').fajrAngle,
        adhan.CalculationMethodParameters.turkiye().fajrAngle);
    expect(methodForCountry('ZZ').fajrAngle,
        adhan.CalculationMethodParameters.muslimWorldLeague().fajrAngle);
    expect(methodForCountry('ZZ').ishaAngle, 17);
  });

  test('methodForCountry maps to the preset identity', () {
    final m = {
      'PK': adhan.CalculationMethod.karachi,
      'IN': adhan.CalculationMethod.karachi,
      'US': adhan.CalculationMethod.moonsightingCommittee,
      'SA': adhan.CalculationMethod.ummAlQura,
      'TR': adhan.CalculationMethod.turkiye,
      'ZZ': adhan.CalculationMethod.muslimWorldLeague,
      ' pk ': adhan.CalculationMethod.karachi,
    };
    m.forEach(
        (c, method) => expect(methodForCountry(c).method, method, reason: c));
  });

  test('madhab and combine', () {
    final h = defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
    expect(h.combine, false);
    expect(h.params.madhab, adhan.Madhab.hanafi);
    for (final m in [Madhab2.shafii, Madhab2.maliki, Madhab2.hanbali]) {
      final s = defaultSettings(countryIso2: 'PK', madhab: m);
      expect(s.combine, true);
      expect(s.params.madhab, adhan.Madhab.shafi);
    }
  });

  test('default durations', () {
    final s = defaultSettings(countryIso2: 'US', madhab: Madhab2.shafii);
    expect(s.prayerDwell, const Duration(minutes: 20));
    expect(s.combinedDwell, const Duration(minutes: 25));
    expect(s.margin, const Duration(minutes: 15));
    expect(s.detourCap, const Duration(minutes: 15));
    expect(s.ishaDeadline, IshaDeadline.fajr);
  });

  test('polar resolution always; high-latitude rule only with lat/lng', () {
    final hi = defaultSettings(
        countryIso2: 'NO', madhab: Madhab2.shafii, lat: 59.9, lng: 10.7);
    expect(hi.params.highLatitudeRule,
        adhan.HighLatitudeRule.recommended(adhan.Coordinates(59.9, 10.7)));
    expect(
        hi.params.polarCircleResolution, adhan.PolarCircleResolution.aqrabYaum);
    final none = defaultSettings(countryIso2: 'NO', madhab: Madhab2.shafii);
    expect(none.params.highLatitudeRule,
        adhan.CalculationMethodParameters.muslimWorldLeague().highLatitudeRule);
    expect(none.params.polarCircleResolution,
        adhan.PolarCircleResolution.aqrabYaum);
  });

  test('calls do not share mutable params', () {
    final a = defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
    final b = defaultSettings(countryIso2: 'PK', madhab: Madhab2.shafii);
    expect(a.params.madhab, adhan.Madhab.hanafi);
    expect(b.params.madhab, adhan.Madhab.shafi);
  });
}
