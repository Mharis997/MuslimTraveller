import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:planner/planner.dart';

import '../fakes.dart';

final t0 = DateTime.utc(2026, 6, 1, 10);

/// Hanafi defaults: no combining; prayer dwell 20, margin 15 min.
final fixtureSettings = defaultSettings(
  countryIso2: 'PK',
  madhab: Madhab2.hanafi,
);
const home = NamedPlace('Home', LatLng(0, 0));
const away = NamedPlace('Away', LatLng(0, 0.9));

PrayerWindow win(Prayer p, int endH, [int endM = 0]) => PrayerWindow(
  p,
  DateTime.utc(2026, 6, 1, 8),
  DateTime.utc(2026, 6, 1, endH, endM),
);

/// Stops along the equator at lng 0.1 (mosque, Dhuhr), 0.3 (tea), 0.5
/// (mosque, Asr); destination at 0.9. 60 km/h legs, 15 min dwell.
Planned fixturePlan() {
  Stop s(String id, StopType t, double lng, List<Prayer> c) => Stop(
    id: id,
    type: t,
    name: id,
    location: LatLng(0, lng),
    dwell: const Duration(minutes: 15),
    covers: c,
  );
  final stops = [
    s('m1', StopType.mosque, 0.1, [Prayer.dhuhr]),
    s('tea', StopType.tea, 0.3, []),
    s('m2', StopType.mosque, 0.5, [Prayer.asr]),
  ];
  final xs = [0.0, 0.1, 0.3, 0.5, 0.9];
  final legs = [
    for (var i = 0; i < 4; i++)
      Leg(
        [LatLng(0, xs[i]), LatLng(0, xs[i + 1])],
        Duration(
          seconds:
              (distanceMeters(LatLng(0, xs[i]), LatLng(0, xs[i + 1])) * 0.06)
                  .round(),
        ),
        distanceMeters(LatLng(0, xs[i]), LatLng(0, xs[i + 1])).round(),
      ),
  ];
  final route = RouteResult(legs);
  return Planned(
    stops: stops,
    route: route,
    timeline: Timeline(route, stops, t0),
    coverage: [
      PrayerCoverage(win(Prayer.fajr, 11), CoverageKind.alreadyPrayed),
      PrayerCoverage(win(Prayer.dhuhr, 15), CoverageKind.stop, stopIndex: 0),
      PrayerCoverage(win(Prayer.asr, 18), CoverageKind.stop, stopIndex: 2),
      PrayerCoverage(win(Prayer.maghrib, 20), CoverageKind.destination),
      PrayerCoverage(
        win(Prayer.isha, 23),
        CoverageKind.atRisk,
        reason: 'unreliable',
      ),
    ],
    notices: const [],
  );
}

/// Shafi'i (combining on). Departing 16:00 northwards, 60 km/h, ~4 h 10 min.
/// Maghrib (16:00-16:30) is too short for a stop, so the real planner
/// combines it into Isha (16:30-23:00) at mosque M, reached about 16:40:
/// jam' ta'khir, after Maghrib's own window has ended.
final takhirSettings = defaultSettings(
  countryIso2: 'PK',
  madhab: Madhab2.shafii,
);
final takhirStart = DateTime.utc(2026, 6, 1, 16);
LatLng _north(double f) => LatLng(24.86 + 2.25 * f, 67.01);
final takhirFrom = NamedPlace('A', _north(0)),
    takhirTo = NamedPlace('B', _north(1));

Future<Planned> takhirPlan() async {
  final places = FakePlaces()
    ..along['mosque'] = [
      PlaceCandidate(placeId: 'M', name: 'M', location: _north(0.16)),
    ];
  final windows = FixedWindowSource([
    PrayerWindow(Prayer.maghrib, takhirStart, DateTime.utc(2026, 6, 1, 16, 30)),
    PrayerWindow(
      Prayer.isha,
      DateTime.utc(2026, 6, 1, 16, 30),
      DateTime.utc(2026, 6, 1, 23),
    ),
  ]);
  final r =
      await TripPlanner(
        FakeRoutes(),
        places,
        windows,
        takhirSettings,
        now: () => takhirStart,
      ).plan(
        TripRequest(
          origin: takhirFrom.location,
          destination: takhirTo.location,
          departure: takhirStart,
        ),
      );
  return r as Planned;
}
