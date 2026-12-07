import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/main.dart';
import 'package:muslim_traveller/settings/onboarding_screen.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'trip/trip_fixtures.dart';

void main() {
  test('settings_follow_the_active_trip_after_reload', () async {
    final t = TripRecord.fromPlan(
      fixturePlan(),
      const NamedPlace('Far north', LatLng(64, 20)),
      away,
      fixtureSettings,
      id: 'a',
      startedAt: t0,
    );
    SharedPreferences.setMockInitialValues({});
    final trips = await TripStore.load();
    await trips.save(t);
    final c = fakeController(); // a reload: no origin
    expect(settingsOrigin(c, trips)!.lat, 64);
    c.origin = const NamedPlace('Here', LatLng(10, 10));
    expect(settingsOrigin(c, trips)!.lat, 10);
  });

  testWidgets('app shows its title once onboarded', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true});
    final store = await SettingsStore.load();
    await tester.pumpWidget(
      MuslimTravellerApp(
        store: store,
        trips: await TripStore.load(),
        trip: fakeController(),
        detectCountry: () async => 'PK',
      ),
    );
    expect(find.text('Muslim Traveller'), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
  });
}
