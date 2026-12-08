import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:muslim_traveller/strings.dart';
import 'package:muslim_traveller/trip/edit_screen.dart';
import 'package:muslim_traveller/trip/format.dart';
import 'package:muslim_traveller/trip/overview_screen.dart';
import 'package:muslim_traveller/trip/route_map.dart';
import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_screen.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';

// A 250 km drive due north from Karachi: 250 min at the fakes' 60 km/h.
LatLng along(double f) => LatLng(24.86 + 2.25 * f, 67.01);
final t0 = DateTime.utc(2026, 6, 1, 8);
final hanafi = defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
PrayerWindow w(Prayer p, int h1, int m1, int h2, int m2) => PrayerWindow(
  p,
  DateTime.utc(2026, 6, 1, h1, m1),
  DateTime.utc(2026, 6, 1, h2, m2),
);
// The trip's windows, reset by trip(); a test may clear them to get NoRisk.
var windows = <PrayerWindow>[];
PlaceCandidate mosque(String id, double f) =>
    PlaceCandidate(placeId: id, name: id, location: along(f));

Widget stubMap(Planned _) => const SizedBox(height: 100);

// The clock, reset to t0 by trip().
var clock = t0;

/// Where the device is; reset to the trip's start by trip().
var here = along(0);

(TripController, FakeRoutes) trip() {
  clock = t0;
  here = along(0);
  final r = FakeRoutes(), p = FakePlaces();
  p.along['mosque'] = [mosque('M1', 0.28), mosque('M2', 0.30)];
  // Asr needs a stop (M1, alternative M2); Maghrib is met at the destination.
  windows = [w(Prayer.asr, 9, 0, 10, 30), w(Prayer.maghrib, 12, 0, 13, 20)];
  // p.nearby stays empty: a swapped-in mosque counts without near() (R15).
  final c =
      TripController(
          planner: () => TripPlanner(
            r,
            p,
            FixedWindowSource(List.of(windows)),
            hanafi,
            now: () => clock,
          ),
          routes: r,
          places: p,
          searchText: p.search,
          settings: () => hanafi,
          now: () => clock,
          locate: () async => here,
        )
        ..origin = NamedPlace('A', along(0))
        ..destination = NamedPlace('B', along(1));
  return (c, r);
}

Future<(TripController, FakeRoutes, Done)> planned() async {
  final (c, r) = trip();
  await c.plan();
  return (c, r, c.state as Done);
}

Future<void> show(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(2400, 6000); // room for every row
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: home));
}

OverviewScreen overview(
  TripController c,
  Planned plan, {
  List<String> notices = const [],
  Future<bool> Function(Uri)? launch,
  TripStore? trips,
}) => OverviewScreen(
  plan: plan,
  notices: notices,
  controller: c,
  mapBuilder: stubMap,
  launch: launch,
  trips: trips,
  tripScreen: (r) => Text('TRIP ${r.id}'),
);

/// Edit, which pushes a stub-map overview when planning is done.
Future<void> showEdit(WidgetTester t, TripController c) async {
  SharedPreferences.setMockInitialValues({'onboarded': true});
  final store = await SettingsStore.load();
  await show(
    t,
    EditScreen(
      store: store,
      controller: c,
      onPlanned: (ctx, d) => Navigator.of(ctx)
          .push(MaterialPageRoute<void>(builder: (_) => overview(c, d.plan))),
    ),
  );
}

void main() {
  testWidgets('overview_renders_timeline_and_coverage', (t) async {
    final (c, _, d) = await planned();
    await show(t, overview(c, d.plan));
    final s = d.plan.stops.single;
    expect(s.type, StopType.mosque);
    expect(find.text(s.name), findsOneWidget);
    final tl = d.plan.timeline;
    expect(find.textContaining(hhmm(tl.arrivalAt(0))), findsOneWidget);
    expect(find.textContaining(hhmm(tl.departureFrom(0))), findsOneWidget);
    expect(d.plan.coverage, hasLength(2));
    expect(find.text('Asr'), findsOneWidget);
    expect(find.text('At ${s.name}'), findsOneWidget);
    expect(find.text('Maghrib'), findsOneWidget);
    expect(find.text('At destination'), findsOneWidget);
  });

  testWidgets('notices_banner_shown', (t) async {
    final (c, _, d) = await planned();
    await show(t, overview(c, d.plan, notices: ['Maghrib now at Tea']));
    expect(find.text('Maghrib now at Tea'), findsOneWidget);
  });

  testWidgets('swap_offers_alternatives', (t) async {
    final (c, _, d) = await planned();
    await show(t, overview(c, d.plan));
    final s = d.plan.stops.single, alt = s.alternatives.first;
    await t.tap(find.text(s.name));
    await t.pumpAndSettle();
    expect(find.text(alt.name), findsOneWidget);
    await t.tap(find.text(alt.name));
    await t.pumpAndSettle();
    expect(c.userStops.single.name, alt.name);
    expect(c.userStops.single.type, StopType.mosque);
  });

  testWidgets('accept_launches_maps_link', (t) async {
    final (c, _, d) = await planned();
    final got = <Uri>[];
    Future<bool> launch(Uri u) async {
      got.add(u);
      return true;
    }

    await show(t, overview(c, d.plan, launch: launch));
    await t.tap(find.text(S.accept));
    await t.pump();
    final at = d.plan.stops.first.location;
    expect(got.single, mapsLink(at));

    // No stops: the destination.
    final route = RouteResult([
      Leg([along(0), along(1)], const Duration(hours: 1), 1000),
    ]);
    final empty = Planned(
      stops: const [],
      route: route,
      timeline: Timeline(route, const [], t0),
      coverage: const [],
      notices: const [],
    );
    await t.pumpWidget(const SizedBox()); // a fresh overview state
    await show(t, overview(c, empty, launch: launch));
    await t.tap(find.text(S.accept));
    await t.pump();
    final b = along(1);
    expect(got.last, mapsLink(b));
  });

  testWidgets('accept_starts_trip', (t) async {
    final (c, _, d) = await planned();
    SharedPreferences.setMockInitialValues({});
    final trips = await TripStore.load();
    final got = <Uri>[];
    await show(
      t,
      overview(
        c,
        d.plan,
        trips: trips,
        launch: (u) async {
          got.add(u);
          return true;
        },
      ),
    );
    await t.tap(find.text(S.accept));
    await t.pumpAndSettle();
    final r = trips.active!;
    expect(r.origin.name, 'A');
    expect(r.destination.name, 'B');
    expect(r.legs.map((l) => l.name), [d.plan.stops.single.name, 'B']);
    expect(find.text('TRIP ${r.id}'), findsOneWidget);
    expect(find.byType(OverviewScreen), findsNothing);
    expect(got.single, mapsLink(d.plan.stops.single.location));
    expect((await TripStore.load()).active!.id, r.id);
  });

  testWidgets('accept_replans_a_stale_plan', (t) async {
    final (c, r, d) = await planned();
    SharedPreferences.setMockInitialValues({});
    final trips = await TripStore.load();
    final got = <Uri>[];
    await show(
      t,
      overview(
        c,
        d.plan,
        trips: trips,
        launch: (u) async {
          got.add(u);
          return true;
        },
      ),
    );
    clock = t0.add(const Duration(minutes: 11)); // the plan sat too long
    final calls = r.calls;
    await t.tap(find.text(S.accept));
    await t.pumpAndSettle();
    expect(trips.active, isNull);
    expect(got, isEmpty);
    expect(r.calls, greaterThan(calls));
    expect(find.byType(OverviewScreen), findsOneWidget);
    final fresh = (c.state as Done).plan;
    expect(fresh.timeline.departure, clock);
    // The fresh plan starts the trip.
    await t.tap(find.text(S.accept));
    await t.pumpAndSettle();
    expect(trips.active!.legs.first.plannedStart, clock);
    expect(got, hasLength(1));
  });

  testWidgets('trip_end_relocates_origin', (t) async {
    // No GPS plugin in tests: the trip's position stream never emits.
    t.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('flutter.baseflow.com/geolocator_updates'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    final (base, _) = trip();
    SharedPreferences.setMockInitialValues({'onboarded': true});
    final store = await SettingsStore.load(), trips = await TripStore.load();
    final c = TripController(
      planner: base.planner,
      routes: base.routes,
      places: base.places,
      searchText: base.searchText,
      settings: base.settings,
      now: base.now,
      locate: () async => here,
    )..destination = NamedPlace('B', along(1));
    await show(t, EditScreen(store: store, controller: c, trips: trips));
    await t.pumpAndSettle();
    expect(c.origin!.location.lat, along(0).lat);
    await t.tap(find.text(S.planTrip));
    await t.pumpAndSettle();
    await t.tap(find.text(S.accept));
    await t.pumpAndSettle();
    expect(find.byType(TripScreen), findsOneWidget);
    here = along(1); // driven to B
    await t.tap(find.text(S.endTrip));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(S.endTrip),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(EditScreen), findsOneWidget);
    expect(c.origin!.location.lat, along(1).lat);
  });

  testWidgets('accept_save_failure_shows_message', (t) async {
    final (c, _, d) = await planned();
    final got = <Uri>[];
    await show(
      t,
      overview(
        c,
        d.plan,
        trips: _FailingStore(),
        launch: (u) async {
          got.add(u);
          return false;
        },
      ),
    );
    await t.tap(find.text(S.accept));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text(S.startFailed), findsOneWidget);
    expect(find.byType(OverviewScreen), findsOneWidget);
    expect(got, hasLength(1));
    // The maps failure is queued behind it.
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .hideCurrentSnackBar();
    await t.pumpAndSettle();
    expect(find.text(S.mapsFailed), findsOneWidget);
  });

  testWidgets('accept_failure_shows_snackbar', (t) async {
    final (c, _, d) = await planned();
    await show(t, overview(c, d.plan, launch: (_) async => false));
    await t.tap(find.text(S.accept));
    await t.pump();
    expect(find.text("Couldn't open Google Maps"), findsOneWidget);
  });

  testWidgets('edit_pops_back', (t) async {
    final (c, _) = trip();
    await showEdit(t, c);
    await t.tap(find.text(S.planTrip));
    await t.pumpAndSettle();
    expect(find.byType(OverviewScreen), findsOneWidget);
    await t.tap(find.text(S.edit));
    await t.pumpAndSettle();
    expect(find.byType(OverviewScreen), findsNothing);
    expect(find.text(S.planTrip), findsOneWidget);
  });

  testWidgets('swap_failed_hides_old_plan', (t) async {
    final (c, r, d) = await planned();
    await show(t, overview(c, d.plan));
    final s = d.plan.stops.single;
    await t.tap(find.text(s.name));
    await t.pumpAndSettle();
    r.gate = Completer<void>();
    r.error = MapServiceException('Overpass unavailable: 429');
    await t.tap(find.text(s.alternatives.first.name));
    await t.pump();
    await t.pump(const Duration(seconds: 1)); // the sheet closes
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final accept = find.widgetWithText(FilledButton, S.accept);
    expect(t.widget<FilledButton>(accept).onPressed, isNull);

    r.gate!.complete();
    await t.pumpAndSettle();
    expect(find.text(s.name), findsNothing);
    expect(find.text('At ${s.name}'), findsNothing);
    expect(
      find.text("Couldn't plan the trip: Overpass unavailable: 429"),
      findsOneWidget,
    );
    expect(find.text(S.edit), findsOneWidget);
  });

  testWidgets('swap_done_shows_new_stops', (t) async {
    final (c, _) = trip();
    await showEdit(t, c);
    await t.tap(find.text(S.planTrip));
    await t.pumpAndSettle();
    final old = (c.state as Done).plan.stops.single;
    await t.tap(find.text(old.name));
    await t.pumpAndSettle();
    await t.tap(find.text(old.alternatives.first.name));
    await t.pumpAndSettle();
    final now = (c.state as Done).plan.stops.single;
    expect(now.name, isNot(old.name));
    expect(find.text(old.name), findsNothing);
    expect(find.text(now.name), findsOneWidget);
    expect(find.text('At ${now.name}'), findsOneWidget);
    expect(
      find.byType(OverviewScreen),
      findsOneWidget,
    ); // Edit didn't push again
  });

  testWidgets('failed_state_hides_plan', (t) async {
    final (c, _, d) = await planned();
    await show(t, overview(c, d.plan));
    final s = d.plan.stops.single;
    expect(find.text(s.name), findsOneWidget);
    c.state = Failed('boom');
    await t.pump();
    expect(find.text("Couldn't plan the trip: boom"), findsOneWidget);
    expect(find.text(s.name), findsNothing);
  });

  testWidgets('swap_no_risk_dialog_returns_to_edit', (t) async {
    final (c, _) = trip();
    await showEdit(t, c);
    await t.tap(find.text(S.planTrip));
    await t.pumpAndSettle();
    final old = (c.state as Done).plan.stops.single;
    await t.tap(find.text(old.name));
    await t.pumpAndSettle();
    windows.clear(); // the re-plan finds no prayer on the trip
    await t.tap(find.text(old.alternatives.first.name));
    // A spinner animates behind the dialog, so the tree never settles.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(c.state, isA<NoRisk>());
    expect(find.text(S.noRisk), findsOneWidget);
    await t.tap(find.text(S.ok));
    await t.pumpAndSettle();
    expect(find.text(S.noRisk), findsNothing);
    expect(find.byType(OverviewScreen), findsNothing);
    expect(find.text(S.planTrip), findsOneWidget);
  });

  testWidgets('input_change_while_swapping_pops_to_edit', (t) async {
    final (c, r) = trip();
    await showEdit(t, c);
    await t.tap(find.text(S.planTrip));
    await t.pumpAndSettle();
    final old = (c.state as Done).plan.stops.single;
    await t.tap(find.text(old.name));
    await t.pumpAndSettle();
    r.gate = Completer<void>();
    await t.tap(find.text(old.alternatives.first.name));
    await t.pump();
    await t.pump(const Duration(seconds: 1)); // the sheet closes
    expect(c.state, isA<Planning>());
    c.destination = NamedPlace('Elsewhere', c.destination!.location); // stale
    r.gate!.complete();
    await t.pumpAndSettle();
    expect(c.state, isA<Idle>());
    expect(find.byType(OverviewScreen), findsNothing);
    expect(find.text(S.planTrip), findsOneWidget);
  });
}

/// A store that cannot save (storage full or blocked).
class _FailingStore implements TripStore {
  @override
  Future<void> save(TripRecord t) async => throw Exception('quota');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
