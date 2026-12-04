import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';

import 'google/google_api.dart';
import 'google/places.dart';
import 'google/routes.dart';
import 'settings/onboarding_screen.dart';
import 'settings/settings_store.dart';
import 'strings.dart';
import 'trip/edit_screen.dart';
import 'trip/trip_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await SettingsStore.load();
  final api = GoogleApi(); // one http.Client for the app's lifetime
  final routes = GoogleRouteProvider(api), places = GooglePlaceSearch(api);
  late final TripController trip;
  // High-latitude rules follow the trip's origin.
  PlannerSettings settings() =>
      store.value.toPlanner(at: trip.origin?.location);
  trip = TripController(
    planner: () => TripPlanner.adhan(routes, places, settings()),
    routes: routes,
    places: places,
    searchText: places.search,
    settings: settings,
    locate: currentPosition,
  );
  store.addListener(trip.settingsChanged);
  runApp(MuslimTravellerApp(store: store, trip: trip));
}

class MuslimTravellerApp extends StatelessWidget {
  const MuslimTravellerApp({
    super.key,
    required this.store,
    required this.trip,
  });
  final SettingsStore store;
  final TripController trip;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: S.appName,
    home: store.value.onboarded
        ? EditScreen(store: store, controller: trip)
        : OnboardingScreen(store: store, trip: trip),
  );
}
