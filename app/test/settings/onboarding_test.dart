import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
import 'package:muslim_traveller/osm/photon.dart';
import 'package:muslim_traveller/settings/onboarding_screen.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:muslim_traveller/strings.dart';
import 'package:muslim_traveller/trip/edit_screen.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';

/// Permission must be requested; the fix never arrives.
class NoFixGeolocator extends GeolocatorPlatform {
  NoFixGeolocator([this.dialog = Duration.zero]);
  final Duration dialog; // how long the user takes to answer the dialog

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.denied;

  @override
  Future<LocationPermission> requestPermission() =>
      Future.delayed(dialog, () => LocationPermission.whileInUse);

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) =>
      Completer<Position>().future;
}

/// Permission granted; a fix at once.
class FixGeolocator extends GeolocatorPlatform {
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => Position(
    longitude: 67.01,
    latitude: 24.86,
    timestamp: DateTime.utc(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

void useGeolocator(GeolocatorPlatform g) {
  final before = GeolocatorPlatform.instance;
  GeolocatorPlatform.instance = g;
  addTearDown(() => GeolocatorPlatform.instance = before);
}

Future<SettingsStore> pump(
  WidgetTester t,
  Future<String> Function() detect, {
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await SettingsStore.load();
  await t.pumpWidget(
    MaterialApp(
      home: OnboardingScreen(
        store: store,
        trip: fakeController(),
        detectCountry: detect,
      ),
    ),
  );
  if (settle) await t.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('onboarding_saves_choice', (t) async {
    final store = await pump(t, () async => 'PK');
    await t.tap(find.text(S.madhabShafii));
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(store.value.onboarded, true);
    expect(store.value.countryIso2, 'PK');
    expect(store.value.madhab, Madhab2.shafii);
    expect(find.byType(EditScreen), findsOneWidget);
  });

  testWidgets('onboarding_detects_country_via_photon', (t) async {
    final store = await pump(t, () async => 'PK');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(store.value.countryIso2, 'PK');
  });

  testWidgets('onboarding_without_location', (t) async {
    final store = await pump(t, () async => throw Exception('gps off'));
    expect(find.text(S.countryNotDetected), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(store.value.countryIso2, '');
    expect(store.value.onboarded, true);
    expect(find.byType(EditScreen), findsOneWidget);
  });

  test('location_timeout_excludes_permission_dialog', () {
    useGeolocator(NoFixGeolocator(const Duration(seconds: 30)));
    fakeAsync((fa) {
      Object? error;
      currentPosition().catchError((Object e) {
        error = e;
        return const LatLng(0, 0);
      });
      fa.elapse(const Duration(seconds: 39)); // 30 s dialog + 9 s waiting
      expect(error, isNull);
      fa.elapse(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
    });
  });

  test('country_lookup_gives_up_after_10s', () {
    useGeolocator(FixGeolocator());
    fakeAsync((fa) {
      Object? error;
      final never = OsmHttp(
        client: MockClient((_) => Completer<http.Response>().future),
      );
      detectCountryFromGps(PhotonSearch(never)).catchError((Object e) {
        error = e;
        return '';
      });
      fa.elapse(const Duration(seconds: 9));
      expect(error, isNull);
      fa.elapse(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
    });
  });

  testWidgets('onboarding_location_timeout', (t) async {
    useGeolocator(NoFixGeolocator());
    final store = await pump(
      t,
      () => detectCountryFromGps(PhotonSearch(OsmHttp())),
      settle: false,
    );
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
    expect(find.text(S.countryNotDetected), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(store.value.onboarded, true);
    expect(find.byType(EditScreen), findsOneWidget);
  });
}
