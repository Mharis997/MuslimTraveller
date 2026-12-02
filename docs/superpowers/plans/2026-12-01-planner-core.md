# Planner Core Implementation Plan (Plan 1 of 6)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pure-Dart package `planner` that takes a trip request and returns a plan with prayer stops. The plan guarantees that every prayer window during the drive is covered by a stop, by the destination, or is explicitly flagged as at risk.

**Architecture:** No Flutter and no network calls. Google Routes and Places sit behind two abstract ports (`RouteProvider`, `PlaceSearch`), and prayer windows sit behind `WindowSource`. Tests use fakes; the real Google adapters come in Plan 3. Every time value is a UTC `DateTime`.

**Tech Stack:** Dart SDK 3.x, `adhan_dart: ^2.0.2`, `test`.

**Spec:** `docs/superpowers/specs/2026-12-01-muslim-trip-planner-design.md` (§6 is the source of truth for this plan)

### Plan series (later plans written after this one ships)
1. **Planner core** ← this plan
2. Flutter app shell: onboarding, settings, Edit → Plan overview map → Accept, local DB
3. Firebase backend: Auth, App Check, Routes/Places proxy, quota, Remote Config + Google adapters for the ports
4. Trip execution: Android foreground tracking service, notifications, Maps intent, arrival/departure, live stats, in-trip re-plan, report + PDF
5. Travel dua: CompanionDeviceManager, CarConnection, audio playback
6. Billing + Play release: RevenueCat, paywall, Play declarations, internal testing track

## Global Constraints

- Repo root: `/home/user/muslimtraveller` (git, GitHub `Mharis997/MuslimTraveller`). This package: `packages/planner/`.
- All `DateTime`s crossing any public API are UTC (`isUtc == true`). Display conversion is the app's job.
- Defaults (spec §6): prayer stop dwell 20 min; combined stop dwell 25 min; arrival safety margin 15 min; target = window start + 10 min; mosque detour cap 15 min; reuse radius 500 m; timeline sample interval 5 min; Isha deadline = Fajr (option: Islamic midnight).
- Combining defaults: off for Hanafi, on for all others. Pairs: Dhuhr+Asr, Maghrib+Isha.
- Fallback when no mosque is found: a `prayerStop` at a fuel station or rest area, with a notice. Otherwise mark the prayer `atRisk`.
- Search queries sent to `PlaceSearch`: `"mosque"`, then `"gas station"` for the fallback.
- **Anti-goal:** `NoPrayerAtRisk` must never be returned if any prayer is uncovered, a provider call failed, or the iteration cap was hit.

## Review Focus

1. **Provider failure mid-plan** (network or quota): the expected behaviour is that `plan()` throws `PlannerException` and never returns `NoPrayerAtRisk`. Test in Task 5.
2. **Trips longer than 24 h**: the same prayer occurs twice (two Dhuhrs), and each needs its own coverage. Test in Task 2 (windows) and Task 4 (planner).
3. **Polar or high-latitude summer** (Oslo, Tromsø in June): no NaN or out-of-order windows; Isha is defined. Test in Task 2.
4. **Departure in the past or origin == destination**: the first is clamped to now; the second throws `PlannerException('origin equals destination')`. Test in Task 5.
5. **Iteration cap reached** (inserting a stop keeps pushing the next prayer out): the plan is returned with `atRisk` coverage, not an infinite loop. Test in Task 4.

---

### Task 1: Scaffold, models, timeline

**Files:**
- Create: `packages/planner/pubspec.yaml`, `packages/planner/lib/planner.dart` (exports), `packages/planner/lib/src/models.dart`, `packages/planner/lib/src/timeline.dart`, `packages/planner/lib/src/ports.dart`
- Test: `packages/planner/test/timeline_test.dart`
- Create: `.gitignore` at repo root (Dart defaults)

**Interfaces — Produces:**
```dart
// models.dart
class LatLng { final double lat, lng; const LatLng(this.lat, this.lng); }
double distanceMeters(LatLng a, LatLng b); // haversine
enum Prayer { fajr, dhuhr, asr, maghrib, isha }
enum StopType { mosque, tea, fuel, prayerStop }
class PlaceCandidate { final String placeId, name; final LatLng location; final double? rating; final Duration detour; }
class Stop { final String id; final StopType type; final String name; final LatLng location;
  final Duration dwell; final List<Prayer> covers; final List<PlaceCandidate> alternatives; final bool userAdded;
  Stop copyWith({Duration? dwell, List<Prayer>? covers}); }
class TripRequest { final LatLng origin, destination; final DateTime departure; final List<Stop> userStops; final Set<Prayer> alreadyPrayed; }
// ports.dart
class Leg { final List<LatLng> points; final Duration duration; final int distanceMeters; }
class RouteResult { final List<Leg> legs; } // legs.length == via.length + 1
abstract class RouteProvider { Future<RouteResult> route(LatLng origin, LatLng destination, List<LatLng> via, DateTime departureUtc); }
abstract class PlaceSearch {
  Future<List<PlaceCandidate>> alongRoute(String query, List<LatLng> polyline, LatLng near);
  Future<List<PlaceCandidate>> near(String query, LatLng at, int radiusMeters); }
// timeline.dart
class Timeline {
  Timeline(RouteResult route, List<Stop> stops, DateTime departureUtc); // stops.length == legs.length - 1
  DateTime get departure; DateTime get arrival;
  DateTime arrivalAt(int stopIndex); DateTime departureFrom(int stopIndex);
  LatLng positionAt(DateTime t);       // clamped to [departure, arrival]; during a dwell = stop location
  DateTime timeAtNearest(LatLng p);    // time the vehicle passes the polyline point nearest p
  List<LatLng> get polyline; }
```

- [ ] **Step 1: Install the Dart SDK** if `dart --version` fails. Download the latest stable Linux x64 zip from `https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-linux-x64-release.zip`, unzip it to `/opt/dart-sdk`, and add `/opt/dart-sdk/bin` to PATH. Expected: `dart --version` prints `3.x`.
- [ ] **Step 2: Scaffold the package.** From the repo root run `dart create -t package packages/planner`. Delete the template files and add `adhan_dart: ^2.0.2` and dev `test`. Expected: `dart pub get` succeeds.
- [ ] **Step 3: Write the failing tests** in `timeline_test.dart`. Use a 2-leg route: A→B is 60 min, B→C is 60 min, with a 20-min stop at B. Departure is `2026-06-01T11:00Z`.
  - `arrivalAt(0) == 12:00Z`, `departureFrom(0) == 12:20Z`, `arrival == 13:20Z`
  - `positionAt(12:10Z) == B`; `positionAt(11:30Z)` is within 1 m of the midpoint of leg A→B (interpolated along points by time fraction)
  - `positionAt(10:00Z) == A` (clamped)
  - `timeAtNearest(point 3/4 along leg 2) == 13:05Z` (±1 min)
- [ ] **Step 4:** Run `dart test test/timeline_test.dart`. Expected: FAIL (types missing).
- [ ] **Step 5: Implement** `models.dart`, `ports.dart` and `timeline.dart`. Within a leg, interpolate linearly by time against cumulative point distance (shortcut: assumes constant speed per leg; replace with per-step durations if Routes gives them in Plan 3).
- [ ] **Step 6:** Run `dart test`. Expected: PASS.
- [ ] **Step 7: Commit:** `git add -A && git commit -m "feat(planner): models, ports, timeline"`

---

### Task 2: Prayer windows along a moving timeline

**Files:**
- Create: `packages/planner/lib/src/windows.dart`
- Test: `packages/planner/test/windows_test.dart`

**Interfaces:**
- Consumes: `Timeline`, `LatLng`, `Prayer`
- Produces:
```dart
class PrayerWindow { final Prayer prayer; final DateTime start, end; } // UTC, start < end
enum IshaDeadline { fajr, midnight }
abstract class WindowSource {
  PrayerWindow? windowAt(LatLng at, DateTime t); // window containing t, or null (e.g. sunrise→dhuhr)
  Iterable<DateTime> startsBetween(LatLng at, DateTime from, DateTime to) => const []; // window starts in [from, to) at `at`
}
class AdhanWindowSource implements WindowSource {
  AdhanWindowSource(CalculationParameters params, {IshaDeadline ishaDeadline = IshaDeadline.fajr}); }
class FixedWindowSource implements WindowSource { FixedWindowSource(List<PrayerWindow> windows); } // test helper, exported
List<PrayerWindow> windowsAlong(Timeline t, WindowSource src, {Duration step = const Duration(minutes: 5)});
```

- [ ] **Step 1: Write the failing tests.**
  - `fixed_source_merges_samples`: an 11:00→19:00 timeline with fixed windows Dhuhr 12–15, Asr 15–18, Maghrib 18–19:30 → exactly those 3 windows, in order.
  - `multi_day_trip_has_two_dhuhrs`: a 30 h timeline with AdhanWindowSource at Karachi coordinates (24.86, 67.01) → two `Prayer.dhuhr` windows whose start times are about 24 h apart.
  - `high_latitude_summer_is_sane`: Oslo (59.91, 10.75), 2026-06-21, MWL + `HighLatitudeRule.recommended` → over a 24 h timeline, Isha and Fajr windows exist, every window has `start < end`, and windows do not overlap.
  - `polar_day_resolves`: Tromsø (69.65, 18.96), 2026-06-21, `polarCircleResolution = aqrabYaum` → no exception, all 5 prayers present over 24 h.
  - `westward_drive_shifts_maghrib`: a timeline moving 15° of longitude west around sunset → the Maghrib start is later than the Maghrib computed at the origin.
- [ ] **Step 2:** Run `dart test test/windows_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `AdhanWindowSource.windowAt`: compute `PrayerTimes` for the UTC dates d−1, d and d+1 at `at` (this avoids needing time zones). Build the windows Fajr→sunrise, Dhuhr→Asr, Asr→Maghrib, Maghrib→Isha, and Isha→next Fajr (or →Islamic midnight from `SunnahTimes`). Return the window that contains `t`.
  - `windowsAlong`: sample from departure to arrival every `step`. Merge consecutive samples that share a prayer and whose starts are within 30 min into one window: take `start` from the first sample and `end` from the last. Two samples of the same prayer whose starts are ≥ 12 h apart are separate windows.
- [ ] **Step 4:** Run `dart test`. Expected: PASS.
- [ ] **Step 5: Commit:** `git commit -am "feat(planner): prayer windows along route"`

---

### Task 3: Settings and country defaults

**Files:**
- Create: `packages/planner/lib/src/settings.dart`
- Test: `packages/planner/test/settings_test.dart`

**Interfaces — Produces:**
```dart
enum Madhab2 { hanafi, shafii, maliki, hanbali } // named to avoid clash with adhan's Madhab
class PlannerSettings { final CalculationParameters params; final Madhab2 madhab; final bool combine;
  final Duration prayerDwell, combinedDwell, margin, detourCap; final IshaDeadline ishaDeadline; }
CalculationParameters methodForCountry(String iso2); // unknown → muslimWorldLeague
PlannerSettings defaultSettings({required String countryIso2, required Madhab2 madhab, double? lat, double? lng});
```

- [ ] **Step 1: Write the failing tests.**
  - `methodForCountry('PK')` and `('IN')` → Karachi Fajr angle 18 / Isha angle 18
  - `('US')` → moonsightingCommittee
  - `('SA')` → ummAlQura (Isha interval 90)
  - `('TR')` → turkiye
  - `('ZZ')` → MWL
  - `defaultSettings(madhab: hanafi).combine == false` and `params.madhab == Madhab.hanafi`; for shafii, `combine == true`
  - defaults equal 20/25/15/15 min
  - with `lat: 59.9`, `params.highLatitudeRule == HighLatitudeRule.recommended(...)` and `polarCircleResolution == aqrabYaum`
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement** with a `const Map<String, CalculationParameters Function()>` table. Required minimum: PK, IN, BD, AF → karachi; US, CA, GB → moonsightingCommittee; SA, YE → ummAlQura; AE → dubai; QA, BH → qatar; KW → kuwait; EG, SD, LY, SY, LB, IQ → egyptian; TR → turkiye; MY, BN → singapore; ID → indonesian; SG → singapore; IR → tehran; FR → france; RU → russia; MA → morocco; DZ → algerian; TN → tunisia; JO → jordan; PT → portugal. All others → MWL.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5: Commit:** `git commit -am "feat(planner): settings and country defaults"`

---

### Task 4: The planner

**Files:**
- Create: `packages/planner/lib/src/planner.dart`
- Test: `packages/planner/test/planner_test.dart`, `packages/planner/test/fakes.dart`

**Interfaces:**
- Consumes: everything from Tasks 1–3
- Produces:
```dart
enum CoverageKind { stop, destination, alreadyPrayed, atRisk }
class PrayerCoverage { final PrayerWindow window; final CoverageKind kind; final int? stopIndex; final String? reason; }
sealed class PlanResult {}
class NoPrayerAtRisk extends PlanResult {}
class Planned extends PlanResult { final List<Stop> stops; final RouteResult route; final Timeline timeline;
  final List<PrayerCoverage> coverage; final List<String> notices; }
class PlannerException implements Exception { final String message; }
class TripPlanner {
  TripPlanner(RouteProvider routes, PlaceSearch places, WindowSource windows, PlannerSettings settings,
      {DateTime Function()? now, int maxIterations = 10});
  Future<PlanResult> plan(TripRequest req); }
```
- `fakes.dart`:
  - `StraightRouteProvider`: straight line between points at 60 km/h, 10 points per leg, and it counts calls.
  - `FakePlaceSearch`: a configurable list of mosques and gas stations, each returned by `alongRoute` and `near` within 2 km of `near`/`at`; `throwOn` flag.

- [ ] **Step 1: Write the failing tests** (all use `FixedWindowSource` unless stated otherwise). These are Haris's example and the spec §10 cases:
  - `haris_example_hanafi`: depart 11:00 with 7 h 20 min of driving. Two 20-min stops bring the final arrival to 19:00. Windows: Dhuhr 12–15, Asr 15–18, Maghrib 18–19:30, `combine=false`, one mosque near each target point. Expect `Planned` with 2 mosque stops: the first arrives in [12:00, 14:25] and covers `[dhuhr]`; the second arrives in [15:00, 17:25] and covers `[asr]`. Maghrib coverage is `destination`, and `timeline.arrival == 19:00`.
  - `haris_example_combined`: same as above with `combine=true` → 1 mosque stop covering `[dhuhr, asr]` with dwell 25 min, inside the Dhuhr window.
  - `late_arrival_adds_maghrib_stop`: the drive ends at 19:20, inside the 15-min margin of Maghrib's end → a Maghrib stop is added.
  - `no_risk_returns_NoPrayerAtRisk`: a 13:00–14:30 drive with Dhuhr 12–15 → `NoPrayerAtRisk`.
  - `already_prayed_skips_current`: depart 12:30 with `alreadyPrayed {dhuhr}` and arrive 14:59 → `NoPrayerAtRisk`.
  - `user_tea_stop_reused`: a user tea stop at 13:00 within 500 m of a mosque (the `near` fake returns it) → no new stop; the tea stop covers `[dhuhr]` with dwell +20 min.
  - `no_mosque_falls_back_to_gas_station`: no mosques, gas stations available → a `StopType.prayerStop` with a notice containing `"No mosque on route for Asr"`.
  - `nothing_found_is_atRisk`: no places at all → `Planned` with Asr coverage `atRisk`, never `NoPrayerAtRisk`.
  - `night_drive_crosses_fajr`: windows Isha 20:00–04:30 and Fajr 04:30–06:00, drive 22:00–07:00 → Isha and Fajr each covered.
  - `multi_day_two_dhuhrs` (Review Focus 2): a 30 h drive with AdhanWindowSource → two separate Dhuhr coverages, each `stop` or `destination`.
  - `iteration_cap_marks_atRisk` (Review Focus 5): `maxIterations: 1` with 2 needed stops → returns `Planned` with the second prayer `atRisk`.
- [ ] **Step 2:** Run `dart test test/planner_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement `TripPlanner.plan`.** The algorithm is spec §6 step 3. These rules are not implied by the tests:
  ```
  stops = req.userStops; route = routes.route(...); tl = Timeline(...)
  loop up to maxIterations:
    windows = windowsAlong(tl, src) minus alreadyPrayed windows that started ≤ departure
    first uncovered window w (in time order) where coverageOf(w) is null:
      destination if tl.arrival >= w.start && tl.arrival + margin <= w.end
      stop i      if stops[i].covers contains w.prayer and arrivalAt(i) in [w.start, w.end - dwell]
    none uncovered → break
    if combine && paired prayer has a stop s whose arrival lies in either window → s.covers += prayer, dwell = combinedDwell, re-time, continue
    if a user stop lies in w and places.near('mosque', loc, 500) non-empty → extend it, continue
    target = clamp(max(w.start, departure) + 10min, ≤ w.end - dwell - margin); if target < max(w.start, departure) → atRisk
    cands = places.alongRoute('mosque', tl.polyline, tl.positionAt(target))
            filtered: detour <= detourCap and estimated arrival (timeAtNearest + detour/2) within [w.start, w.end - dwell - margin]
            sorted: |eta - target|, detour, -rating → take best, keep top 3 as alternatives
    else gas-station fallback (same filter) as prayerStop + notice; else mark atRisk
    insert stop ordered by timeAtNearest, re-route, rebuild tl
  final pass: recompute coverage for every window on the final tl (atRisk if not destination/stop/alreadyPrayed)
  return NoPrayerAtRisk iff no stop was inserted or extended AND every coverage is destination/alreadyPrayed
  ```
  An `atRisk` mark persists across iterations, so the loop does not retry that window.
- [ ] **Step 4:** Run `dart test`. Expected: PASS.
- [ ] **Step 5: Commit:** `git commit -am "feat(planner): prayer-stop planner"`

---

### Task 5: Validation, failure safety, re-plan diff

**Files:**
- Modify: `packages/planner/lib/src/planner.dart`
- Create: `packages/planner/lib/src/diff.dart`
- Test: `packages/planner/test/safety_test.dart`, `packages/planner/test/diff_test.dart`

**Interfaces — Produces:**
```dart
List<String> diffNotices(Planned? before, PlanResult after);
// e.g. "Adding Tea break pushes arrival past Maghrib; added Masjid Y"
//      "Removed stop Masjid Y (no longer needed)"
//      "Asr is now at risk: <reason>"
```

- [ ] **Step 1: Write the failing tests.**
  - `provider_error_throws` (Review Focus 1): `FakePlaceSearch.throwOn=true` → `plan()` throws `PlannerException`. The same holds for `RouteProvider` throwing.
  - `origin_equals_destination_throws` (Review Focus 4): origin == destination (< 50 m) → throws `PlannerException('origin equals destination')`.
  - `past_departure_clamped` (Review Focus 4): departure = now − 2 h → the timeline departure equals the injected `now()`.
  - `tea_break_pushes_maghrib_notice`: plan A (arrive 19:00, Maghrib at destination) vs plan B (same plus a 45 min tea break, so a Maghrib stop is added) → `diffNotices(A, B)` contains a string matching `RegExp(r'Tea.*Maghrib')`.
  - `removed_stop_notice`: a stop present before and absent after → a notice contains `"Removed stop"`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** Wrap provider calls so that any exception rethrows as `PlannerException(cause.toString())`. Validate at the top of `plan()`. Implement `diffNotices` by comparing stops by `placeId`/`id` and coverage kind per prayer.
- [ ] **Step 4:** Run `dart test && dart analyze`. Expected: all tests pass, no analyzer errors.
- [ ] **Step 5: Commit:** `git commit -am "feat(planner): validation, failure safety, diff notices"`
