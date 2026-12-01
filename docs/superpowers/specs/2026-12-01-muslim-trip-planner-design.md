# Muslim Trip Planner — Design

Date: 2026-12-01 · Status: draft for approval · Working name: **Musafir** (placeholder)

## 1. Intent

A road-trip planner for Muslims that makes sure no prayer becomes qaza on the way. It works out which prayers fall during the drive and inserts mosque stops at the right times. It also handles tea and fuel breaks, guides the driver leg by leg through Google Maps, tracks progress, and produces a full trip report at the end. The travel dua plays automatically when the phone connects to the car.

Published on Google Play for a worldwide audience. Funded by freemium (X free trips/month, then subscription).

## 2. Goals, non-goals, anti-goals

**Goals (v1)**
- Plan a drive so every obligatory prayer whose window falls in the trip can be prayed on time, either at a mosque stop or at the destination.
- The user can add tea or short breaks and fuel stops. The plan reacts and tells the user when a change puts a prayer at risk.
- Show the plan on a map, then accept or go back and edit.
- Guide the drive leg by leg: send a notification, launch Google Maps navigation, track progress, detect arrival, wait for "Start journey".
- Show a live stats screen and a final trip report.
- Play the travel dua automatically on Android Auto connection and when user-chosen Bluetooth devices connect.
- Worldwide from day one: correct prayer times in any country, including high latitudes.
- Freemium billing. API costs are protected behind a backend.

**Non-goals (v1)**
- iOS and CarPlay. They come later on the same codebase (see §11).
- Jamaat (iqamah) times. No worldwide source exists, so we plan against calculated prayer windows.
- An Android Auto screen app or an in-app turn-by-turn navigator. Google Maps does the navigation.
- Walking, transit and flights. Driving only.

**Anti-goals: the app fails if any of these happen, even if it works technically**
- It tells the user "no prayer will be missed" and a prayer is missed because of a planning bug. Planner correctness is the product.
- It distracts the driver: dense screens, ads, or prompts that need attention while moving.
- Google Maps bills run away because the API key leaked or a re-plan loop ran unchecked.
- It silently sends location history to a server.

## 3. Constraints

- **Google Places has no prayer times.** It is used only to find mosques, fuel stations and cafés.
- **Google Maps (the navigation app) does not share ETA or progress with other apps.** Our app tracks GPS itself in a foreground service.
- **The Google Maps navigation intent takes one destination.** We launch it once per leg, which fits the leg-by-leg flow.
- **Google Maps Platform terms** allow caching only place IDs, plus coordinates for up to 30 days. Other place content (names etc.) cannot be cached.
- **Play Store policy:** background location needs a permissions declaration plus a demo video. Foreground-service type `location` needs a declaration. Notification, Bluetooth and exact-alarm permissions must each be justified. A Data Safety form and a privacy policy URL are required.
- **Android 12+ blocks starting a foreground service from the background.** Apps associated with a device through Companion Device Manager are exempt. The dua feature relies on that exemption (§7).

## 4. Approaches considered

| | Approach | Verdict |
|---|---|---|
| A | Native Kotlin + Firebase | Best fit for Android-only work. Rejected because iOS is planned, and the screens would have to be rebuilt. |
| **B** | **Flutter + Firebase, with native Android modules for car, Bluetooth and tracking** | **Chosen.** One codebase for UI, planner, billing and reports. The native pieces would be needed under any stack. iOS later adds only its own native module. |
| C | React Native / Expo + Firebase | Same trade-off as B, but long-running background work is weaker and it needs more custom native modules. |

Haris picked: Android first for build and testing, iOS later, Flutter.

## 5. Architecture

```
Flutter app (Dart)
 ├─ Planner (pure Dart, unit-tested)  ← prayer times via adhan_dart
 ├─ UI: Edit → Plan overview (map) → Trip live → Arrived → Report
 ├─ Local DB (drift/sqlite): settings, trips, GPS track, report data
 ├─ google_maps_flutter: map display (Android key, app-restricted)
 ├─ RevenueCat SDK: subscription + entitlement
 └─ Platform channel → Android native (Kotlin)
      ├─ TripTrackingService (foreground service, type=location)
      ├─ DuaService: CompanionDeviceManager + CarConnection + audio playback
      └─ Notifications (ongoing progress, arrival, alerts)

Firebase backend
 ├─ Auth: Google Sign-In (required before first plan; ties quota + subscription)
 ├─ App Check (Play Integrity): only the genuine app can call functions
 ├─ Cloud Functions (2nd gen): thin proxy to Routes API + Places API (New)
 │    • holds server API key  • enforces quota  • rate-limits re-plans
 ├─ Firestore: users/{uid} {planSessionsThisMonth, …}
 └─ Remote Config: freeTripsPerMonth, re-plan caps, defaults
```

**Planning runs on the device.** The backend only proxies Google APIs and enforces quota. Location tracks and trip history stay on the device.

### Quota model
- A **plan session** is opened when the user taps "Plan" for a new trip. Opening a session counts as one trip against the free allowance.
- A session allows up to N Google calls (Remote Config, initial 40) for edits and re-plans, and lasts until the trip completes or 48 h pass.
- Free tier: `freeTripsPerMonth` (initial 5). Subscribers are unlimited sessions, still with per-session call caps.
- Subscription runs through RevenueCat. Monthly and yearly products are set in the Play Console. Prices are left to Haris.

## 6. Planner (core logic)

All times are UTC instants internally. Display uses the device time zone, which Android updates while crossing zones.

**Inputs:** origin, destination, departure time (default now), ordered user stops (tea/break or fuel, each with a duration), settings, and a pre-trip checkbox "already prayed: <current prayer>".

**Settings, defaulted at onboarding:**
- Calculation method: from a country → method table, using the origin country from Android's built-in Geocoder. For example Pakistan/India → Karachi, North America → ISNA, Gulf → Umm al-Qura, Europe → MWL. The user can override.
- Madhab: Hanafi vs Shafi'i/Maliki/Hanbali. This sets the Asr shadow factor and whether combining is allowed by default.
- Combine prayers while travelling (jam'): on by default for non-Hanafi, off for Hanafi. The user can toggle it.
- High-latitude rule: `HighLatitudeRule.recommended(coords)` from adhan.
- Prayer stop duration: 20 min (25 min when combining). Arrival safety margin: 15 min.
- Isha deadline: Fajr by default, with an option for Islamic midnight.

**Prayer windows:** Fajr → sunrise, Dhuhr → Asr, Asr → Maghrib, Maghrib → Isha, Isha → deadline. Each window is computed at the position where the vehicle is at that moment. The planner samples the route timeline every 5 min, computes times at each sampled position, and takes the window that contains each sample.

**Algorithm:**
1. Get the route from origin through the user stops to the destination (Routes API, traffic-aware, departure time). This yields a timeline of position against time, including dwell time at each stop.
2. List prayer windows overlapping [departure, arrival]. Skip the current prayer if it is marked as already prayed.
3. Walk the windows in time order. For each prayer:
   - If arrival + margin falls inside the window, it can be prayed at the destination. No stop is needed.
   - If an existing stop (user break or earlier mosque stop) falls inside the window at a mosque, or within 500 m of one, reuse it and extend its duration.
   - If combining is on and the paired prayer (Dhuhr+Asr, Maghrib+Isha) already has a stop, or can share one, plan one combined stop that lands inside either window.
   - Otherwise a stop is needed. Find the route position at the target time (window start + 10 min, capped at window end − stop duration − margin). Search for mosques along the route near that position with Places Text Search "mosque" and `searchAlongRouteParameters`. Rank by fit to the target time, then detour time, then rating. Keep the top 3 as swappable alternatives.
   - If no mosque is found within the window with a detour ≤ 15 min, insert a generic "Prayer stop" at the nearest fuel station or rest area on route. Tell the user: "No mosque on route for Asr — planned a prayer stop at <place>."
   - Insert the stop, re-compute the route, rebuild the timeline, and continue with the next prayer (later times have shifted).
4. Final check: re-verify every window against the final timeline. If any prayer is still at risk, mark it red and explain why.
5. Outcome:
   - Stops were added: show the overview map. Markers: start, destination, mosque, tea, fuel, prayer stop. Show the route polyline, a timeline list, and Accept / Edit.
   - No prayer is at risk and no stops were needed: show "No prayer will be missed, in sha Allah" and return to the Edit page. Per Haris's decision there is no "start trip anyway" option, even when the user has added tea or fuel stops.

**Re-plan triggers:**
- In the editor: any change to stops, time or route re-runs the planner. If it adds, moves or removes prayer stops, show a diff notice (e.g. "Adding a tea break at X pushes arrival past Maghrib; added Masjid Y").
- During the trip: every 10 min, and on route deviation or a large delay, re-estimate ETA to the next stop. If the projected arrival misses the stop's prayer window (minus margin), notify "Asr at risk" and offer a one-tap re-plan to a nearer mosque. Re-plans count against the session's call cap.

## 7. Trip execution

1. **Accept:** create the trip record and start `TripTrackingService` (foreground, ongoing notification with a progress bar). Notify "Driving from <current point> to <next stop name>". Launch `google.navigation:q=<lat>,<lng>&mode=d`.
2. **Tracking:** GPS every 5–10 s. Progress is distance along the leg's polyline. The ETA is the last Routes ETA adjusted by actual progress. The app screen (on reopen) shows trip start time, leg start, elapsed time, distance covered and remaining, ETA to the next stop and to the destination, the next prayer deadline, and per-leg and overall progress bars.
3. **Arrival:** within 150 m of the stop and speed < 5 km/h for 60 s. Record arrival time and show "Arrived at <Masjid name>" (heads-up notification and in-app screen) with a **Start journey** button. If the user drives > 300 m away without tapping, record departure automatically and prompt to continue.
4. **Start journey:** record departure and repeat step 1 for the next leg. Tea and fuel stops behave the same way.
5. **Destination:** notify "Trip completed", stop the service, and generate the report.

**Report** (saved locally; shareable as PDF):
- Trip: origin, destination, planned vs actual start and end, total duration, driving time vs stopped time, distance, and a map of the actual track.
- Per stop: name, type, address and coordinates, planned vs actual arrival and departure, time spent, and which prayer(s) it covered.
- Prayer summary: each prayer in the trip window, where it was planned, and whether the stop was reached inside its window. The app cannot know whether the user actually prayed, so the report shows "reached in time", not "prayed".

## 8. Travel dua auto-play (Android)

- **Audio:** one bundled travel-dua recitation (Arabic), recording supplied by Haris, who holds the rights. A placeholder is used until the file is added at `assets/audio/travel_dua.*`, with transliteration and translation shown on screen. Played once per connection event, with no repeat within 30 min. Uses transient audio focus with ducking, through the media stream, so it reaches car speakers.
- **Chosen Bluetooth devices:** in Settings → "Play dua on these devices", the user links devices through **CompanionDeviceManager** (the system device picker). On Android 12+ the app is notified when the device appears or connects even if the app is closed, and CDM association exempts it from the background foreground-service restriction. On Android 8–11, fall back to a manifest receiver for `BluetoothDevice.ACTION_ACL_CONNECTED` filtered to the saved addresses.
- **Android Auto:** detected with `androidx.car.app.connection.CarConnection` (projection state) whenever the app process is alive (during trips, or while the app runs). If the app is closed, Android Auto cannot wake it directly. Onboarding therefore asks the user to also link the car's Bluetooth head unit, which Android Auto (wired or wireless) connects alongside.
- Toggle: on/off, with a "play on trip start" option.

## 9. Screens

1. Onboarding: sign-in, location permission, method and madhab, notifications, dua device linking (skippable).
2. Edit trip: origin (current location default), destination, departure time, add tea/break or fuel stop (search or "suggest along route"), already-prayed checkbox, Plan button.
3. Plan overview: map with markers, timeline, prayer coverage list, swap a mosque from the alternatives, Accept / Edit.
4. Trip live: stats and progress bars. Large, glanceable text. Nothing interactive while moving except "Open Maps".
5. Arrived: stop name, time arrived, prayer due, Start journey.
6. Report: summary, per-stop table, map, share PDF.
7. History, Settings, Paywall.

v1 ships in English with strings externalised (Flutter intl) and RTL-safe layouts. More languages come later.

## 10. Testing

- **Planner:** pure Dart unit tests on a synthetic route timeline, without network calls. Required cases:
  - Haris's example (11:00→19:00, Dhuhr 12–15, Asr 15–18, Maghrib 18–19:30): a Dhuhr stop and an Asr stop, Maghrib prayed at the destination. With combining on, a single Dhuhr+Asr stop. Arriving at 19:20 (inside the margin) adds a Maghrib stop.
  - A night drive crossing Fajr.
  - A high-latitude summer date.
  - A trip crossing time zones.
  - A user break that pushes a prayer out of its window.
  - No mosque found on the route.
- **Tracking:** Android emulator GPX route playback and mock locations to check progress, arrival detection, auto-departure and notifications.
- **Dua:** a real device with a Bluetooth speaker and a car or Android Auto Desktop Head Unit.
- **Distribution:** Play Console internal testing track, then closed testing. New personal developer accounts need 12 testers for 14 days before production access.

## 11. Later (iOS)

The same Flutter app with an iOS native module: background location, an App Intent "Play Travel Dua" plus a guided Shortcuts automation for CarPlay and Bluetooth connection (iOS cannot wake an app on connect by itself), and in-trip detection through `AVAudioSession` route changes. RevenueCat already covers the App Store.

## 12. Open questions for Haris

Resolved:
1. No prayer at risk → message, then back to Edit (no start-anyway option).
2. Travel dua recording → supplied by Haris.

## 13. Left to the builder

Package choices within the stack, state management, map styling, exact ranking weights, polling intervals within reason, PDF layout, icons, and the country → method table contents (from adhan's documented recommendations).
