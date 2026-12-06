import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/main.dart';
import 'package:muslim_traveller/settings/onboarding_screen.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  testWidgets('app shows its title once onboarded', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true});
    final store = await SettingsStore.load();
    await tester.pumpWidget(
      MuslimTravellerApp(
        store: store,
        trip: fakeController(),
        detectCountry: () async => 'PK',
      ),
    );
    expect(find.text('Muslim Traveller'), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
  });
}
