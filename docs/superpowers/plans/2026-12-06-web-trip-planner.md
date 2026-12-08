# Web Trip Planner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the Flutter app into a free webpage that plans trips on keyless OpenStreetMap services, runs the trip leg by leg through Google Maps links, and keeps reports in the browser.

**Architecture:** `packages/planner` stays as it is. New adapters in `app/lib/osm/` implement the existing `RouteProvider` and `PlaceSearch` ports on OSRM, Overpass and Photon, with fallback servers and a request budget for each plan. The Plan 2 controller and screens are reused. New trip, report and history screens persist to browser storage. CI builds the web app and deploys it to GitHub Pages.

**Tech Stack:** Flutter 3.50.1 (web), Dart 3.14, `adhan_dart`, `http`, `geolocator` (web), `shared_preferences` (localStorage), `url_launcher`, `flutter_map` + `latlong2`, `wakelock_plus`.

**Spec:** `docs/superpowers/specs/2026-12-06-web-trip-planner-design.md` (with §6 of `2026-12-01-muslim-trip-planner-design.md` for the planner rules).

## Global Constraints

- **Branch:** `feat/web`, created from `feat/android-app-shell` at 114e1e4. A PR to `main` at the end closes PR #2 as superseded.
- **No Google Maps API, no keys, no backend, no accounts, no notifications, no dua.** Remove `google_maps_flutter` and `geocoding`, `app/lib/google/`, `app/lib/env.dart`, `docs/setup/google-maps-key.md` and the APK workflow. Keep the `app/android/` folder untouched.
- **Services.** Each base URL is a `const` in `app/lib/osm/endpoints.dart`, primary first:
  - OSRM: `https://router.project-osrm.org`, then `https://routing.openstreetmap.de/routed-car`.
  - Overpass: `https://overpass-api.de/api/interpreter`, then `https://overpass.kumi.systems/api/interpreter`.
  - Photon: `https://photon.komoot.io`.
  - Nominatim: `https://nominatim.openstreetmap.org`.
  - Tiles: `https://tile.openstreetmap.org/{z}/{x}/{y}.png`, with the visible attribution `© OpenStreetMap contributors`.
- **Planner use:** only `TripPlanner.adhan(routes, places, settings)`.
- **Leg durations:** OSRM durations × **1.15**, applied once, in the OSRM adapter.
- **Request budget:** at most **40** network requests per `planner()` instance, fallbacks included. Cache hits are free. Exceeding it throws `MapServiceException('Planning limit reached')`.
- **Overpass search radius:** 5000 m, widening to 15000 m when the result is empty (`alongRoute` only).
- **Time:** planner times are UTC. Call `.toLocal()` only in widgets. Display `HH:mm`, 24-hour.
- **Departure:** always now. There is no departure picker.
- **Exact strings,** all in `app/lib/strings.dart` (`abstract final class S`):
  - `No prayer will be missed, in sha Allah`
  - `Couldn't plan the trip: <message>`
  - `Planning limit reached`
  - `<Prayer> at risk`
  - `Re-plan`
  - `Open in Google Maps`
  - `Arrived`
  - `Start journey`
  - `End trip`
  - `Trip completed`
  - `Keep screen on`
  - `Reached in time`
  - `Late`
- **Google Maps hand-off:** `https://www.google.com/maps/dir/?api=1&destination=<lat>,<lng>&travelmode=driving`. Open it with `url_launcher` `launchUrl(uri, mode: LaunchMode.externalApplication)`.
- **Failure rule:** any error ends in `Failed` with `Couldn't plan the trip: <reason>`, never `NoRisk`.
- **Commits:** end every commit message with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_01WP6zm8fkkaVDwxPeZhuQa4
  ```

## Review Focus

1. **A free service is down, slow, rate-limited (429) or answers an Overpass `remark`.** The fallback server is tried, then the result is `Failed` with a readable reason. Never NoRisk, never an empty "no mosques" result. Tests: Task 1 (`osrm_falls_back_then_fails`) and Task 2 (`overpass_remark_throws`, `overpass_429_uses_fallback`).
2. **Location blocked, or unavailable in the browser** (iPhone Safari prompt denied, insecure context). Origin falls back to search. The Trip screen still works through manual **Arrived**, with progress hidden instead of crashing. Test: Task 6 (`trip_without_location_still_works`).
3. **Page reloaded or closed mid-trip.** The active trip is restored from storage and resumes on the current leg. Tests: Task 5 (`active_trip_survives_reload`) and Task 6 (`app_opens_active_trip`).
4. **Sparse or unnamed OSM data.** An unnamed mosque shows as `Mosque` and an unnamed fuel station as `Fuel station`. No mosque at all gives the planner's prayer-stop fallback notice. Tests: Task 2 (`unnamed_places_get_default_names`) and Task 3 (`no_mosque_plan_shows_prayer_stop_notice`).
5. **Deployed under the `/muslimtraveller/` sub-path.** A wrong `--base-href` gives a blank page. Test: Task 8 (the build check that `build/web/index.html` contains `<base href="/muslimtraveller/">`).

---

### Task 1: OSM HTTP layer and OSRM route provider

**Files:**
- Create: `app/lib/osm/endpoints.dart`, `app/lib/osm/osm_http.dart`, `app/lib/osm/osrm.dart`
- Move: `app/lib/google/polyline.dart` → `app/lib/osm/polyline.dart` (the content is unchanged; delete the old file and its test, and add `app/test/osm/polyline_test.dart` with the same round-trip test)
- Test: `app/test/osm/osm_http_test.dart`, `app/test/osm/osrm_test.dart`

**Interfaces:**
- Consumes: `planner`'s `RouteProvider`, `RouteResult`, `Leg`, `LatLng`.
- Produces:
```dart
class MapServiceException implements Exception { final String message; const MapServiceException(this.message);
  @override String toString() => 'MapServiceException: $message'; }
class RequestBudget { RequestBudget([this.limit = 40]); final int limit; int used = 0; void spend(); } // spend() throws MapServiceException('Planning limit reached') past limit
class OsmHttp { OsmHttp({http.Client? client, Duration timeout = const Duration(seconds: 20)});
  /// Tries each base in order; returns the first 200 body decoded as JSON (a Map or a List). Non-200, timeout or bad JSON → next base;
  /// all failed → MapServiceException('<service> unavailable: <last reason>'). Each attempt calls budget?.spend().
  Future<Object?> getJson(String service, List<String> bases, String pathAndQuery, {RequestBudget? budget});
  Future<Object?> postForm(String service, List<String> bases, Map<String, String> form, {RequestBudget? budget}); }
class OsrmRouteProvider implements RouteProvider { OsrmRouteProvider(OsmHttp http, {RequestBudget? budget}); }
```

- [ ] **Step 1: Write the failing tests.** Use `MockClient` from `package:http/testing.dart`.
  - `budget_throws_after_limit`: `RequestBudget(2)`. Calling `spend()` twice is fine; the third call throws `MapServiceException` with message `Planning limit reached`.
  - `get_json_falls_back_on_error`: the first base returns 503 and the second returns `{"ok":1}`. The result is `{'ok':1}` and the client was called twice.
  - `get_json_all_fail_throws`: both bases return 429. It throws `MapServiceException` and the message starts with `OSRM unavailable`.
  - `get_json_bad_json_falls_back`: the first base returns `<html>`, so the second base is used.
  - `osrm_request_shape`: the URL is `<base>/route/v1/driving/67.01,24.86;67.5,25.0;68.36,25.39?overview=false&steps=true&geometries=polyline`. Coordinates are lng,lat, with the via points in between.
  - `osrm_parses_legs_scaled`: the response has `code:"Ok"`, two legs with `duration` 3600 and 1800 and `distance` 1000.4 and 500, and each leg has two steps with encoded geometries. The result has 2 legs, with durations `Duration(seconds: 4140)` and `Duration(seconds: 2070)` (×1.15, rounded), distances 1000 and 500, and points equal to both steps' decoded points concatenated, with the duplicated joint removed.
  - `osrm_not_ok_throws`: `{"code":"NoRoute","message":"Impossible route"}` throws `MapServiceException('No driving route found')`.
  - `osrm_falls_back_then_fails` (Review Focus 1): both bases time out (the client never completes; use `fake_async` and advance 41 s). It throws `MapServiceException`.
  - `osrm_spends_budget`: `RequestBudget(1)` with a primary that answers 500 means the fallback attempt throws `Planning limit reached`.
- [ ] **Step 2: Run** `cd app && flutter test test/osm`. Expected: FAIL (missing files).
- [ ] **Step 3: Implement.**
  - `OsrmRouteProvider.route(origin, destination, via, departureUtc)` ignores `departureUtc`.
  - Duration: `Duration(milliseconds: (seconds * 1.15 * 1000).round())`.
  - Distance: `.round()`.
  - Leg points: the decoded `steps[].geometry` joined together, dropping a point that equals the previous last point.
- [ ] **Step 4: Run** `flutter test test/osm && flutter analyze`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): osm http layer with fallback and budget; osrm routes`

---

### Task 2: Overpass place search and Photon search

**Files:**
- Create: `app/lib/osm/overpass.dart`, `app/lib/osm/photon.dart`
- Test: `app/test/osm/overpass_test.dart`, `app/test/osm/photon_test.dart`

**Interfaces:**
- Consumes: `OsmHttp`, `RequestBudget`, `MapServiceException` and the endpoints (Task 1); `planner`'s `PlaceSearch`, `PlaceCandidate`, `distanceMeters`.
- Produces:
```dart
class OverpassPlaceSearch implements PlaceSearch { OverpassPlaceSearch(OsmHttp http, {RequestBudget? budget, Map<String, List<PlaceCandidate>>? cache}); }
class PhotonSearch { PhotonSearch(OsmHttp http); // Photon first; on MapServiceException falls back to Nominatim
  Future<List<PlaceCandidate>> search(String text, {LatLng? near}); // detour zero
  Future<String> countryAt(LatLng at); } // ISO2 uppercase; throws MapServiceException when unknown
```

- [ ] **Step 1: Write the failing tests.**
  - `overpass_query_text`: `near('mosque', LatLng(24.86, 67.01), 500)` POSTs form field `data` equal to `[out:json][timeout:25];nwr["amenity"="place_of_worship"]["religion"="muslim"](around:500,24.86,67.01);out center 30;`. For `'gas station'` the filter is `nwr["amenity"="fuel"]`. Any other query throws `ArgumentError`.
  - `overpass_parses_nodes_and_ways`: a node with `lat`/`lon` and a way with `center` both parse. `placeId` is `osm:node/1` and `osm:way/2`. `rating` is null.
  - `unnamed_places_get_default_names` (Review Focus 4): with no `name` tag, a mosque is named `Mosque` and fuel is named `Fuel station`.
  - `overpass_empty_is_valid`: `{"elements":[]}` returns `[]`.
  - `overpass_remark_throws` (Review Focus 1): `{"elements":[],"remark":"runtime error: Query timed out"}` throws `MapServiceException`. Both bases are tried.
  - `overpass_429_uses_fallback`: the primary returns 429 and the fallback answers. Results come back.
  - `along_route_widens_radius`: the first call (radius 5000) is empty, so a second call with `around:15000` is made and its results are returned.
  - `along_route_detour`: a candidate 1 km from the nearest route point gets a detour of `Duration(minutes: 4)`. This is the moved formula: round trip at 30 km/h, `ceil`, minimum 2 min.
  - `overpass_cache_hits_are_free`: the same `near()` call twice, with `RequestBudget(1)`, makes one HTTP call and no throw. The cache key rounds coordinates to 3 decimals.
  - `photon_search_parses`: features become name `"<name>, <city or state>"` and the location comes from `[lon,lat]`. With `near`, the query has `&lat=..&lon=..`. Uses `limit=8`.
  - `photon_country`: `/reverse?lat=24.86&lon=67.01` with `properties.countrycode` `"PK"` returns `'PK'`. A missing code throws.
  - `search_falls_back_to_nominatim`: Photon returns 503, so `<nominatim>/search?q=Lahore&format=jsonv2&limit=8` is called. Its list `[{"lat":"31.5","lon":"74.3","display_name":"Lahore, Punjab, Pakistan"}]` parses to name `Lahore, Punjab, Pakistan` at (31.5, 74.3). `countryAt` falls back to `/reverse?format=jsonv2&lat=..&lon=..` and reads `address.country_code`, uppercased.
- [ ] **Step 2: Run** `flutter test test/osm`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `alongRoute(query, polyline, near)` queries around `near`.
  - Detour uses the nearest polyline vertex. Keep the `// shortcut:` comment, reworded to "upgrade to OSRM table lookups if detours prove too coarse".
  - A `remark` or a missing `elements` counts as a failure for that base, so the fallback is tried.
  - Photon and Nominatim are separate services (different paths), so `PhotonSearch` catches Photon's `MapServiceException` and calls Nominatim itself. When both fail it throws `MapServiceException('Search unavailable: …')`.
- [ ] **Step 4: Run** `flutter test test/osm && flutter analyze`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): overpass mosques and fuel, photon search`

---

### Task 3: Switch the app to the web, on the free services

**Files:**
- Create: `app/web/` via `flutter create --platforms web --project-name muslim_traveller .` (run in `app/`). Set the title and description in `web/index.html` and `web/manifest.json` to `Muslim Traveller`.
- Modify:
  - `app/pubspec.yaml`: remove `google_maps_flutter` and `geocoding`.
  - `app/lib/main.dart`: wiring.
  - `app/lib/trip/trip_controller.dart`: no departure setter, and `errorText`.
  - `app/lib/trip/edit_screen.dart`: remove the departure tile and `_pickDeparture`.
  - `app/lib/settings/onboarding_screen.dart`: `detectCountryFromGps` uses `PhotonSearch.countryAt`.
  - `app/lib/strings.dart`
- Delete: `app/lib/google/`, `app/test/google/`, `app/lib/env.dart`, `docs/setup/google-maps-key.md`, `.github/workflows/android.yml`.
- Test: `app/test/trip/trip_controller_test.dart`, `app/test/trip/edit_screen_test.dart`, `app/test/settings/onboarding_test.dart` (adapt), `app/test/fakes.dart`.

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces:
  - `TripController` keeps its constructor, minus anything Google-specific. `departure` becomes a read-only getter returning `now()`, and `plan()` and `suggestFuel()` use `now()`.
  - `errorText(Object e)` maps `MapServiceException(:message)` to `message`. A `PlannerException` whose message starts with `MapServiceException: ` has that prefix stripped.
  - `main.dart`: one `OsmHttp` and one session cache map are created at startup. The planner factory is `() { final b = RequestBudget(); return TripPlanner.adhan(OsrmRouteProvider(http, budget: b), OverpassPlaceSearch(http, budget: b, cache: cache), settings()); }`. `routes` and `places` for `suggestFuel` get their own `RequestBudget()` per call, inside the controller. `searchText` is `photon.search`.

- [ ] **Step 1: Write and adapt the failing tests.**
  - `plan_uses_now_as_departure`: with an injected clock at T, the planner receives `departure == T`. The two tests that set `c.departure` instead trigger staleness by changing the destination.
  - `map_service_error_is_failed_never_noRisk`: the fake places throw `MapServiceException('Overpass unavailable: 429')`. The state is `Failed` and its message is `Overpass unavailable: 429`.
  - `no_mosque_plan_shows_prayer_stop_notice` (Review Focus 4): the fake has no mosques and one gas station. The `Done` notices contain `No mosque on route for`.
  - `edit_has_no_departure_picker`: `find.text(S.departureLabel)` finds nothing.
  - `search_debounced_min_3_chars` (`app/lib/trip/place_search_sheet.dart`): typing `La` makes no call. Typing `Lah`, `Laho`, `Lahore` within 500 ms makes exactly one call, with `Lahore`, 500 ms after the last keystroke.
  - `onboarding_detects_country_via_photon`: an injected `detectCountry` returns `'PK'` and the store holds `PK`. The existing fallback tests stay.
- [ ] **Step 2: Run** `flutter test`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** the wiring and the removals listed above. The overview's map is left as is until Task 4; to compile without `google_maps_flutter`, temporarily give `_googleMap` a `const SizedBox()` body.
- [ ] **Step 4: Run** `flutter test && flutter analyze && flutter build web --release`. Expected: all pass, and the build writes `build/web/index.html`.
- [ ] **Step 5: Commit** `feat(web): run on osm services; drop google, departure is now`

---

### Task 4: Overview map with flutter_map and the Google Maps link

**Files:**
- Create: `app/lib/trip/route_map.dart`
- Modify: `app/lib/trip/overview_screen.dart`, `app/pubspec.yaml` (add `flutter_map`, `latlong2`)
- Test: `app/test/trip/route_map_test.dart`, `app/test/trip/overview_screen_test.dart`

**Interfaces:**
- Produces:
```dart
Uri mapsLink(LatLng to); // https://www.google.com/maps/dir/?api=1&destination=<lat>,<lng>&travelmode=driving
class RouteMap extends StatelessWidget { const RouteMap({required List<LatLng> line, required List<RouteMarker> markers, String? tileUrl}); }
class RouteMarker { final LatLng at; final StopType? type; /* null = start/destination */ const RouteMarker(this.at, this.type); }
```
  `OverviewScreen`'s default `mapBuilder` becomes `RouteMap`. Accept calls `launch(mapsLink(first stop or destination))`. The `launch` signature stays `Future<bool> Function(Uri)`, and the default is `launchUrl(uri, mode: LaunchMode.externalApplication)`.

- [ ] **Step 1: Write the failing tests.**
  - `maps_link_format`: `mapsLink(LatLng(24.86, 67.01)).toString() == 'https://www.google.com/maps/dir/?api=1&destination=24.86,67.01&travelmode=driving'`.
  - `route_map_renders_markers_and_attribution` (widget): pass `tileUrl: ''` so no tiles are fetched. One marker per entry, and `find.textContaining('OpenStreetMap')` finds one widget.
  - `route_map_empty_line_is_blank`: with an empty `line`, the result is a `SizedBox` and nothing throws.
  - `accept_launches_maps_link` (replaces the `google.navigation` test): the launched URI equals `mapsLink(stops.first.location)`, and when there are no stops it uses the destination.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The camera fits the bounds of `line` with padding. A single point zooms to 14.
  - Markers use one colour per type: start and destination red, mosque green, tea orange, fuel blue, prayerStop purple.
- [ ] **Step 4: Run** `flutter test && flutter analyze && flutter build web --release`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): flutter_map overview and google maps link`

---

### Task 5: Trip record, storage and session logic

**Files:**
- Create: `app/lib/trip/trip_record.dart`, `app/lib/trip/trip_store.dart`, `app/lib/trip/trip_session.dart`
- Test: `app/test/trip/trip_record_test.dart`, `app/test/trip/trip_session_test.dart`

**Interfaces:**
- Consumes: `Planned` (`stops`, `timeline.arrivalAt(i)`, `timeline.departureFrom(i)`, `timeline.arrival`, `timeline.polyline`, `coverage`), `PrayerCoverage(window, kind, stopIndex)`, `NamedPlace`, `TripRequest`, `PlannerSettings.margin`.
- Produces:
```dart
class TripLeg { final String name; final LatLng to; final StopType? type /* null = destination */; final List<Prayer> covers;
  final DateTime plannedArrival; final DateTime? plannedDeparture; final DateTime? windowEnd; /* earliest covered window end */
  final List<LatLng> points; final int distanceMeters; DateTime? actualArrival, actualDeparture; }
class TripRecord { final String id; final NamedPlace origin, destination; final DateTime startedAt; DateTime? endedAt; bool completed;
  final List<TripLeg> legs; int current; final List<LatLng> route;
  factory TripRecord.fromPlan(Planned p, NamedPlace origin, NamedPlace destination, {required String id, required DateTime startedAt});
  Map<String, dynamic> toJson(); factory TripRecord.fromJson(Map<String, dynamic> j); }
class TripStore { static Future<TripStore> load(); List<TripRecord> get history; TripRecord? get active; Future<void> save(TripRecord t); }
class LegProgress { final int doneMeters, remainingMeters; final DateTime eta; }
class TripSession extends ChangeNotifier {
  TripSession(this.trip, this.store, {required Duration margin, DateTime Function()? now});
  TripLeg get leg; LegProgress? progress; Prayer? get atRisk; bool get finished;
  void onPosition(LatLng p, double speedMps);   // updates progress; auto-arrival rule
  Future<void> arrived();                        // actualArrival = now; destination leg → completed, endedAt
  Future<void> startJourney();                   // actualDeparture = now; current++
  Future<void> endTrip();                        // endedAt = now, completed false
  TripRequest replanRequest(LatLng here);        // see Step 3
  Future<void> continueWith(Planned p);          // replace legs after current-1 with p's legs
  Future<void> continueToDestination(); }        // NoRisk: remaining legs → only the destination
```
  `TripStore` uses `shared_preferences`: key `trips` holds a JSON list, and key `activeTrip` holds an id.

- [ ] **Step 1: Write the failing tests.** Use a fake clock and `SharedPreferences.setMockInitialValues({})`. Build `Planned` fixtures with the real planner and the fakes in `app/test/fakes.dart`.
  - `from_plan_builds_legs`: one leg per stop plus the destination. Planned times and covers match the plan. `windowEnd` is the earliest `coverage.window.end` among the leg's covers, and null when it covers nothing.
  - `json_round_trip`: `TripRecord.fromJson(t.toJson())` equals `t` field by field, including the actual times and `current`.
  - `active_trip_survives_reload` (Review Focus 3): after save and arrived, `TripStore.load()` again gives an `active` trip with the same `current` and `actualArrival`.
  - `progress_along_leg`: at the midpoint of a 10 km straight leg, `doneMeters ≈ 5000 ±50` and `remainingMeters ≈ 5000 ±50`. `eta` is now plus remaining distance at the leg's planned average speed.
  - `auto_arrival_after_60s_slow_within_150m`: positions 100 m from the stop at speed 1.0 m/s, fed at t0 and again at t0 + 61 s, set `actualArrival`. At t0 + 30 s it is still unset. At 200 m it never sets.
  - `at_risk_when_eta_after_window_minus_margin`: with `windowEnd` 15:00, margin 15 min, and an ETA of 14:50, `atRisk == leg.covers.first`. With an ETA of 14:40 it is null.
  - `replan_request_reached_counts_as_done`: legs are [mosque(Dhuhr) departed, tea, mosque(Asr), destination] and current is the tea leg. The request has origin `here`, departure `now`, `alreadyPrayed == {Prayer.dhuhr}`, and `userStops` = only the tea stop (`userAdded: true`). The unreached planner mosque is dropped.
  - `continue_with_keeps_completed_legs`: after `continueWith(newPlan)`, the legs before `current` are unchanged and the rest equal the new plan's legs.
  - `continue_to_destination`: the remaining legs become exactly one destination leg.
  - `arriving_at_destination_completes`: `completed == true`, `endedAt` is set, and `store.active == null`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Auto-arrival:** keep the time of the first qualifying fix. Any non-qualifying fix resets it.
  - **`replanRequest`:**
    - `alreadyPrayed` = the union of `covers` of legs with `actualDeparture != null`.
    - `userStops` = legs after the current position that are not yet reached, of type tea or fuel. Each becomes a `Stop(id: 'user-<i>', type, name, location: to, dwell: plannedDeparture − plannedArrival, userAdded: true)`.
  - **`continueWith`:** the new plan starts at `here`, so its first leg replaces the current one.
- [ ] **Step 4: Run** `flutter test && flutter analyze`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): trip record, storage and session`

---

### Task 6: Trip and Arrived screens, Accept flow, re-plan, keep screen on

**Files:**
- Create: `app/lib/trip/trip_screen.dart`, `app/lib/trip/arrived_screen.dart`
- Modify:
  - `app/lib/trip/overview_screen.dart`: Accept creates a `TripRecord` and opens the `TripScreen`.
  - `app/lib/main.dart`: on startup, an active trip goes straight to the `TripScreen`.
  - `app/lib/settings/settings_store.dart`, `app/lib/settings/settings_screen.dart`: add `keepScreenOn` (bool, default false).
  - `app/pubspec.yaml`: add `wakelock_plus`.
- Test: `app/test/trip/trip_screen_test.dart`

**Interfaces:**
- Consumes: `TripSession`, `TripStore` (Task 5); `mapsLink` (Task 4); `TripController.planner` and `errorText` (Task 3).
- Produces:
```dart
class TripScreen extends StatefulWidget { const TripScreen({required TripSession session, required TripPlanner Function() planner,
  Stream<(LatLng, double)>? positions, Future<bool> Function(Uri)? launch, bool keepScreenOn = false}); }
class ArrivedScreen extends StatelessWidget { const ArrivedScreen({required TripSession session}); }
```
  `positions` is `null` in production; `geolocator`'s `getPositionStream` is then used, mapped to `(LatLng, speed)`. Location errors are swallowed and progress is hidden.

- [ ] **Step 1: Write the failing widget tests.** Use an injected `positions` stream, a fake clock, `launch` captured, and `tileUrl: ''`.
  - `trip_shows_leg_and_progress`: shows the leg name, HH:mm ETA, elapsed time, km done and remaining, and progress bars after one position event.
  - `open_in_google_maps_launches_leg`: tapping `Open in Google Maps` launches `mapsLink(leg.to)`.
  - `arrived_then_start_journey_advances`: tap `Arrived` → `ArrivedScreen` shows the stop name, the HH:mm arrival time and the prayers due. Tap `Start journey` → the TripScreen moves on to the next leg.
  - `last_arrival_shows_trip_completed`: on the destination leg, `Arrived` shows `Trip completed` and then the report. Until Task 7 the report is a placeholder that shows `Trip completed`.
  - `risk_banner_and_replan`: an ETA past the window shows `Asr at risk` and `Re-plan`. Then for each planner result:
    - `Planned` → the overview opens, and Accept continues the same trip record (same `id`).
    - `NoPrayerAtRisk` → `No prayer will be missed, in sha Allah`, with one remaining leg.
    - Failure → the banner shows `Couldn't plan the trip: x` and the legs are unchanged.
  - `trip_without_location_still_works` (Review Focus 2): the `positions` stream emits an error. The screen shows no progress numbers, there is no exception, and `Arrived` still works.
  - `app_opens_active_trip` (Review Focus 3): seed an active trip in prefs, pump `MuslimTravellerApp`, and the `TripScreen` is shown.
  - `end_trip_confirms_then_ends`: `End trip` asks for confirmation, then saves `endedAt` and returns to Edit.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Show large text and only the buttons `Open in Google Maps`, `Arrived` and `End trip`, plus `Re-plan` inside the risk banner.
  - When `keepScreenOn` is on, call `WakelockPlus.enable()` in `initState` and `disable()` in `dispose`, both wrapped in try/catch, because not every browser supports it.
- [ ] **Step 4: Run** `flutter test && flutter analyze && flutter build web --release`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): trip and arrived screens, re-plan, keep screen on`

---

### Task 7: Report and History

**Files:**
- Create: `app/lib/trip/report.dart` (pure logic), `app/lib/trip/report_screen.dart`, `app/lib/trip/history_screen.dart`, `app/lib/trip/print_stub.dart` + `app/lib/trip/print_web.dart` (conditional import of `package:web` for `window.print()`)
- Modify: `app/lib/trip/edit_screen.dart` (History icon in the AppBar), `app/lib/trip/trip_screen.dart` (Trip completed → ReportScreen), `app/pubspec.yaml` (add `web`)
- Test: `app/test/trip/report_test.dart`, `app/test/trip/report_screen_test.dart`

**Interfaces:**
- Produces:
```dart
class TripReport { TripReport(TripRecord t, {required Duration prayerDwell});
  Duration get total, driving, stopped; int get distanceMeters;
  List<PrayerResult> get prayers; String asText(); }               // asText: plain-text summary for sharing
class PrayerResult { final Prayer prayer; final String stopName; final bool inTime; }
class ReportScreen extends StatelessWidget { const ReportScreen({required TripRecord trip, required Duration prayerDwell,
  void Function()? onPrint, Future<void> Function(String text)? share}); }
class HistoryScreen extends StatelessWidget { const HistoryScreen({required TripStore store}); }
```

- [ ] **Step 1: Write the failing tests.**
  - `report_totals`: legs with known actual times. `total = endedAt − startedAt`, `stopped` = the sum of (actualDeparture − actualArrival), and `driving = total − stopped`. Distance is the sum of the legs' `distanceMeters`.
  - `prayer_in_time_rule`: `inTime` is true when `actualArrival + prayerDwell <= windowEnd`. Arriving 14:30 with a 20 min dwell against a 15:00 window end is `true` (shown as `Reached in time`); arriving 14:45 is `false` (shown as `Late`). The word "prayed" never appears in `asText()`.
  - `report_crosses_midnight` (Review Focus 5 for times): a trip from 22:30 to 01:10 shows `22:30` and `01:10` in local HH:mm. Use `hhmm` with an offset.
  - `report_screen_shows_sections`: the screen shows the trip summary, a row per stop with planned vs actual times, the prayer summary, and the `RouteMap`.
  - `share_falls_back_to_clipboard`: when `share` throws, the text goes to the clipboard (mock the `SystemChannels.platform` clipboard) and a SnackBar reads `Copied`.
  - `history_lists_trips_newest_first`: tapping one opens its report.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The default `share` uses `navigator.share` through `package:web` when it is available, and throws otherwise.
  - The default `onPrint` calls `window.print()`. The stub is a no-op for tests.
- [ ] **Step 4: Run** `flutter test && flutter analyze && flutter build web --release`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): trip report and history`

---

### Task 8: CI, GitHub Pages deploy and installable page

**Files:**
- Create: `.github/workflows/web.yml`
- Modify: `app/web/manifest.json` (`name`/`short_name` `Muslim Traveller`, `start_url` `.`, `display` `standalone`, theme colour), `app/web/index.html` (title, `apple-mobile-web-app-capable`), `README.md` (the live URL plus a one-paragraph description and data attribution)

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Write the workflow.**
  - **Triggers:** `push` to any branch and `workflow_dispatch`.
  - **Permissions:** `contents: read`, `pages: write`, `id-token: write`.
  - **Job `build`** (ubuntu-latest, `subosito/flutter-action@v2` with `flutter-version: 3.50.1`):
    - `dart pub get && dart test` in `packages/planner`;
    - `flutter pub get && flutter test` in `app`;
    - `flutter build web --release --base-href /muslimtraveller/`;
    - check that the base href is right: `grep -q '<base href="/muslimtraveller/">' build/web/index.html`;
    - `actions/upload-pages-artifact@v3` with `path: app/build/web`.
  - **Job `deploy`**: only when `github.ref == 'refs/heads/main'`, needs `build`, uses `environment: github-pages` and `actions/deploy-pages@v4`.
- [ ] **Step 2: Verify locally.**
  - Run `flutter build web --release --base-href /muslimtraveller/` and the same `grep`. Expected: a match.
  - Parse the YAML: `python3 -c "import yaml;yaml.safe_load(open('.github/workflows/web.yml'))"`.
- [ ] **Step 3: Commit** `ci: build and deploy web app to github pages`. Pushing a workflow needs the `workflow` scope; if the push is refused, report it.
- [ ] **Step 4: Note for Haris (in the PR body, not code):** after merging, turn Pages on in GitHub → Settings → Pages → Source: **GitHub Actions**. The site will then be live at `https://mharis997.github.io/muslimtraveller/`.
