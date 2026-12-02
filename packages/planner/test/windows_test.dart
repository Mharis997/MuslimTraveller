import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:planner/planner.dart';
import 'package:test/test.dart';

Timeline line(LatLng a, LatLng b, DateTime dep, Duration d) => Timeline(
    RouteResult([
      Leg([a, b], d, 1000)
    ]),
    const [],
    dep);

void expectSane(List<PrayerWindow> ws) {
  for (var i = 0; i < ws.length; i++) {
    expect(ws[i].start.isBefore(ws[i].end), isTrue, reason: '${ws[i]}');
    expect(ws[i].start.isUtc && ws[i].end.isUtc, isTrue);
    if (i > 0) {
      expect(ws[i].start.isBefore(ws[i - 1].end), isFalse, reason: 'overlap');
    }
  }
}

void main() {
  test('fixed_source_merges_samples', () {
    DateTime h(int hh, [int m = 0]) => DateTime.utc(2026, 6, 21, hh, m);
    final src = FixedWindowSource([
      PrayerWindow(Prayer.dhuhr, h(12), h(15)),
      PrayerWindow(Prayer.asr, h(15), h(18)),
      PrayerWindow(Prayer.maghrib, h(18), h(19, 30)),
    ]);
    final tl = line(const LatLng(0, 0), const LatLng(0, 1), h(11),
        const Duration(hours: 8));
    final ws = windowsAlong(tl, src);
    expect(ws.map((w) => w.prayer), [Prayer.dhuhr, Prayer.asr, Prayer.maghrib]);
    expect([
      for (final w in ws) (w.start, w.end)
    ], [
      (h(12), h(15)),
      (h(15), h(18)),
      (h(18), h(19, 30)),
    ]);
  });

  test('multi_day_trip_has_two_dhuhrs', () {
    final dep = DateTime.utc(2026, 3, 10, 5);
    final tl = line(const LatLng(24.86, 67.01), const LatLng(24.86, 67.02), dep,
        const Duration(hours: 30));
    final src = AdhanWindowSource(adhan.CalculationMethodParameters.karachi());
    final d =
        windowsAlong(tl, src).where((w) => w.prayer == Prayer.dhuhr).toList();
    expect(d.length, 2);
    final gap = d[1].start.difference(d[0].start).inMinutes;
    expect((gap - 1440).abs(), lessThan(10));
  });

  test('high_latitude_summer_is_sane', () {
    const c = LatLng(59.91, 10.75);
    final params = adhan.CalculationMethodParameters.muslimWorldLeague();
    params.highLatitudeRule =
        adhan.HighLatitudeRule.recommended(adhan.Coordinates(c.lat, c.lng));
    final tl = line(c, c, DateTime.utc(2026, 6, 21), const Duration(hours: 24));
    final ws = windowsAlong(tl, AdhanWindowSource(params));
    expectSane(ws);
    expect(ws.map((w) => w.prayer), containsAll([Prayer.isha, Prayer.fajr]));
  });

  test('polar_day_resolves', () {
    const c = LatLng(69.65, 18.96);
    final params = adhan.CalculationMethodParameters.muslimWorldLeague();
    params.polarCircleResolution = adhan.PolarCircleResolution.aqrabYaum;
    final tl = line(c, c, DateTime.utc(2026, 6, 21), const Duration(hours: 24));
    final ws = windowsAlong(tl, AdhanWindowSource(params));
    expectSane(ws);
    expect(ws.map((w) => w.prayer).toSet(), Prayer.values.toSet());
    for (final p in Prayer.values) {
      expect(ws.where((w) => w.prayer == p).length, 1, reason: '$p');
    }
    for (var i = 0; i + 1 < ws.length; i++) {
      if (ws[i].prayer == Prayer.isha) {
        expect(ws[i].end.isAfter(ws[i + 1].start), isFalse);
      }
    }
    // Check the source directly: windowsAlong's own cut-back would hide a
    // too-long Isha.
    final co = adhan.Coordinates(c.lat, c.lng);
    final day = adhan.PrayerTimes(
        date: DateTime.utc(2026, 6, 21),
        coordinates: co,
        calculationParameters: params);
    final nextFajr = adhan.PrayerTimes(
            date: DateTime.utc(2026, 6, 22),
            coordinates: co,
            calculationParameters: params)
        .fajr
        .toUtc();
    final isha = day.isha.toUtc();
    final w = AdhanWindowSource(params).windowAt(c, isha)!;
    expect(w.prayer, Prayer.isha);
    final cap = [nextFajr, isha.add(const Duration(minutes: 1))]
        .reduce((a, b) => a.isAfter(b) ? a : b);
    expect(w.end.isAfter(cap), isFalse);
  });

  test('westward_drive_shifts_maghrib', () {
    const a = LatLng(40, 0), b = LatLng(40, -15);
    final src = AdhanWindowSource(
        adhan.CalculationMethodParameters.muslimWorldLeague());
    final dep = DateTime.utc(2026, 3, 10, 14);
    final here = windowsAlong(line(a, a, dep, const Duration(hours: 6)), src)
        .firstWhere((w) => w.prayer == Prayer.maghrib);
    final moving = windowsAlong(line(a, b, dep, const Duration(hours: 6)), src)
        .firstWhere((w) => w.prayer == Prayer.maghrib);
    expect(moving.start.isAfter(here.start), isTrue);
  });

  test('midnight_option_respected', () {
    const c = LatLng(24.86, 67.01);
    final params = adhan.CalculationMethodParameters.karachi();
    final src = AdhanWindowSource(params, ishaDeadline: IshaDeadline.midnight);
    final day = DateTime.utc(2026, 3, 10);
    final pt = adhan.PrayerTimes(
        date: day,
        coordinates: adhan.Coordinates(c.lat, c.lng),
        calculationParameters: params);
    final mid = adhan.SunnahTimes(pt).middleOfTheNight.toUtc();
    expect(mid.isAfter(pt.isha), isTrue);
    final w = src.windowAt(c, pt.isha.add(const Duration(minutes: 1)))!;
    expect(w.prayer, Prayer.isha);
    expect(w.end, mid);
  });

  test('midnight_before_isha_falls_back_to_fajr', () {
    const c = LatLng(47.37, 8.54);
    final params = adhan.CalculationMethodParameters.muslimWorldLeague();
    params.highLatitudeRule =
        adhan.HighLatitudeRule.recommended(adhan.Coordinates(c.lat, c.lng));
    final src = AdhanWindowSource(params, ishaDeadline: IshaDeadline.midnight);
    final co = adhan.Coordinates(c.lat, c.lng);
    final pt = adhan.PrayerTimes(
        date: DateTime.utc(2026, 6, 21),
        coordinates: co,
        calculationParameters: params);
    final nextFajr = adhan.PrayerTimes(
            date: DateTime.utc(2026, 6, 22),
            coordinates: co,
            calculationParameters: params)
        .fajr
        .toUtc();
    expect(adhan.SunnahTimes(pt).middleOfTheNight.isAfter(pt.isha), isFalse);
    final w = src.windowAt(c, pt.isha.add(const Duration(minutes: 1)))!;
    expect(w.prayer, Prayer.isha);
    expect(w.end, nextFajr);
  });

  test('drift_does_not_split_window', () {
    final src = AdhanWindowSource(
        adhan.CalculationMethodParameters.muslimWorldLeague());
    final tl = line(const LatLng(40, 0), const LatLng(40, -12),
        DateTime.utc(2026, 12, 20, 17), const Duration(hours: 12));
    final ws = windowsAlong(tl, src);
    expectSane(ws);
    expect(ws.where((w) => w.prayer == Prayer.isha).length, 1);
  });

  test('unreliable_days_are_flagged', () {
    final polar = adhan.CalculationMethodParameters.muslimWorldLeague()
      ..polarCircleResolution = adhan.PolarCircleResolution.aqrabYaum;
    const tromso = LatLng(69.65, 18.96);
    final t = DateTime.utc(2026, 6, 21, 12);
    final w = AdhanWindowSource(polar).unreliableAt(tromso, t);
    expect(w, isNotNull);
    expect(
        AdhanWindowSource(adhan.CalculationMethodParameters.karachi())
            .unreliableAt(const LatLng(24.86, 67.01), t),
        isNull);
    expect(FixedWindowSource([w!]).unreliableAt(tromso, t), isNull);
    final r = windowsAlongChecked(
        line(tromso, tromso, t, const Duration(hours: 4)),
        AdhanWindowSource(polar));
    expect(r.unreliable, isNotNull);
  });
}
