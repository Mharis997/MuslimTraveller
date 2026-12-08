# Android App Shell Implementation Plan (Plan 2 of 6)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The first installable Android build. It covers onboarding, settings, a trip editor (origin, destination, departure, tea and fuel stops, already-prayed), planning against **real Google Routes and Places data**, and a plan overview (map, timeline, prayer coverage, swap mosque). The user can accept or go back to edit.

**Architecture:**
- A Flutter app in `app/` uses the Plan 1 package `packages/planner` through a path dependency.
- Google Routes API and Places API (New) are called directly from the app through adapters that implement the planner's ports. This is a temporary development setup that Plan 3 replaces with the Firebase proxy.
- State uses plain `ChangeNotifier`s, with no state-management package.
- Settings persist in `shared_preferences`.

**Tech Stack:** Flutter 3.50.1 (Dart 3.14), `google_maps_flutter`, `http`, `geolocator`, `geocoding`, `shared_preferences`, `url_launcher`, and `planner` (path).

**Spec:** `docs/superpowers/specs/2026-12-01-muslim-trip-planner-design.md` (§5 architecture, §6 planner, §9 screens)

## Haris's decisions for this plan
- Real Google data now, through a temporary key inside the app. It is acceptable for internal testing only, and Plan 3 removes it.
- Haris creates the Google Cloud key himself. Task 6 gives him the steps. The key reaches the build only as the GitHub Actions secret `MAPS_API_KEY`. It is never committed and never pasted into chat.

## Global Constraints
- **Location:** app directory `app/`; Flutter package name `muslim_traveller`; Android `applicationId` `com.muslimtraveller.app`; app label `Muslim Traveller`. The applicationId is the controller's call and can still change before the first Play upload.
- **Planner use:** `TripPlanner.adhan(routes, places, settings)` only. Never use the default constructor, which lets the window source disagree with the settings.
- **Times:** all planner times are UTC. Convert with `.toLocal()` only in widgets, and display times as `HH:mm` in 24-hour format.
- **Plan outcomes (spec §6):**
  - `NoPrayerAtRisk` → dialog text exactly `No prayer will be missed, in sha Allah`, and the app stays on the Edit page. There is no start-anyway option (Haris's decision).
  - `PlannerException` → error text `Couldn't plan the trip: <message>`. It must never show the no-risk dialog.
- **Default dwell times:** tea break 15 min, fuel stop 10 min, and a swapped-in mosque uses `settings.prayerDwell`.
- **Key handling:**
  - `MAPS_API_KEY` reaches Dart via `--dart-define=MAPS_API_KEY=…` and the Android manifest via the Gradle property or env `MAPS_API_KEY`.
  - `CERT_SHA1` reaches Dart via `--dart-define`.
  - Every Google REST call sends the headers `X-Goog-Api-Key`, `X-Goog-FieldMask`, `X-Android-Package: com.muslimtraveller.app` and `X-Android-Cert: <CERT_SHA1 without colons, uppercase>`.
  - Every Google REST call has a 15 s timeout. A non-200 status throws `GoogleApiException(status, message)`, where the message comes from the Google error body when present.
- **Signing:** a development keystore at `app/android/app/dev.keystore` (alias `dev`, store and key password `devdevdev`) is committed on purpose. It is for internal test builds only, and Plan 6 replaces it with a real upload key.
- **Commits:** every commit message ends with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_01WP6zm8fkkaVDwxPeZhuQa4
  ```
- **Branch:** `feat/android-app-shell`, branched from `feat/planner-core` (PR #1 is not merged yet).
- **Strings:** spec §9 requires externalised strings. Every user-facing string lives in `app/lib/strings.dart` as a `const` in `abstract final class S`. Full Flutter intl is deferred to Plan 6.
- **Out of scope here:** sign-in, the backend and quota (Plan 3); tracking, notifications, history and the report (Plan 4); the dua (Plan 5); the paywall (Plan 6).

## Review Focus
1. **Location permission denied or GPS off:** the origin falls back to search, nothing crashes, and Plan stays disabled until both an origin and a destination are set. Test in Task 4.
2. **Google rejects the key or request** (`REQUEST_DENIED`, a 403 because of the restriction headers, quota exceeded): the user sees Google's message inside `Couldn't plan the trip: …`, never the no-risk dialog. Test in Task 2 (adapter) and Task 4 (controller).
3. **Search with zero results:** the sheet shows `No places found` instead of an empty list. Test in Task 4.
4. **Device time zone differs from UTC:** every time on screen is local, `HH:mm`. Test in Task 5 with a fixed non-UTC zone, by passing a formatter that takes a `Duration offset`.
5. **App killed and reopened:** onboarding answers and settings persist, and onboarding is not shown again. Test in Task 3.

---

### Task 1: Toolchain, Flutter project, dev signing

**Files:**
- Create: `app/` (via `flutter create`), `app/lib/env.dart`, `app/android/app/dev.keystore`
- Modify: `app/pubspec.yaml`, `app/android/app/build.gradle(.kts)`, `app/android/app/src/main/AndroidManifest.xml`, `.gitignore`
- Test: `app/test/smoke_test.dart`

**Interfaces — Produces:**
```dart
// env.dart
class Env { static const mapsApiKey = String.fromEnvironment('MAPS_API_KEY');
            static const certSha1 = String.fromEnvironment('CERT_SHA1');
            static const androidPackage = 'com.muslimtraveller.app'; }
```
`main.dart` exposes `MuslimTravellerApp` (a `MaterialApp`, title `Muslim Traveller`). It shows a placeholder home until Task 3.

- [ ] **Step 1: Install the toolchain** (skip anything already present).
  - Flutter: `https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.1-stable.tar.xz` → `/opt/flutter`.
  - Android command-line tools → `/opt/android-sdk`. Then run `sdkmanager "platform-tools" "platforms;android-36" "build-tools;36.0.0"` and accept the licenses.
  - Set `ANDROID_HOME` and add both `bin` directories to PATH.
  - Expected: `flutter doctor` shows Flutter and the Android toolchain ✓ (Chrome, Linux desktop and devices may be ✗).
- [ ] **Step 2: Create the project.**
  - Run `git checkout -b feat/android-app-shell` from `feat/planner-core`.
  - Run `flutter create --org com.muslimtraveller --project-name muslim_traveller --platforms android app`.
  - Set `applicationId`/`namespace` to `com.muslimtraveller.app` and the label to `Muslim Traveller`.
  - Add the dependencies from the Tech Stack line, with `planner: {path: ../packages/planner}`.
- [ ] **Step 3: Dev signing.**
  - Create the keystore: `keytool -genkeypair -keystore app/android/app/dev.keystore -alias dev -storepass devdevdev -keypass devdevdev -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Muslim Traveller Dev"`.
  - Point the `release` build type at this keystore.
  - Print the SHA-1 with `keytool -list -v -keystore app/android/app/dev.keystore -alias dev -storepass devdevdev`, and record it in Task 6's doc.
- [ ] **Step 4: Manifest.**
  - Permissions: `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`.
  - Add `<meta-data android:name="com.google.android.geo.API_KEY" android:value="${MAPS_API_KEY}"/>`.
  - Fill the placeholder from Gradle: `manifestPlaceholders["MAPS_API_KEY"] = (project.findProperty("MAPS_API_KEY") ?: System.getenv("MAPS_API_KEY") ?: "")`.
  - Add a `<queries>` entry for the `google.navigation` scheme, so `url_launcher` can open Google Maps.
- [ ] **Step 5: Write the failing test.** `smoke_test`: pumping `MuslimTravellerApp()` finds `find.text('Muslim Traveller')`.
- [ ] **Step 6: Implement** `main.dart` and `env.dart`.
- [ ] **Step 7: Verify.**
  - `cd app && flutter test` passes.
  - `flutter analyze` reports no issues.
  - `flutter build apk --release` succeeds with an empty key. The APK file is `build/app/outputs/flutter-apk/app-release.apk`.
- [ ] **Step 8: Commit.** `feat(app): flutter shell, dev signing, maps key wiring`

---

### Task 2: Google adapters for the planner ports

**Files:**
- Create: `app/lib/google/polyline.dart`, `app/lib/google/google_api.dart`, `app/lib/google/routes.dart`, `app/lib/google/places.dart`
- Test: `app/test/google/polyline_test.dart`, `app/test/google/routes_test.dart`, `app/test/google/places_test.dart`

**Interfaces:**
- Consumes: `planner`'s `RouteProvider`, `PlaceSearch`, `RouteResult`, `Leg`, `PlaceCandidate`, `LatLng`, `distanceMeters`, and `Env`.
- Produces:
```dart
List<LatLng> decodePolyline(String encoded);   String encodePolyline(List<LatLng> pts);
class GoogleApiException implements Exception { final int status; final String message; }
class GoogleApi { GoogleApi({http.Client? client, String key = Env.mapsApiKey, String certSha1 = Env.certSha1});
  Future<Map<String, dynamic>> post(Uri url, Map<String, dynamic> body, {required String fieldMask}); }
class GoogleRouteProvider implements RouteProvider { GoogleRouteProvider(GoogleApi api); }
class GooglePlaceSearch implements PlaceSearch { GooglePlaceSearch(GoogleApi api);
  Future<List<PlaceCandidate>> search(String text, {LatLng? near}); } // free-text search for the editor
```

- [ ] **Step 1: Write the failing tests.** Use `package:http/testing.dart` `MockClient`. Capture each request and return canned JSON.
  - `polyline_round_trip`: decoding Google's documented sample `_p~iF~ps|U_ulLnnqC_mqNvxq`@` gives (38.5,-120.2), (40.7,-120.95), (43.252,-126.453), and `encodePolyline` of that list returns the same string.
  - `api_sends_required_headers`:
    - `X-Goog-Api-Key == key`;
    - `X-Goog-FieldMask` equals the mask passed in;
    - `X-Android-Package == 'com.muslimtraveller.app'`;
    - `X-Android-Cert` equals the SHA-1 with the colons removed and uppercased.
  - `api_non_200_throws_google_message`: status 403 with body `{"error":{"message":"API key not valid"}}` throws `GoogleApiException` with status 403 and message `API key not valid`.
  - `api_times_out_after_15s`: a client that never completes throws `TimeoutException` after 15 s. Use `fake_async`, or inject the timeout.
  - `route_request_shape`:
    - POST to `https://routes.googleapis.com/directions/v2:computeRoutes`;
    - the body has `origin.location.latLng`, `destination…`, `intermediates[*].location.latLng`, `travelMode: DRIVE`, `routingPreference: TRAFFIC_AWARE`, and `departureTime` as ISO-8601 UTC with `Z`;
    - field mask `routes.legs.duration,routes.legs.distanceMeters,routes.legs.polyline.encodedPolyline`.
  - `route_parses_legs`: two legs with `"duration":"3600s"` give two `Leg`s with `Duration(hours:1)`, the decoded points and the distances.
  - `route_departure_in_past_is_omitted`: a departure earlier than now leaves `departureTime` out, because Google rejects past times.
  - `along_route_request_shape`:
    - POST `https://places.googleapis.com/v1/places:searchText`;
    - `textQuery` is the query;
    - `searchAlongRouteParameters.polyline.encodedPolyline` equals `encodePolyline(polyline)`;
    - `locationBias.circle.center` is `near` with a radius of 10000;
    - field mask `places.id,places.displayName,places.location,places.rating`.
  - `along_route_parses_candidates`: id, displayName.text, location and rating are mapped into a `PlaceCandidate`, with `detour` per the shortcut in Step 3.
  - `near_maps_query_to_type`: `near('mosque', at, 500)` posts to `places:searchNearby` with `includedTypes: ['mosque']`, `locationRestriction.circle` (at, 500) and `maxResultCount: 10`. `'gas station'` maps to `['gas_station']`.
  - `empty_places_response_is_empty_list`: `{}` gives `[]`.
- [ ] **Step 2: Run.** `flutter test test/google`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `detour`: Places gives no detour time without extra calls. Use `2 × distance(place, nearest polyline point) ÷ 30 km/h`, rounded up to the minute, with a minimum of 2 min. Mark it `// shortcut: geometric detour estimate, replace with routingSummaries in Plan 3`.
  - `search(text, near)` uses Text Search with `locationBias` (radius 50 000) when `near` is given.
- [ ] **Step 4: Run.** `flutter test && flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Commit.** `feat(app): google routes and places adapters`

---

### Task 3: Settings store, onboarding, settings screen

**Files:**
- Create: `app/lib/settings/settings_store.dart`, `app/lib/settings/onboarding_screen.dart`, `app/lib/settings/settings_screen.dart`
- Modify: `app/lib/main.dart` (routing: onboarding when not onboarded, else Edit)
- Test: `app/test/settings/settings_store_test.dart`, `app/test/settings/onboarding_test.dart`

**Interfaces:**
- Consumes: `planner`'s `defaultSettings`, `PlannerSettings`, `Madhab2`, `IshaDeadline`, and adhan's `CalculationMethod`.
- Produces:
```dart
class AppSettings { final bool onboarded; final String countryIso2; final Madhab2 madhab;
  final String? methodOverride; /* adhan CalculationMethod.name */ final bool? combineOverride; final IshaDeadline ishaDeadline;
  PlannerSettings toPlanner({LatLng? at}); AppSettings copyWith({...}); }
class SettingsStore extends ChangeNotifier { static Future<SettingsStore> load(); AppSettings get value; Future<void> save(AppSettings s); }
```
`toPlanner` starts from `defaultSettings(countryIso2:, madhab:, lat:, lng:)`. It then applies `methodOverride`: build the params for that method, re-apply the madhab, `polarCircleResolution` and the high-latitude rule the same way `defaultSettings` does. It also applies `combineOverride` and `ishaDeadline`.

- [ ] **Step 1: Write the failing tests.** Use `SharedPreferences.setMockInitialValues({})`.
  - `defaults_before_onboarding`: `onboarded == false`, madhab `hanafi`, country `''` (gives MWL), and `ishaDeadline == fajr`.
  - `round_trip_persists` (Review Focus 5): save {onboarded: true, `PK`, shafii, combineOverride: false, midnight}, then call `load()` again. The values are equal.
  - `to_planner_applies_overrides`: country `PK` with methodOverride `muslimWorldLeague` gives params.method MWL and Asr madhab shafi for shafii. `combineOverride: false` gives `combine == false`. `ishaDeadline` passes through.
  - `onboarding_saves_choice`: pump the onboarding screen with an injected `detectCountry: () async => 'PK'`, choose `Hanafi`, tap `Continue`. The store holds onboarded `true`, country `PK` and madhab hanafi, and the next screen is Edit.
  - `onboarding_without_location`: `detectCountry` throws, so the country falls back to `''`, a note `Couldn't detect your country — using Muslim World League. You can change it in Settings.` is shown, and Continue still works.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Onboarding** asks for location permission through `geolocator`. It detects the country with `geocoding`'s `placemarkFromCoordinates(...).first.isoCountryCode`, injected as `detectCountry` for tests. It shows four madhab choices with one-line explanations, then the derived method and combining default, then Continue.
  - **Settings** shows a method dropdown (all adhan `CalculationMethod`s except `other`), madhab, a "Combine prayers while travelling" switch, an Isha deadline choice (Fajr / Islamic midnight) and the country.
- [ ] **Step 4: Run.** `flutter test && flutter analyze`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(app): settings store, onboarding, settings screen`

---

### Task 4: Trip editor and planning controller

**Files:**
- Create: `app/lib/trip/trip_controller.dart`, `app/lib/trip/edit_screen.dart`, `app/lib/trip/place_search_sheet.dart`
- Test: `app/test/trip/trip_controller_test.dart`, `app/test/trip/edit_screen_test.dart`, `app/test/fakes.dart`

**Interfaces:**
- Consumes: `TripPlanner.adhan`, `TripRequest`, `Stop`, `StopType`, `PlanResult`, `Planned`, `NoPrayerAtRisk`, `PlannerException`, `diffNotices`, `AdhanWindowSource`, `Prayer`; `GooglePlaceSearch.search` (Task 2) through a `PlaceSearch`-compatible fake; `SettingsStore` (Task 3).
- Produces:
```dart
class NamedPlace { final String name; final LatLng location; }
sealed class PlanState {} class Idle, Planning, NoRisk, Failed(String message), Done(Planned plan, List<String> notices)
class TripController extends ChangeNotifier {
  TripController({required TripPlanner Function() planner, required RouteProvider routes, required PlaceSearch places,
                  required PlannerSettings Function() settings, DateTime Function()? now});
  NamedPlace? origin, destination; DateTime departure; List<Stop> userStops; Set<Prayer> alreadyPrayed; PlanState state;
  bool get canPlan;                                  // origin != null && destination != null && state is! Planning
  Prayer? get currentPrayer;                         // window open now at origin (AdhanWindowSource), else null
  Prayer? get combinablePartner;                     // Asr for Dhuhr, Isha for Maghrib, only when settings().combine
  void addStop(NamedPlace p, StopType type);         // dwell: tea 15 min, fuel 10 min; id: 'user-<n>'
  void removeStop(String id);
  Future<List<NamedPlace>> suggestFuel();            // route origin→destination, alongRoute('gas station', polyline, midpoint)
  Future<void> plan();                               // sets Planning → NoRisk | Failed | Done; keeps last Planned for diffNotices
  Future<void> swapMosque(Stop planned, PlaceCandidate alt); // adds alt as user stop (type mosque, dwell settings.prayerDwell), re-plans
}
```

- [ ] **Step 1: Write the failing tests.** `fakes.dart` has a straight-line `RouteProvider` and a configurable `PlaceSearch`, with a throw switch on both.
  - `cannot_plan_without_origin` (Review Focus 1): `canPlan == false` until origin and destination are set.
  - `no_risk_state`: a short trip with no prayer in the window ends in `NoRisk`.
  - `planner_error_is_failed_never_noRisk` (Review Focus 2): when the place search throws `GoogleApiException(403,'API key not valid')`, the state is `Failed`, its message contains `API key not valid`, and `state is! NoRisk`.
  - `second_plan_has_diff_notices`: plan once (Done), add a 45-min tea stop that pushes Maghrib, plan again. The notices match `RegExp(r'Tea.*Maghrib')`.
  - `already_prayed_partner_only_when_combine`: at 13:00 inside Dhuhr with combine off, `combinablePartner == null`; with combine on, it is `Prayer.asr`.
  - `swap_mosque_adds_user_stop_and_replans`: after a swap, `userStops.last.type == StopType.mosque`, its dwell is 20 min, and `plan()` ran again (fake call count +1).
  - `search_sheet_empty_shows_message` (Review Focus 3, widget): a search that returns `[]` shows `No places found`.
  - `no_risk_dialog_then_stays_on_edit` (widget): the controller in `NoRisk` shows the dialog `No prayer will be missed, in sha Allah`; after it is dismissed the Edit screen is still visible.
  - `failed_shows_error_text` (widget): `Failed('x')` shows `Couldn't plan the trip: x`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Origin** defaults to the current position (`geolocator`, name `Current location`). On denial or failure, origin stays null and the field shows `Search for a starting point`.
  - **Departure** uses date and time pickers, defaulting to now.
  - **Already-prayed:** one checkbox `Already prayed <Prayer>` when `currentPrayer != null`. When it is ticked and `combinablePartner != null`, a second checkbox `Also prayed <Partner> (combined)` appears.
  - **Stop list:** each stop has a remove button and editable dwell minutes.
  - **Plan button** is enabled by `canPlan`.
  - On `Done`, navigate to the overview (Task 5).
- [ ] **Step 4: Run.** `flutter test && flutter analyze`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(app): trip editor and planning controller`

---

### Task 5: Plan overview

**Files:**
- Create: `app/lib/trip/overview_screen.dart`, `app/lib/trip/format.dart`
- Test: `app/test/trip/overview_screen_test.dart`, `app/test/trip/format_test.dart`

**Interfaces:**
- Consumes: `Planned`, `PrayerCoverage`, `CoverageKind`, `Stop`, `StopType`, and `TripController.swapMosque` (Task 4).
- Produces:
```dart
String hhmm(DateTime utc, {Duration? offset});      // local by default; offset for tests
String coverageLabel(PrayerCoverage c, List<Stop> stops); // 'At <stop name>' | 'At destination' | 'Already prayed' | 'At risk: <reason>'
class OverviewScreen extends StatelessWidget { OverviewScreen({required Planned plan, required List<String> notices,
  required TripController controller, Widget Function(Planned)? mapBuilder, Future<bool> Function(Uri)? launch}); }
```

- [ ] **Step 1: Write the failing tests.**
  - `hhmm_uses_offset` (Review Focus 4): `hhmm(DateTime.utc(2026,6,1,11,5), offset: Duration(hours:5))` returns `16:05`.
  - `coverage_labels`: each `CoverageKind` gives the exact text above. For atRisk with reason `No mosque on route for Asr`, the label is `At risk: No mosque on route for Asr`.
  - `overview_renders_timeline_and_coverage` (widget, `mapBuilder` stubbed with a `SizedBox`): for a fake `Planned` with one mosque stop, the stop name, its arrival and departure in `HH:mm`, and one coverage row per prayer are present.
  - `notices_banner_shown`: notices are rendered at the top.
  - `swap_offers_alternatives`: tapping a mosque stop opens a sheet listing its `alternatives` by name. Choosing one calls `controller.swapMosque`.
  - `accept_launches_maps_to_first_stop`: tapping `Accept` calls `launch` with `google.navigation:q=<lat>,<lng>&mode=d` for `stops.first`. When there are no stops, the destination is used.
  - `edit_pops_back`: tapping `Edit` returns to the Edit screen.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The default `mapBuilder` is a `GoogleMap` showing a polyline of every leg's points.
  - Markers: start and destination red; mosque green; tea orange; fuel azure; prayerStop violet.
  - The camera fits the route bounds.
  - Accept is interim until Plan 4 adds tracking. Add the comment `// shortcut: Accept only opens Google Maps to the first stop; tracking, notifications and per-leg flow arrive in Plan 4`.
- [ ] **Step 4: Run.** `flutter test && flutter analyze`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(app): plan overview with map, timeline, coverage, swap`

---

### Task 6: CI-built APK and key setup guide

**Files:**
- Create: `.github/workflows/android.yml`, `docs/setup/google-maps-key.md`

**Interfaces:**
- Consumes: the dev keystore SHA-1 (Task 1) and all tests.

- [ ] **Step 1: Write the workflow.**
  - Triggers: `push` to any branch, plus `workflow_dispatch`.
  - Runs on `ubuntu-latest`, Java 17 (temurin), and `subosito/flutter-action@v2` pinned to `flutter-version: 3.50.1`.
  - Steps:
    - `dart test` in `packages/planner`;
    - `flutter test` in `app`;
    - `flutter build apk --release --dart-define=MAPS_API_KEY=${{ secrets.MAPS_API_KEY }} --dart-define=CERT_SHA1=<dev SHA-1>`, with env `MAPS_API_KEY: ${{ secrets.MAPS_API_KEY }}`;
    - upload `app/build/app/outputs/flutter-apk/app-release.apk` as the artifact `muslim-traveller-apk`.
  - If the secret is empty, the build still succeeds (map tiles and search will fail at runtime). Add a warning step when `MAPS_API_KEY` is empty.
- [ ] **Step 2: Write `docs/setup/google-maps-key.md`.** These are Haris's steps, in plain language:
  1. Create a Google Cloud project and enable billing.
  2. Enable **Maps SDK for Android**, **Routes API** and **Places API (New)**.
  3. Create an API key.
  4. Restrict it to Android apps: package `com.muslimtraveller.app` and SHA-1 `<dev SHA-1>`.
  5. Restrict it to those three APIs.
  6. Set a daily quota cap on Routes and Places, and a budget alert (e.g. $10).
  7. Add the key in GitHub → repo Settings → Secrets and variables → Actions → New secret `MAPS_API_KEY`.
  8. Re-run the workflow, download `muslim-traveller-apk` from the run's Artifacts, and install it on the phone (allow "install unknown apps").
- [ ] **Step 3: Verify.**
  - Run locally: `dart test` (planner), `flutter test` (app), and `flutter build apk --release` with `--dart-define=CERT_SHA1=<dev SHA-1>`. All pass.
  - Validate the workflow's YAML: `python3 -c "import yaml,sys;yaml.safe_load(open('.github/workflows/android.yml'))"`.
- [ ] **Step 4: Commit.** `ci: build android apk; docs: google maps key setup`. Pushing a workflow file needs the `workflow` scope. If the push is refused, report it and leave the file committed locally for Haris to add through GitHub's web editor.
