import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/settings/onboarding_screen.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:muslim_traveller/strings.dart';
import 'package:muslim_traveller/trip/edit_screen.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';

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

  testWidgets('onboarding_without_location', (t) async {
    final store = await pump(t, () async => throw Exception('gps off'));
    expect(find.text(S.countryNotDetected), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(store.value.countryIso2, '');
    expect(store.value.onboarded, true);
    expect(find.byType(EditScreen), findsOneWidget);
  });

  testWidgets('onboarding_location_timeout', (t) async {
    final store = await pump(
      t,
      () => Completer<String>().future,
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
