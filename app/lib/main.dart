import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';

import 'osm/osm_http.dart';
import 'osm/osrm.dart';
import 'osm/overpass.dart';
import 'osm/photon.dart';
import 'settings/onboarding_screen.dart';
import 'settings/settings_store.dart';
import 'strings.dart';
import 'trip/edit_screen.dart';
import 'trip/trip_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await SettingsStore.load();
  final http = OsmHttp(); // one http.Client for the app's lifetime
  final cache = <String, List<PlaceCandidate>>{}; // session place cache
  final photon = PhotonSearch(http);
  late final TripController trip;
  // High-latitude rules follow the trip's origin.
  PlannerSettings settings() =>
      store.value.toPlanner(at: trip.origin?.location);
  trip = TripController(
    planner: () {
      final b = RequestBudget(); // each plan() gets a fresh request budget
      return TripPlanner.adhan(
        OsrmRouteProvider(http, budget: b),
        OverpassPlaceSearch(http, budget: b, cache: cache),
        settings(),
      );
    },
    routes: OsrmRouteProvider(http),
    places: OverpassPlaceSearch(http, cache: cache),
    searchText: photon.search,
    settings: settings,
    locate: currentPosition,
  );
  store.addListener(trip.settingsChanged);
  runApp(
    MuslimTravellerApp(
      store: store,
      trip: trip,
      detectCountry: () => detectCountryFromGps(photon),
    ),
  );
}

class MuslimTravellerApp extends StatelessWidget {
  const MuslimTravellerApp({
    super.key,
    required this.store,
    required this.trip,
    required this.detectCountry,
  });
  final SettingsStore store;
  final TripController trip;
  final Future<String> Function() detectCountry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: S.appName,
    home: store.value.onboarded
        ? EditScreen(store: store, controller: trip)
        : OnboardingScreen(
            store: store,
            trip: trip,
            detectCountry: detectCountry,
          ),
  );
}
