import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' show Position;
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/main.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:muslim_traveller/strings.dart';
import 'package:muslim_traveller/trip/report_screen.dart';
import 'package:muslim_traveller/trip/arrived_screen.dart';
import 'package:muslim_traveller/trip/format.dart';
import 'package:muslim_traveller/trip/route_map.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_screen.dart';
import 'package:muslim_traveller/trip/trip_session.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';
import 'trip_fixtures.dart';

/// Answers every plan() with [answer]; records the requests.
class FakePlanner implements TripPlanner {
  FakePlanner(this.answer);
  PlanResult Function() answer;
  final requests = <TripRequest>[];

  /// When set, plan() waits for it.
  Completer<void>? gate;

  @override
  Future<PlanResult> plan(TripRequest req) async {
    requests.add(req);
    await gate?.future;
    return answer();
  }

  @override
  PlannerSettings get settings => fixtureSettings;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late DateTime clock;
  late TripStore store;
  late TripRecord trip;
  late TripSession s;
  late StreamController<(LatLng, double)> gps;
  late List<Uri> launched;
  late FakePlanner planner;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clock = t0;
    store = await TripStore.load();
    trip = TripRecord.fromPlan(
      fixturePlan(),
      home,
      away,
      fixtureSettings,
      id: 'a',
      startedAt: t0,
    );
    await store.save(trip);
    s = TripSession(trip, store, now: () => clock);
    gps = StreamController<(LatLng, double)>();
    launched = [];
    planner = FakePlanner(NoPrayerAtRisk.new);
  });

  Future<void> show(WidgetTester t) async {
    t.view.physicalSize = const Size(2400, 6000);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: TripScreen(
          session: s,
          planner: () => planner,
          positions: gps.stream,
          launch: (u) async {
            launched.add(u);
            return true;
          },
          tileUrl: '',
          exitTo: (_) => const Text('EDIT'),
        ),
      ),
    );
  }

  Future<void> fix(WidgetTester t, LatLng p, [double speed = 20]) async {
    gps.add((p, speed));
    await t.pump();
  }

  /// Parked past m1 and tea, driving to m2 (Asr, ends 18:00) too late.
  Future<void> atRisk(WidgetTester t) async {
    for (var i = 0; i < 2; i++) {
      trip.legs[i]
        ..actualArrival = t0
        ..actualDeparture = t0;
    }
    trip.current = 2;
    clock = DateTime.utc(2026, 6, 1, 17, 30);
    await show(t);
    await fix(t, const LatLng(0, 0.3));
    expect(s.atRisk, Prayer.asr);
    expect(find.text('Asr at risk'), findsOneWidget);
    expect(find.text(S.replan), findsOneWidget);
  }

  testWidgets('trip_shows_leg_and_progress', (t) async {
    await show(t);
    clock = t0.add(const Duration(minutes: 5));
    await fix(t, const LatLng(0, 0.05));
    final p = s.progress!;
    expect(find.text('m1'), findsOneWidget);
    expect(find.textContaining(hhmm(p.eta)), findsWidgets);
    expect(find.text('Elapsed 0:05'), findsOneWidget);
    expect(
      find.text(
        '${km(p.doneMeters)} km done · ${km(p.remainingMeters)} km to go',
      ),
      findsOneWidget,
    );
    final total = trip.legs.fold<int>(0, (a, l) => a + l.distanceMeters);
    expect(
      find.text(
        '${km(p.doneMeters)} km done · '
        '${km(total - p.doneMeters)} km to go',
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
    expect(find.byType(RouteMap), findsOneWidget);
    expect(
      // Dhuhr ends 15:00, minus the 20 min prayer dwell.
      find.text('Dhuhr by ${hhmm(DateTime.utc(2026, 6, 1, 14, 40))}'),
      findsOneWidget,
    );
  });

  testWidgets('keep_screen_on_returns_after_maps_handoff', (t) async {
    final calls = <bool>[];
    t.view.physicalSize = const Size(2400, 6000);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: TripScreen(
          session: s,
          planner: () => planner,
          positions: gps.stream,
          tileUrl: '',
          keepScreenOn: true,
          wakeLock: (on) async => calls.add(on),
        ),
      ),
    );
    expect(calls, [true]);
    // Google Maps takes over the tab; the browser drops the wake lock.
    for (final st in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(st);
    }
    await t.pump();
    expect(calls, [true, true]);
    await t.pumpWidget(const SizedBox());
    expect(calls, [true, true, false]);
  });

  testWidgets('open_in_google_maps_launches_leg', (t) async {
    await show(t);
    await t.tap(find.text(S.openInMaps));
    await t.pump();
    expect(launched.single, mapsLink(trip.legs[0].to));
  });

  testWidgets('arrived_then_start_journey_advances', (t) async {
    await show(t);
    clock = t0.add(const Duration(minutes: 12));
    await t.tap(find.text(S.arrived));
    await t.pumpAndSettle();
    expect(find.byType(ArrivedScreen), findsOneWidget);
    expect(find.text('m1'), findsOneWidget);
    expect(find.textContaining(hhmm(clock)), findsOneWidget);
    expect(find.textContaining('Dhuhr'), findsOneWidget);
    clock = t0.add(const Duration(minutes: 30));
    await t.tap(find.text(S.startJourney));
    await t.pumpAndSettle();
    expect(find.byType(ArrivedScreen), findsNothing);
    expect(trip.current, 1);
    expect(trip.legs[0].actualDeparture, clock);
    expect(find.text('tea'), findsOneWidget);
  });

  testWidgets('arrived_screen_pops_when_save_fails', (t) async {
    s = TripSession(trip, _FailingStore(), now: () => clock);
    await show(t);
    await t.tap(find.text(S.arrived));
    await t.pumpAndSettle();
    expect(find.byType(ArrivedScreen), findsOneWidget);
    expect(t.takeException(), isNull);
    expect(find.text(S.startFailed), findsOneWidget);
    await t.tap(find.text(S.startJourney));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(ArrivedScreen), findsNothing);
    expect(trip.current, 1);
  });

  testWidgets('auto_arrival_opens_arrived_screen', (t) async {
    await show(t);
    final near = trip.legs[0].to;
    await fix(t, near, 0.5);
    clock = t0.add(const Duration(seconds: 61));
    await fix(t, near, 0.5);
    await t.pumpAndSettle();
    expect(find.byType(ArrivedScreen), findsOneWidget);
  });

  testWidgets('last_arrival_shows_trip_completed', (t) async {
    for (var i = 0; i < 3; i++) {
      trip.legs[i]
        ..actualArrival = t0
        ..actualDeparture = t0;
    }
    trip.current = 3;
    await show(t);
    expect(find.text('Away'), findsOneWidget);
    await t.tap(find.text(S.arrived));
    await t.pumpAndSettle();
    expect(trip.completed, isTrue);
    expect(store.active, isNull);
    expect(find.byType(ReportScreen), findsOneWidget);
    expect(find.text(S.tripCompleted), findsWidgets);
    await t.tap(find.text(S.edit));
    await t.pumpAndSettle();
    expect(find.text('EDIT'), findsOneWidget);
  });

  testWidgets('risk_banner_and_replan_planned', (t) async {
    await atRisk(t);
    final stop = Stop(
      id: 'n',
      type: StopType.mosque,
      name: 'New mosque',
      location: const LatLng(0, 0.35),
      dwell: const Duration(minutes: 15),
      covers: const [Prayer.asr],
    );
    final route = RouteResult([
      Leg(
        const [LatLng(0, 0.3), LatLng(0, 0.35)],
        const Duration(minutes: 6),
        5560,
      ),
      Leg(
        const [LatLng(0, 0.35), LatLng(0, 0.9)],
        const Duration(minutes: 61),
        61150,
      ),
    ]);
    final plan = Planned(
      stops: [stop],
      route: route,
      timeline: Timeline(route, [stop], clock),
      coverage: [
        PrayerCoverage(win(Prayer.asr, 18), CoverageKind.stop, stopIndex: 0),
      ],
      notices: const [],
    );
    planner.answer = () => plan;
    final before = [for (final l in trip.legs) l.toJson()];

    // Cancel changes nothing.
    await t.tap(find.text(S.replan));
    await t.pumpAndSettle();
    expect(planner.requests.single.origin, const LatLng(0, 0.3));
    expect(find.byType(ReplanSheet), findsOneWidget);
    expect(find.text('New mosque'), findsOneWidget);
    expect(
      find.textContaining(hhmm(plan.timeline.arrivalAt(0))),
      findsOneWidget,
    );
    expect(find.text('At New mosque'), findsOneWidget);
    await t.tap(find.text(S.cancel));
    await t.pumpAndSettle();
    expect([for (final l in trip.legs) l.toJson()], before);

    // Accept continues the same trip record.
    await t.tap(find.text(S.replan));
    await t.pumpAndSettle();
    await t.tap(find.text(S.accept));
    await t.pumpAndSettle();
    expect(trip.id, 'a');
    expect(trip.legs.map((l) => l.name), ['m1', 'tea', 'New mosque', 'Away']);
    expect(store.active!.id, 'a');
    expect(store.history, hasLength(1));
    expect(find.text('New mosque'), findsOneWidget);
  });

  testWidgets('risk_banner_and_replan_no_risk', (t) async {
    await atRisk(t);
    planner.answer = NoPrayerAtRisk.new;
    await t.tap(find.text(S.replan));
    await t.pumpAndSettle();
    expect(find.text(S.noRisk), findsOneWidget);
    expect(trip.legs.length - trip.current, 1); // one remaining leg
    expect(trip.legs.last.name, 'Away');
    expect(find.text('Asr at risk'), findsNothing);
  });

  testWidgets('risk_banner_and_replan_failed', (t) async {
    await atRisk(t);
    planner.answer = () => throw MapServiceException('x');
    final before = [for (final l in trip.legs) l.toJson()];
    await t.tap(find.text(S.replan));
    await t.pumpAndSettle();
    expect(find.text("Couldn't plan the trip: x"), findsOneWidget);
    expect([for (final l in trip.legs) l.toJson()], before);
  });

  testWidgets('risk_banner_appears_without_new_fixes', (t) async {
    final l = trip.legs[0];
    clock = DateTime.utc(
      2026,
      6,
      1,
      14,
      30,
    ).subtract(l.plannedArrival.difference(l.plannedStart));
    await show(t);
    await fix(t, const LatLng(0, 0));
    expect(find.text('Dhuhr at risk'), findsNothing);
    clock = clock.add(const Duration(minutes: 11)); // stuck in traffic
    await t.pump(const Duration(seconds: 30)); // the screen's tick
    expect(find.text('Dhuhr at risk'), findsOneWidget);
  });

  testWidgets('risk_banner_for_next_prayer_stop', (t) async {
    // On the tea leg, far too late for m2's Asr on the leg after.
    trip.legs[0]
      ..actualArrival = t0
      ..actualDeparture = t0;
    trip.current = 1;
    clock = DateTime.utc(2026, 6, 1, 17, 30);
    await show(t);
    await fix(t, const LatLng(0, 0.1));
    expect(find.text('tea'), findsOneWidget);
    expect(find.text('Asr at risk'), findsOneWidget);
    expect(find.text(S.replan), findsOneWidget);
  });

  testWidgets('stale_replan_result_is_discarded', (t) async {
    await atRisk(t);
    final stop = Stop(
      id: 'n',
      type: StopType.mosque,
      name: 'New mosque',
      location: const LatLng(0, 0.35),
      dwell: const Duration(minutes: 15),
      covers: const [Prayer.asr],
    );
    final route = RouteResult([
      Leg(
        const [LatLng(0, 0.3), LatLng(0, 0.35)],
        const Duration(minutes: 6),
        5560,
      ),
      Leg(
        const [LatLng(0, 0.35), LatLng(0, 0.9)],
        const Duration(minutes: 61),
        61150,
      ),
    ]);
    planner.answer = () => Planned(
      stops: [stop],
      route: route,
      timeline: Timeline(route, [stop], clock),
      coverage: const [],
      notices: const [],
    );
    planner.gate = Completer<void>();
    await t.tap(find.text(S.replan));
    await t.pump();
    // The trip moves on while the planner runs.
    await s.arrived();
    await s.startJourney();
    await t.pumpAndSettle();
    final before = [for (final l in trip.legs) l.toJson()];
    planner.gate!.complete();
    await t.pumpAndSettle();
    expect(find.byType(ReplanSheet), findsNothing);
    expect([for (final l in trip.legs) l.toJson()], before);
    expect(trip.current, 3);
  });

  testWidgets('trip_without_location_still_works', (t) async {
    await show(t);
    gps.addError(Exception('denied'));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.textContaining('km done'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('m1'), findsOneWidget);
    await t.tap(find.text(S.arrived));
    await t.pumpAndSettle();
    expect(find.byType(ArrivedScreen), findsOneWidget);
    expect(trip.legs[0].actualArrival, clock);
  });

  testWidgets('end_trip_confirms_then_ends', (t) async {
    await show(t);
    await t.tap(find.text(S.endTrip));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text(S.cancel));
    await t.pumpAndSettle();
    expect(trip.endedAt, isNull);

    await t.tap(find.text(S.endTrip));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(S.endTrip),
      ),
    );
    await t.pumpAndSettle();
    expect(trip.endedAt, clock);
    expect(trip.completed, isFalse);
    expect((await TripStore.load()).active, isNull);
    expect(find.text('EDIT'), findsOneWidget);
  });

  testWidgets('app_opens_active_trip', (t) async {
    // No GPS plugin in tests: the position stream never emits.
    t.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('flutter.baseflow.com/geolocator_updates'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    SharedPreferences.setMockInitialValues({
      'onboarded': true,
      'trips': jsonEncode([trip.toJson()]),
      'activeTrip': 'a',
    });
    final trips = await TripStore.load();
    await t.pumpWidget(
      MuslimTravellerApp(
        store: await SettingsStore.load(),
        trips: trips,
        trip: fakeController(),
        detectCountry: () async => 'PK',
        active: TripSession(trips.active!, trips),
      ),
    );
    await t.pump();
    expect(find.byType(TripScreen), findsOneWidget);
    expect(find.text('m1'), findsOneWidget);
  });

  test('speed_of_unknown_is_estimated', () {
    Position at(double lng, int s, double speed) => Position(
      longitude: lng,
      latitude: 0,
      timestamp: t0.add(Duration(seconds: s)),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 0,
    );
    expect(speedOf(at(0, 0, 3), null), 3);
    expect(speedOf(at(0, 0, 0), null), double.infinity);
    expect(speedOf(at(0, 0, -1), null), double.infinity);
    // 0.0001 deg of longitude at the equator is ~11 m, over 10 s.
    expect(speedOf(at(0.0001, 10, 0), at(0, 0, 0)), closeTo(1.1, 0.05));
    expect(speedOf(at(0, 0, double.nan), at(0, 0, 0)), double.infinity);
  });
}

/// A store that cannot save (storage full or blocked).
class _FailingStore implements TripStore {
  @override
  Future<void> save(TripRecord t) async => throw Exception('quota');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
