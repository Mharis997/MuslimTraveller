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
import 'trip/trip_screen.dart';
import 'trip/trip_session.dart';
import 'trip/trip_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await SettingsStore.load();
  final trips = await TripStore.load();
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
  final open = trips.active;
  runApp(
    MuslimTravellerApp(
      store: store,
      trips: trips,
      trip: trip,
      detectCountry: () => detectCountryFromGps(photon),
      active: open == null
          ? null
          : TripSession(
              open,
              trips,
              margin: store.value.toPlanner().margin,
              now: trip.now,
            ),
    ),
  );
}

class MuslimTravellerApp extends StatelessWidget {
  const MuslimTravellerApp({
    super.key,
    required this.store,
    required this.trips,
    required this.trip,
    required this.detectCountry,
    this.active,
  });
  final SettingsStore store;
  final TripStore trips;
  final TripController trip;
  final Future<String> Function() detectCountry;

  /// The trip still in progress when the app opened, if any.
  final TripSession? active;

  Widget _edit(BuildContext _) =>
      EditScreen(store: store, controller: trip, trips: trips);

  @override
  Widget build(BuildContext context) {
    final open = store.value.onboarded ? active : null;
    return MaterialApp(
      title: S.appName,
      home: open != null
          ? TripScreen(
              session: open,
              planner: trip.planner,
              keepScreenOn: store.value.keepScreenOn,
              exitTo: _edit,
              prayerDwell: trip.settings().prayerDwell,
            )
          : store.value.onboarded
          ? _edit(context)
          : OnboardingScreen(
              store: store,
              trip: trip,
              trips: trips,
              detectCountry: detectCountry,
            ),
    );
  }
}
