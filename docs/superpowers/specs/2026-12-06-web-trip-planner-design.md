# Muslim Trip Planner — Web Edition — Design

Date: 2026-12-06 · Status: draft for approval · Replaces the Android-first direction of `2026-12-01-muslim-trip-planner-design.md`. The planner rules in §6 of that document still apply, except where this document changes them.

## 1. Intent

The product is a free webpage that plans a road trip so that no prayer becomes qaza.
- It works out which prayers fall during the drive and adds mosque stops at the right times. It also handles tea and fuel breaks.
- It shows the plan on a map and hands each leg to Google Maps for driving.
- While the page is open it shows trip progress, and at the end it gives a trip report.

It runs in the phone browser on Android and iPhone from a single link.

**Why (Haris):**
- one product for both phones;
- free to use;
- no Google Maps API setup, keys or billing.

## 2. Goals, non-goals, anti-goals

**Goals (v1)**
- Plan a drive so that every obligatory prayer whose window falls inside the trip can be prayed on time, either at a stop or at the destination. This keeps planner behaviour as it is today.
- The user can add tea and fuel stops. The plan reacts and explains any change it makes; these are the existing diff notices.
- Trips always start now: there is no departure-time picker (Haris's decision). Planning for a later departure is out of scope.
- An overview map with Accept, or Edit to change the trip. If no prayer is at risk, the page shows `No prayer will be missed, in sha Allah` and stays on Edit, with no option to start anyway.
- On Accept, Google Maps opens for each leg, one at a time. Back on the page the user sees progress and stats, presses "Arrived", then "Start journey" for the next leg, until a final "Trip completed".
- A detailed trip report covering times, stops, arrival and departure, dwell and locations. It is saved in the browser and can be printed or shared.
- Correct prayer times worldwide, including high latitudes. This is unchanged.
- Free for users, with no account and no payment.

**Non-goals (v1)**
- The travel dua. Removed by Haris.
- Notifications of any kind. Removed by Haris.
- Sign-in, a backend server, quotas and subscriptions. All removed.
- Play Store and App Store listings. It is a webpage only.
- Live-traffic ETAs. The free routing services have no traffic data (see §3).
- Navigation inside the app. Google Maps does the navigation.
- Walking, transit and flights.

**Anti-goals: the product fails if any of these happen, even if it technically works**
- It says "No prayer will be missed" or shows a prayer as covered when a prayer will actually be missed, or when planning failed. Every failure must end in `Couldn't plan the trip: <reason>`.
- It overloads the free public services it depends on, so that they block it for everyone. Requests stay low: debounced search, cached results, and a hard limit per plan.
- It sends the user's trip or location anywhere except the minimum each map service needs to answer the request.
- It distracts the driver: dense screens, or anything that needs input while moving.

## 3. Constraints

- **No Google Maps API.** Only free, keyless services, all of which were checked on 2026-12-06 and all of which allow requests from a webpage (CORS `*`):

| Need | Primary | Fallback | Fair-use limits to respect |
|---|---|---|---|
| Driving route | OSRM demo `router.project-osrm.org` | FOSSGIS OSRM `routing.openstreetmap.de` | Light use only, no bulk |
| Mosques and fuel stations | Overpass `overpass-api.de` | `maps.mail.ru` Overpass, then `overpass.kumi.systems` | On 2026-12-08 kumi served six-month-old data or database errors and failed live; mail.ru had current data. All are shared and can be slow |
| Place search (origin, destination, stops) | Photon `photon.komoot.io` | Nominatim | Nominatim allows 1 request per second and no type-ahead |
| Map display | OpenStreetMap tiles via `flutter_map`, with attribution | — | Low volume only; switch provider if usage grows |

- **No traffic data.** OSRM times assume free-flowing roads, so they come out optimistic. Ruling: `OsrmRouteProvider` multiplies every leg duration by **1.15** before returning it, so the planner package stays unchanged and every consumer (planner, trip screen ETAs) sees the same scaled times. The 15-minute arrival margin stays.
- **OpenStreetMap mosque coverage varies by country.** Where no mosque is tagged, the existing "Prayer stop" fallback to a fuel station still applies, with the notice "No mosque on route for <prayer> — planned a prayer stop at <place>".
- **What a browser can't do:**
  - No GPS once the page is in the background or the screen is locked. iPhone is the strictest.
  - No waking up on its own.
  - Tracking therefore only happens while the page is open, and arrival can always be confirmed by hand (§7).
- **Opening Google Maps from a webpage:** the link `https://www.google.com/maps/dir/?api=1&destination=<lat>,<lng>&travelmode=driving` opens the Google Maps app on Android and iPhone, or the Maps website if the app is missing. It needs no key and has no cost.
- **Running costs:** zero today, because hosting is GitHub Pages and the services are free and public. If the product grows, the public services will throttle it. The next step then is self-hosting OSRM and Overpass at roughly $20–60 a month. That is out of scope here, but the code must make the service URLs a one-line change.

## 4. Approaches considered

| | Approach | Verdict |
|---|---|---|
| **1** | **Flutter web, reusing the existing planner and screens. Only the Google adapters are swapped for the free services.** | **Chosen by Haris.** The planner and its 58 tests carry over unchanged, and so do most of the Plan 2 screens and controller. The cost is a slower first load on mobile (about 2–3 MB). |
| 2 | A plain web rewrite in TypeScript | Fastest-loading page, but the planner (the riskiest code) and all of its tests would be rewritten from scratch. |
| 3 | Flutter web plus a small caching server | Handles more users before throttling, but it is a server to run and pay for, against Haris's "no hassle". |

## 5. Architecture

```
Flutter web app (one page, hosted on GitHub Pages)
 ├─ packages/planner (unchanged)            ← prayer times via adhan_dart
 ├─ Adapters (replace app/lib/google/)
 │    ├─ OsrmRouteProvider  implements RouteProvider   (+ fallback URL, ×1.15 durations)
 │    ├─ OverpassPlaceSearch implements PlaceSearch    (mosque / fuel around a point, + fallback)
 │    └─ PhotonSearch       (free-text place search for the editor)
 ├─ UI: Onboarding → Edit → Overview (flutter_map) → Trip → Arrived → Report; History; Settings
 └─ Browser storage (shared_preferences on web = localStorage): settings, trips, reports
```

- There is no backend, no account and no keys. The repo can stay public because it holds no secrets.
- `PlaceSearch.alongRoute(query, polyline, near)` maps to an Overpass `around` query centred on `near`.
  - It uses a 5 km radius, widening to 15 km when that finds nothing.
  - Mosques are `amenity=place_of_worship` with `religion=muslim`. Fuel is `amenity=fuel`.
  - Detour stays the round trip from the nearest point on the route (the existing shortcut).
  - `near()` uses the same query with the given radius.
  - An empty result (`elements: []` with no `remark`) is a valid "nothing here" and returns `[]`, so the planner's prayer-stop fallback can work. A response carrying a `remark` (Overpass reports its own timeouts this way with HTTP 200), a non-200 status or malformed JSON throws and is never treated as empty.
  - Results are named from the OSM `name` tag. Unnamed places become "Mosque" or "Fuel station".
- **Limit per plan:** at most 40 network requests per tap on Plan, counting fallbacks. Going over it becomes `Couldn't plan the trip: Planning limit reached`. Overpass answers are cached in memory for the session, keyed by query, rounded point and radius.
- **Search:** debounced at 500 ms, minimum 3 characters, and biased to the user's position when known.

## 6. Planner

Unchanged from the 2026-12-01 design §6 and the merged planner package, with three exceptions:
- Route durations come from OSRM, multiplied by 1.15 in the adapter (§3). Departure is always now.
- "Search for mosques along the route" uses Overpass around the target point (§5), not Google Text Search.
- The R15 rule stays: a mosque the user swapped in from the alternatives is trusted as a mosque.

The outcome rules hold exactly as before:
- NoPrayerAtRisk shows the dialog and stays on Edit.
- Any error ends in `Failed` with `Couldn't plan the trip: <reason>`.
- A result is discarded if the trip or the settings changed while planning.

## 7. Trip execution (web)

1. **Accept** (the trip starts now): save the trip, open the Trip screen for leg 1, and offer **Open in Google Maps** to the leg's destination. Browsers block opening a page without a tap, so the user taps once per leg.
2. **Trip screen**, while open:
   - GPS through the browser's location API.
   - Shows trip start, leg start, time elapsed, distance done and remaining, ETA to the next stop and to the destination, the next prayer deadline, and per-leg and overall progress bars.
   - Large text, and only these buttons: Open in Google Maps, Arrived, End trip.
   - An optional "Keep screen on" uses the Screen Wake Lock API where the browser supports it.
3. **Prayer at risk** (a banner on the page, no notification): when the page is open and the projected arrival at the next prayer stop falls after its window minus the margin, a banner reads "<Prayer> at risk", with a **Re-plan** button. Re-plan works like this:
   - **Input:** origin = current GPS position, departure = now, destination unchanged. Tea and fuel stops not yet reached stay as user stops. Planner-chosen mosques and prayer stops not yet reached are dropped and searched for again.
   - **Reached = done (Haris's decision):** every prayer covered by a stop the user has already left (pressed Start journey) counts as done. It is passed to the planner as already prayed, which applies to windows still open now; closed windows are no longer part of the trip. The report still says "reached in time", never "prayed".
   - **Result:**
     - Planned → the overview shows the new plan for the rest of the trip; Accept continues the **same** trip record, with completed legs kept as they were.
     - NoPrayerAtRisk → the page shows `No prayer will be missed, in sha Allah` and the trip continues with the destination as the only remaining leg. Mid-drive, going back to Edit would abandon the trip, so this case does not stay on Edit (designer's call).
     - Failed → the banner shows `Couldn't plan the trip: <reason>` and the current plan stays in force. Nothing is changed silently.
4. **Arrival:**
   - It is detected automatically when, with the page open, the user is within 150 m of the stop and slower than 5 km/h for 60 s.
   - Otherwise the user taps **Arrived**.
   - The Arrived screen shows the stop name, arrival time, the prayer due and **Start journey**.
5. **Start journey:** records the departure and repeats from step 1 for the next leg. Tea and fuel stops work the same way.
6. **Destination:** "Trip completed" appears on the page, then the report.
7. **When the page is reopened** after being in the background: progress is recalculated from the current GPS fix and the clock. No GPS track is kept for the time the page was closed.

**Report** (saved in the browser, listed in History):
- Trip: origin, destination, planned vs actual start and end, total duration, driving vs stopped time, distance, and a map of the planned route.
- For each stop: name, type, coordinates, planned vs actual arrival and departure, dwell, and the prayers it covered.
- Prayer summary: "reached in time" or "late" per prayer stop, never "prayed".
- Print or PDF uses the browser's print. **Share** uses the Web Share API for text where the browser supports it, and copy-to-clipboard otherwise.

## 8. Screens

1. **Onboarding:** location permission (optional), country detection (reverse lookup through Photon or Nominatim), madhab, then Continue. If location is denied, the country falls back to Muslim World League, as today.
2. **Edit:** as in Plan 2, minus the departure date and time pickers (departure is always now). Search now uses Photon, and "suggest fuel along route" uses Overpass.
3. **Overview:** as in Plan 2, with flutter_map replacing Google Maps. Accept starts the trip; Edit goes back.
4. **Trip, Arrived and Report:** as in §7.
5. **History:** past trips and reports.
6. **Settings:** as in Plan 2, plus "Keep screen on".

English only in v1, with strings in `app/lib/strings.dart`.

The page is installable as a home-screen web app (manifest and icons). There is no offline mode beyond what the browser caches.

## 9. Delivery

- **Repo:** build on the Plan 2 branch (`feat/android-app-shell`), whose controller and screens are reused. PR #2 is closed as superseded, and the web work goes to `main` through its own PR.
- **Removed:**
  - `app/lib/google/` and its tests;
  - `docs/setup/google-maps-key.md`;
  - the APK workflow;
  - `google_maps_flutter`;
  - the Android key placeholder.
- **Kept:** the `android/` folder stays in the tree but is not built, so Android work can resume later.
- **CI:** on every push, run the planner and app tests and `flutter build web`. On `main`, deploy to GitHub Pages at `https://mharis997.github.io/MuslimTraveller/`.

## 10. Testing

- **Planner:** the existing tests, unchanged.
- **Adapters:** tests with a mocked HTTP client.
  - The OSRM request shape and the parsing of legs and geometry, with the 1.15 factor applied exactly once.
  - The fallback is used on timeout or an error status.
  - The Overpass query text and the parsing of nodes, ways and centres.
  - A missing name gets the default name. An empty result returns `[]`. A `remark`, a non-200 status or malformed JSON throws.
  - Photon parsing.
  - The limit per plan.
  - In-trip re-plan: reached stops become already-prayed, unreached planner stops are dropped, and NoRisk and Failed behave as in §7.3.
- **Widgets:** the existing Plan 2 tests, adapted, plus Trip, Arrived and Report with an injected clock and position.
- **Manual:**
  - Android Chrome and iPhone Safari, on a real drive or with simulated GPS.
  - Google Maps link hand-off and the return to the page.
  - Location denied.
  - A trip in a country with sparse mosque data.

## 11. Haris's decisions (2026-12-06)

- Webpage for Android and iPhone, Flutter web reusing the existing code.
- Removed: travel dua, notifications, Google Maps API, subscriptions.
- Free to use.
- During a trip re-plan, a reached prayer stop counts as done.
- Trips always start now; no future departures.

## 12. Calls made by the designer (Haris to check)

- Durations ×1.15 because there is no traffic data, applied in the OSRM adapter.
- A mid-trip re-plan that finds no risk continues the trip instead of returning to Edit; one that fails keeps the current plan.
- At most 40 requests per plan.
- Overpass radius 5 km, widening to 15 km.
- Hosted on GitHub Pages, so the repo stays public.
- `android/` is kept but not built. PR #2 is closed as superseded.
- Prayer at risk during a trip is a banner on the page with a Re-plan button.
- Arrival is confirmed by hand when GPS can't detect it.
- The report is shared through the browser's print and share functions. There is no generated PDF file.
- The page is installable to the home screen.

## 13. Left to the builder

- State management.
- The `flutter_map` tile layer configuration and attribution placement.
- Exact debounce and timeout values within reason.
- Icons and the manifest.
- The report layout.
- Which OSRM geometry format to use (polyline or polyline6), as long as each leg's points are extracted correctly.
