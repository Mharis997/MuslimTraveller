import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/settings/settings_screen.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults_before_onboarding', () async {
    final v = (await SettingsStore.load()).value;
    expect(v.onboarded, false);
    expect(v.madhab, Madhab2.hanafi);
    expect(v.countryIso2, '');
    expect(
      v.toPlanner().params.method,
      adhan.CalculationMethod.muslimWorldLeague,
    );
    expect(v.ishaDeadline, IshaDeadline.fajr);
    expect(v.keepScreenOn, false);
  });

  test('round_trip_persists', () async {
    const s = AppSettings(
      onboarded: true,
      countryIso2: 'PK',
      madhab: Madhab2.shafii,
      methodOverride: 'egyptian',
      combineOverride: false,
      ishaDeadline: IshaDeadline.midnight,
      keepScreenOn: true,
    );
    await (await SettingsStore.load()).save(s);
    expect((await SettingsStore.load()).value, s);
  });

  test('corrupt_values_fall_back', () async {
    SharedPreferences.setMockInitialValues({
      'madhab': 'gone',
      'ishaDeadline': 5,
      'methodOverride': 'nope',
      'onboarded': 'yes',
    });
    expect((await SettingsStore.load()).value, const AppSettings());
  });

  test('override_reapplies_madhab', () {
    final p = const AppSettings(
      madhab: Madhab2.hanafi,
      methodOverride: 'muslimWorldLeague',
    ).toPlanner();
    expect(p.params.madhab, adhan.Madhab.hanafi);
  });

  test('method_map_is_consistent', () {
    methodFactories.forEach((k, f) => expect(f().method.name, k));
    expect(methodFactories.length, adhan.CalculationMethod.values.length - 1);
  });

  test('to_planner_applies_overrides', () {
    const s = AppSettings(
      countryIso2: 'PK',
      madhab: Madhab2.shafii,
      methodOverride: 'muslimWorldLeague',
      combineOverride: false,
      ishaDeadline: IshaDeadline.midnight,
    );
    final p = s.toPlanner(at: const LatLng(60, 10));
    expect(p.params.method, adhan.CalculationMethod.muslimWorldLeague);
    expect(p.params.madhab, adhan.Madhab.shafi);
    expect(
      p.params.polarCircleResolution,
      adhan.PolarCircleResolution.aqrabYaum,
    );
    expect(
      p.params.highLatitudeRule,
      isNot(adhan.HighLatitudeRule.middleOfTheNight),
    );
    expect(p.combine, false);
    expect(p.ishaDeadline, IshaDeadline.midnight);
  });

  testWidgets('keep_screen_on_switch', (t) async {
    final store = await SettingsStore.load();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800); // a phone
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: SettingsScreen(store: store)));
    await t.tap(find.text('Keep screen on'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(store.value.keepScreenOn, isTrue);
    expect((await SettingsStore.load()).value.keepScreenOn, isTrue);
  });
}
