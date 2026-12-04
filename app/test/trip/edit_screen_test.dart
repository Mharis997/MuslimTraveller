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
}
