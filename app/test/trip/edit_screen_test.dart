import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/settings/settings_store.dart';
import 'package:muslim_traveller/strings.dart';
import 'package:muslim_traveller/trip/edit_screen.dart';
import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';

Future<void> pump(WidgetTester t, TripController c) async {
  SharedPreferences.setMockInitialValues({'onboarded': true});
  final store = await SettingsStore.load();
  await t.pumpWidget(
    MaterialApp(
      home: EditScreen(store: store, controller: c),
    ),
  );
}

void main() {
  testWidgets('search_sheet_empty_shows_message', (t) async {
    final c = fakeController(); // places.text is empty
    await pump(t, c);
    expect(find.text(S.searchStart), findsOneWidget);
    await t.tap(find.text(S.searchDestination));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'nowhere');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text(S.noPlacesFound), findsOneWidget);
  });

  testWidgets('no_risk_dialog_then_stays_on_edit', (t) async {
    final c = fakeController()
      ..origin = const NamedPlace('A', LatLng(24.86, 67.01))
      ..destination = const NamedPlace('B', LatLng(25.13, 67.01));
    await pump(t, c);
    await t.tap(find.text(S.planTrip));
    await t.pumpAndSettle();
    expect(find.text('No prayer will be missed, in sha Allah'), findsOneWidget);
    await t.tap(find.text(S.ok));
    await t.pumpAndSettle();
    expect(find.text('No prayer will be missed, in sha Allah'), findsNothing);
    expect(find.byType(EditScreen), findsOneWidget);
  });

  testWidgets('failed_shows_error_text', (t) async {
    final c = fakeController();
    await pump(t, c);
    c.state = Failed('x');
    await t.pump();
    expect(find.text("Couldn't plan the trip: x"), findsOneWidget);
  });

  testWidgets('edit_has_no_departure_picker', (t) async {
    await pump(t, fakeController());
    expect(find.text(S.departureLabel), findsNothing);
  });

  testWidgets('search_debounced_min_3_chars', (t) async {
    final p = FakePlaces();
    await pump(t, fakeController(places: p));
    await t.tap(find.text(S.searchDestination));
    await t.pumpAndSettle();
    const ms = Duration(milliseconds: 100);
    await t.enterText(find.byType(TextField), 'La');
    await t.pump(const Duration(milliseconds: 600));
    expect(p.searches, isEmpty);
    for (final q in ['Lah', 'Laho', 'Lahore']) {
      await t.enterText(find.byType(TextField), q);
      await t.pump(ms);
    }
    await t.pump(const Duration(milliseconds: 399));
    expect(p.searches, isEmpty);
    await t.pump(const Duration(milliseconds: 1));
    await t.pumpAndSettle();
    expect(p.searches, ['Lahore']);
    expect(p.typing, [true]); // as-you-type: Photon only
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(p.typing, [true, false]); // a submit may fall back
  });
}
