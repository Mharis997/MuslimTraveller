import 'dart:math';

import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:planner/planner.dart';
import 'package:test/test.dart';

import 'fakes.dart';

DateTime h(int hour, [int min = 0, int day = 1]) =>
    DateTime.utc(2026, 6, day, hour, min);

/// A point on the equator [x] km east of (0, 0): 60 km of route = 1 hour.
LatLng km(double x) => LatLng(0, x * 180 / (pi * 6371));

final haris = [
  PrayerWindow(Prayer.dhuhr, h(12), h(15)),
  PrayerWindow(Prayer.asr, h(15), h(18)),
  PrayerWindow(Prayer.maghrib, h(18), h(19, 30)),
];

final hanafi = defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
final shafii = defaultSettings(countryIso2: 'PK', madhab: Madhab2.shafii);

Future<PlanResult> plan(
  List<PrayerWindow> windows, {
  required DateTime dep,
  required double driveKm,
  PlannerSettings? settings,
  FakePlaceSearch? places,
  List<Stop> userStops = const [],
  Set<Prayer> alreadyPrayed = const {},
  int maxIterations = 10,
  StraightRouteProvider? routes,
  DateTime? now,
}) =>
    TripPlanner(
      routes ?? StraightRouteProvider(),
      places ?? FakePlaceSearch(everywhere: {'mosque'}),
      FixedWindowSource(windows),
      settings ?? hanafi,
      now: () => now ?? h(0), // default: before every departure, no clamping
      maxIterations: maxIterations,
    ).plan(TripRequest(
      origin: km(0),
      destination: km(driveKm),
      departure: dep,
      userStops: userStops,
      alreadyPrayed: alreadyPrayed,
    ));

PrayerCoverage cov(Planned p, Prayer prayer) =>
    p.coverage.singleWhere((c) => c.window.prayer == prayer);

Matcher between(DateTime a, DateTime b) => predicate<DateTime>(
    (t) => !t.isBefore(a) && !t.isAfter(b), 'between $a and $b');

void main() {
  test('haris_example_hanafi', () async {
    final r = await plan(haris, dep: h(11), driveKm: 440) as Planned;
    expect(r.stops.map((s) => s.type), [StopType.mosque, StopType.mosque]);
    expect(r.stops[0].covers, [Prayer.dhuhr]);
    expect(r.timeline.arrivalAt(0), between(h(12), h(14, 25)));
    expect(r.stops[1].covers, [Prayer.asr]);
    expect(r.timeline.arrivalAt(1), between(h(15), h(17, 25)));
    expect(cov(r, Prayer.dhuhr).kind, CoverageKind.stop);
    expect(cov(r, Prayer.asr).kind, CoverageKind.stop);
    expect(cov(r, Prayer.maghrib).kind, CoverageKind.destination);
    expect(r.timeline.arrival, h(19));
  });

  test('haris_example_combined', () async {
    final r = await plan(haris, dep: h(11), driveKm: 440, settings: shafii)
        as Planned;
    final s = r.stops.single;
    expect(s.type, StopType.mosque);
    expect(s.covers, [Prayer.dhuhr, Prayer.asr]);
    expect(s.dwell, const Duration(minutes: 25));
    expect(r.timeline.arrivalAt(0), between(h(12), h(14, 35)));
    expect(cov(r, Prayer.dhuhr).stopIndex, 0);
    expect(cov(r, Prayer.asr).stopIndex, 0);
    expect(cov(r, Prayer.maghrib).kind, CoverageKind.destination);
  });

  test('late_arrival_adds_maghrib_stop', () async {
    // Dhuhr and Asr stops push arrival to 19:20; 19:20 + 15 min > 19:30.
    final r = await plan(haris, dep: h(11), driveKm: 460) as Planned;
    expect(r.stops, hasLength(3));
    final m = cov(r, Prayer.maghrib);
    expect(m.kind, CoverageKind.stop);
    expect(r.stops[m.stopIndex!].covers, [Prayer.maghrib]);
    expect(r.timeline.arrivalAt(m.stopIndex!), between(h(18), h(19, 10)));
  });

  test('no_risk_returns_NoPrayerAtRisk', () async {
    expect(await plan(haris, dep: h(13), driveKm: 90), isA<NoPrayerAtRisk>());
  });

  test('already_prayed_skips_current', () async {
    final r = await plan(haris,
        dep: h(12, 30),
        driveKm: 149,
        alreadyPrayed: {Prayer.dhuhr},
        now: h(12, 30));
    expect(r, isA<NoPrayerAtRisk>());
    // Control: without the checkbox, 14:59 + margin misses Dhuhr.
    expect(await plan(haris, dep: h(12, 30), driveKm: 149), isA<Planned>());
  });

  test('user_tea_stop_reused', () async {
    final routes = StraightRouteProvider();
    final tea = Stop(
        id: 'tea',
        type: StopType.tea,
        name: 'Chai',
        location: km(120), // reached at 13:00
        dwell: const Duration(minutes: 15),
        userAdded: true);
    final mosque =
        PlaceCandidate(placeId: 'm1', name: 'Masjid', location: km(120.3));
    final r = await plan(haris,
        dep: h(11),
        driveKm: 300,
        userStops: [tea],
        routes: routes,
        places: FakePlaceSearch(mosques: [mosque])) as Planned;
    final s = r.stops.single;
    expect(s.id, 'tea');
    expect(s.type, StopType.tea);
    expect(s.covers, [Prayer.dhuhr]);
    expect(s.dwell, const Duration(minutes: 35));
    expect(cov(r, Prayer.dhuhr).stopIndex, 0);
    expect(routes.calls, 1); // extending a stop only re-times
  });

  test('user_mosque_trusted_without_near', () async {
    // R15: Google may type a mosque only as place_of_worship.
    final chosen = Stop(
        id: 'mine',
        type: StopType.mosque,
        name: 'My masjid',
        location: km(120), // reached at 13:00; near() finds nothing here
        dwell: const Duration(minutes: 20),
        userAdded: true);
    final r = await plan([PrayerWindow(Prayer.dhuhr, h(12), h(15))],
        dep: h(11),
        driveKm: 300,
        userStops: [chosen],
        // A planner mosque near the 12:10 target, 50 km from the user's.
        places: FakePlaceSearch(mosques: [
          PlaceCandidate(placeId: 'm1', name: 'Masjid', location: km(70))
        ])) as Planned;
    final s = r.stops.single;
    expect(s.id, 'mine');
    expect(s.covers, [Prayer.dhuhr]);
    expect(cov(r, Prayer.dhuhr).stopIndex, 0);
  });

  test('no_mosque_falls_back_to_gas_station', () async {
    final r = await plan([PrayerWindow(Prayer.asr, h(15), h(18))],
        dep: h(14),
        driveKm: 300,
        places: FakePlaceSearch(everywhere: {'gas station'})) as Planned;
    final s = r.stops.single;
    expect(s.type, StopType.prayerStop);
    expect(s.covers, [Prayer.asr]);
    expect(cov(r, Prayer.asr).kind, CoverageKind.stop);
    expect(r.notices, contains(contains('No mosque on route for Asr')));
  });

  test('nothing_found_is_atRisk', () async {
    final r = await plan([PrayerWindow(Prayer.asr, h(15), h(18))],
        dep: h(14), driveKm: 300, places: FakePlaceSearch());
    expect(r, isA<Planned>());
    final p = r as Planned;
    expect(p.stops, isEmpty);
    expect(cov(p, Prayer.asr).kind, CoverageKind.atRisk);
    expect(cov(p, Prayer.asr).reason, isNotNull);
  });

  test('night_drive_crosses_fajr', () async {
    final r = await plan([
      PrayerWindow(Prayer.isha, h(20), h(4, 30, 2)),
      PrayerWindow(Prayer.fajr, h(4, 30, 2), h(6, 0, 2)),
    ], dep: h(22), driveKm: 540) as Planned;
    final isha = cov(r, Prayer.isha), fajr = cov(r, Prayer.fajr);
    expect(isha.kind, CoverageKind.stop);
    expect(fajr.kind, CoverageKind.stop);
    expect(r.timeline.arrivalAt(isha.stopIndex!), between(h(22), h(4, 10, 2)));
    expect(r.timeline.arrivalAt(fajr.stopIndex!),
        between(h(4, 30, 2), h(5, 40, 2)));
  });

  test('multi_day_two_dhuhrs', () async {
    final r = await TripPlanner(
      StraightRouteProvider(),
      FakePlaceSearch(everywhere: {'mosque'}),
      AdhanWindowSource(hanafi.params),
      hanafi,
      now: () => h(0), // the wall clock would clamp the June departure
    ).plan(TripRequest(origin: km(0), destination: km(1800), departure: h(7)))
        as Planned;
    final dhuhrs =
        r.coverage.where((c) => c.window.prayer == Prayer.dhuhr).toList();
    expect(dhuhrs, hasLength(2));
    expect(dhuhrs[1].window.start.difference(dhuhrs[0].window.start).inHours,
        greaterThan(20));
    for (final d in dhuhrs) {
      expect(d.kind, isIn([CoverageKind.stop, CoverageKind.destination]));
    }
  });

  test('iteration_cap_marks_atRisk', () async {
    final r = await plan(haris, dep: h(11), driveKm: 440, maxIterations: 1)
        as Planned;
    expect(r.stops, hasLength(1));
    expect(cov(r, Prayer.dhuhr).kind, CoverageKind.stop);
    expect(cov(r, Prayer.asr).kind, CoverageKind.atRisk);
    expect(cov(r, Prayer.asr).reason, startsWith('Planning limit reached'));
  });

  test('late_combine_dhuhr_asr', () async {
    // 14:50 leaves no room for a Dhuhr stop; pray both in Asr time.
    final r = await plan(haris, dep: h(14, 50), driveKm: 200, settings: shafii)
        as Planned;
    final st = r.stops.single;
    expect(st.covers, [Prayer.dhuhr, Prayer.asr]);
    expect(st.dwell, const Duration(minutes: 25));
    expect(r.timeline.arrivalAt(0), between(h(15), h(17, 20)));
    expect(r.coverage.map((c) => c.kind), isNot(contains(CoverageKind.atRisk)));
  });

  test('late_combine_dhuhr_asr_hanafi_control', () async {
    final r = await plan(haris, dep: h(14, 50), driveKm: 200) as Planned;
    expect(cov(r, Prayer.dhuhr).kind, CoverageKind.atRisk);
    expect(r.stops.single.covers, [Prayer.asr]);
  });

  test('late_combine_only_mosque_in_asr', () async {
    // The only mosque is reached at 15:10, after Dhuhr's last usable minute.
    final r = await plan(haris,
        dep: h(13),
        driveKm: 300,
        settings: shafii,
        places: FakePlaceSearch(mosques: [
          PlaceCandidate(placeId: 'm', name: 'Masjid', location: km(130))
        ])) as Planned;
    expect(r.stops.single.covers, [Prayer.dhuhr, Prayer.asr]);
    expect(r.coverage.map((c) => c.kind), isNot(contains(CoverageKind.atRisk)));
  });

  test('late_combine_maghrib_isha', () async {
    final r = await plan([
      PrayerWindow(Prayer.maghrib, h(18), h(19, 30)),
      PrayerWindow(Prayer.isha, h(19, 30), h(4, 30, 2)),
    ], dep: h(19, 5), driveKm: 180, settings: shafii) as Planned;
    final st = r.stops.single;
    expect(st.covers, [Prayer.maghrib, Prayer.isha]);
    expect(st.dwell, const Duration(minutes: 25));
    expect(r.timeline.arrivalAt(0), between(h(19, 30), h(4, 30, 2)));
    expect(r.coverage.map((c) => c.kind), isNot(contains(CoverageKind.atRisk)));
  });

  test('early_combine_maghrib_isha', () async {
    final r = await plan([
      PrayerWindow(Prayer.maghrib, h(18), h(19, 30)),
      PrayerWindow(Prayer.isha, h(19, 30), h(23, 30)),
    ], dep: h(17), driveKm: 380, settings: shafii) as Planned;
    final st = r.stops.single;
    expect(st.covers, [Prayer.maghrib, Prayer.isha]);
    expect(st.dwell, const Duration(minutes: 25));
    expect(r.timeline.arrivalAt(0), between(h(18), h(19, 5)));
    expect(cov(r, Prayer.isha).stopIndex, 0);
  });

  test('already_prayed_combined_pair_skips_later', () async {
    final r = await plan(haris,
        dep: h(13),
        driveKm: 180,
        settings: shafii,
        alreadyPrayed: {Prayer.dhuhr, Prayer.asr},
        now: h(13));
    expect(r, isA<NoPrayerAtRisk>());
    // Arriving 18:10 puts Asr out of reach of the destination: only R15 skips it.
    final late = await plan(haris,
        dep: h(13),
        driveKm: 310,
        settings: shafii,
        alreadyPrayed: {Prayer.dhuhr, Prayer.asr},
        now: h(13));
    expect(late, isA<NoPrayerAtRisk>());
    // Hanafi doesn't combine, so Asr can't have been prayed at 13:00.
    final hanafiLate = await plan(haris,
        dep: h(13),
        driveKm: 310,
        alreadyPrayed: {Prayer.dhuhr, Prayer.asr},
        now: h(13));
    expect(hanafiLate, isA<Planned>());
  });

  test('late_combine_falls_back_to_solo_stop', () async {
    // The 40-min tea break at 17:22 has 23 min of Asr time before the
    // margin (17:45): enough for Asr alone (20), not for the pair (25), and
    // extending the stop doesn't add Asr time.
    final tea = Stop(
        id: 'tea',
        type: StopType.tea,
        name: 'Chai',
        location: km(152),
        dwell: const Duration(minutes: 40),
        userAdded: true);
    for (final st in [shafii, hanafi]) {
      final r = await plan(haris,
          dep: h(14, 50),
          driveKm: 200, // arrive 18:10: Maghrib at the destination
          settings: st,
          userStops: [tea],
          places: FakePlaceSearch(mosques: [
            PlaceCandidate(placeId: 'm', name: 'Masjid', location: km(152.3))
          ])) as Planned;
      expect(cov(r, Prayer.asr).kind, CoverageKind.stop,
          reason: '${st.madhab}');
      expect(cov(r, Prayer.asr).stopIndex, 0);
      expect(r.stops.single.covers, [Prayer.asr]);
      expect(cov(r, Prayer.dhuhr).kind, CoverageKind.atRisk);
    }
  });

  test('stop_pushed_out_is_atRisk_not_restacked', () async {
    // Real traffic makes the first leg 3 h slower than the timeline estimate.
    final r =
        await plan(haris, dep: h(11), driveKm: 440, routes: _SlowFirstLeg())
            as Planned;
    expect(cov(r, Prayer.dhuhr).kind, CoverageKind.atRisk);
    // I4: covers follows coverage, so the pushed-out stop no longer claims
    // Dhuhr; and it wasn't restacked: it is the only stop covering nothing.
    expect(r.stops.where((s) => s.covers.contains(Prayer.dhuhr)), isEmpty);
    expect(r.stops.where((s) => s.covers.isEmpty), hasLength(1));
  });

  test('stale_already_prayed_is_ignored', () async {
    // p6: Dhuhr ticked at 13:00 on day 1 says nothing about day 2's Dhuhr.
    final ws = [
      for (final d in [1, 2]) ...[
        PrayerWindow(Prayer.dhuhr, h(12, 0, d), h(15, 0, d)),
        PrayerWindow(Prayer.asr, h(15, 0, d), h(18, 0, d)),
      ]
    ];
    final r = await plan(ws,
        dep: h(12, 30, 2),
        driveKm: 149,
        alreadyPrayed: {Prayer.dhuhr},
        now: h(13));
    expect(r, isA<Planned>());
    expect(cov(r as Planned, Prayer.dhuhr).kind,
        isIn([CoverageKind.stop, CoverageKind.atRisk]));
  });

  test('past_departure_clamp_with_already_prayed', () async {
    // Departure 09:00 is clamped to now; Dhuhr is open at 12:30, not at 11:30.
    final open = await plan(haris,
        dep: h(9), driveKm: 200, alreadyPrayed: {Prayer.dhuhr}, now: h(12, 30));
    expect(open, isA<NoPrayerAtRisk>());
    final notYet = await plan(haris,
        dep: h(9), driveKm: 200, alreadyPrayed: {Prayer.dhuhr}, now: h(11, 30));
    expect(cov(notYet as Planned, Prayer.dhuhr).kind, CoverageKind.stop);
  });

  test('combined_span_needs_combine_setting', () async {
    // p1: Hanafi; a stop pre-marked for Dhuhr and Asr, reached at 16:00.
    final pre = Stop(
        id: 'm',
        type: StopType.mosque,
        name: 'Masjid (swapped)',
        location: km(300),
        dwell: const Duration(minutes: 25),
        covers: [Prayer.dhuhr, Prayer.asr]);
    final r = await plan(haris,
        dep: h(11),
        driveKm: 400,
        userStops: [pre],
        places: FakePlaceSearch()) as Planned;
    expect(cov(r, Prayer.dhuhr).kind, CoverageKind.atRisk);
    expect(cov(r, Prayer.asr).kind, CoverageKind.stop);
  });

  test('long_lunch_hosts_dhuhr', () async {
    // p4: a 110-min lunch at 13:00 next to a mosque; Dhuhr ends at 15:00.
    final lunch = Stop(
        id: 'lunch',
        type: StopType.tea,
        name: 'Lunch',
        location: km(120),
        dwell: const Duration(minutes: 110),
        userAdded: true);
    final r = await plan(haris,
        dep: h(11),
        driveKm: 200,
        userStops: [lunch],
        places: FakePlaceSearch(mosques: [
          PlaceCandidate(placeId: 'm', name: 'Masjid', location: km(120.2))
        ])) as Planned;
    expect(cov(r, Prayer.dhuhr).kind, CoverageKind.stop);
    expect(cov(r, Prayer.dhuhr).stopIndex, 0);
    final s = r.stops.single;
    expect(s.covers, [Prayer.dhuhr]);
    expect(s.dwell, const Duration(minutes: 110)); // already long enough
  });

  test('overnight_hotel_hosts_maghrib_and_isha', () async {
    // p4: arrive 17:00, sleep 13 h next to a mosque.
    final hotel = Stop(
        id: 'hotel',
        type: StopType.tea,
        name: 'Hotel',
        location: km(360),
        dwell: const Duration(hours: 13),
        userAdded: true);
    final r = await plan(
        [
          PrayerWindow(Prayer.maghrib, h(18), h(19, 30)),
          PrayerWindow(Prayer.isha, h(19, 30), h(4, 30, 2)),
        ],
        dep: h(11),
        driveKm: 600,
        userStops: [hotel]) as Planned;
    expect(cov(r, Prayer.maghrib).stopIndex, 0);
    expect(cov(r, Prayer.isha).stopIndex, 0);
    final s = r.stops.single;
    expect(s.id, 'hotel');
    expect(s.covers, [Prayer.maghrib, Prayer.isha]);
    expect(s.dwell, const Duration(hours: 13));
  });

  test('adhan_factory_uses_settings_isha_deadline', () async {
    const karachi = LatLng(24.86, 67.01);
    final params = adhan.CalculationMethodParameters.karachi();
    final settings = PlannerSettings(
        params: params,
        madhab: Madhab2.hanafi,
        combine: false,
        ishaDeadline: IshaDeadline.midnight);
    final mid = adhan.SunnahTimes(adhan.PrayerTimes(
            date: DateTime.utc(2026, 3, 10),
            coordinates: adhan.Coordinates(karachi.lat, karachi.lng),
            calculationParameters: params))
        .middleOfTheNight
        .toUtc();
    // A 3-hour drive across midnight: Isha must end there, not at Fajr.
    final r = await TripPlanner.adhan(
      StraightRouteProvider(),
      FakePlaceSearch(everywhere: {'mosque'}),
      settings,
      now: () => DateTime.utc(2026),
    ).plan(TripRequest(
        origin: karachi,
        destination: LatLng(karachi.lat, karachi.lng + 1.8),
        departure: mid.subtract(const Duration(hours: 1)))) as Planned;
    final isha = cov(r, Prayer.isha);
    expect(isha.window.end.difference(mid).inMinutes.abs(), lessThan(5));
  });

  test('polar_trips_report_unreliable_times', () async {
    // p7: Tromsø -> Narvik in January (polar night) and July (midnight sun).
    const tromso = LatLng(69.65, 18.96), narvik = LatLng(68.44, 17.43);
    const reason = 'Prayer times are unreliable at this latitude';
    final s = defaultSettings(
        countryIso2: 'NO',
        madhab: Madhab2.shafii,
        lat: tromso.lat,
        lng: tromso.lng);
    var flagged = 0;
    for (final month in [1, 7]) {
      for (var hour = 0; hour < 24; hour += 3) {
        final dep = DateTime.utc(2026, month, 15, hour);
        final r = await TripPlanner.adhan(
            StraightRouteProvider(), FakePlaceSearch(), s,
            now: () =>
                DateTime.utc(2026)).plan(
            TripRequest(origin: tromso, destination: narvik, departure: dep));
        final tl = Timeline(
            await StraightRouteProvider().route(tromso, narvik, [], dep),
            const [],
            dep);
        if (windowsAlongChecked(tl, AdhanWindowSource(s.params)).unreliable ==
            null) {
          continue;
        }
        flagged++;
        expect(r, isA<Planned>(), reason: '$dep');
        expect((r as Planned).coverage.map((c) => c.reason), contains(reason),
            reason: '$dep');
      }
    }
    expect(flagged, greaterThan(0));
    // p7's example: every day looks ordered, but polar-resolved times jump
    // between places and coarse sampling saw no window at all.
    for (final m in Madhab2.values) {
      const a = LatLng(69.78, 20.80), b = LatLng(70.35, 26.10);
      final r = await TripPlanner.adhan(
          StraightRouteProvider(),
          FakePlaceSearch(),
          defaultSettings(countryIso2: 'NO', madhab: m, lat: a.lat, lng: a.lng),
          now: () =>
              DateTime.utc(2026)).plan(TripRequest(
          origin: a,
          destination: b,
          departure: DateTime.utc(2026, 6, 22, 23, 54)));
      expect((r as Planned).coverage.map((c) => c.reason), contains(reason));
    }
  });
}

class _SlowFirstLeg extends StraightRouteProvider {
  @override
  Future<RouteResult> route(LatLng origin, LatLng destination, List<LatLng> via,
      DateTime departureUtc) async {
    final r = await super.route(origin, destination, via, departureUtc);
    if (via.isEmpty) return r;
    final l = r.legs.first;
    return RouteResult([
      Leg(l.points, l.duration + const Duration(hours: 3), l.distanceMeters),
      ...r.legs.skip(1),
    ]);
  }
}
