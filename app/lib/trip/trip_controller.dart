import 'package:flutter/foundation.dart';
import 'package:planner/planner.dart';

import '../google/google_api.dart';
import '../strings.dart';

class NamedPlace {
  final String name;
  final LatLng location;
  const NamedPlace(this.name, this.location);
}

sealed class PlanState {}

class Idle extends PlanState {}

class Planning extends PlanState {}

class NoRisk extends PlanState {}

class Failed extends PlanState {
  final String message;
  Failed(this.message);
}

class Done extends PlanState {
  final Planned plan;
  final List<String> notices;
  Done(this.plan, this.notices);
}

/// The user-facing text of any error; Google's own message when there is one.
String errorText(Object e) => switch (e) {
  GoogleApiException(:final message) => message,
  // The planner wraps provider errors in their toString().
  PlannerException(:final message) => message.replaceFirst(
    RegExp(r'^GoogleApiException\(\d+\): '),
    '',
  ),
  _ => '$e',
};

class TripController extends ChangeNotifier {
  TripController({
    required this.planner,
    required this.routes,
    required this.places,
    required this.searchText,
    required this.settings,
    DateTime Function()? now,
    this.locate,
  }) : now = now ?? (() => DateTime.now().toUtc()) {
    departure = this.now();
  }

  final TripPlanner Function() planner;
  final RouteProvider routes;
  final PlaceSearch places;
  final Future<List<PlaceCandidate>> Function(String text, {LatLng? near})
  searchText;
  final PlannerSettings Function() settings;
  final DateTime Function() now;

  /// The device position; null means don't look it up (tests).
  final Future<LatLng> Function()? locate;

  NamedPlace? _origin, _destination;
  late DateTime _departure;
  PlanState _state = Idle();
  PlanResult? _last; // for diffNotices
  int _ids = 0;
  int _rev = 0; // bumped by every input edit; a plan for older inputs is stale
  final List<Stop> userStops = [];
  final Set<Prayer> _prayed = {};
  DateTime? _prayedWindow; // start of the window open when a box was ticked

  @visibleForTesting
  PlanResult? get last => _last;

  /// Ticks for the window open now; they expire when that window closes.
  Set<Prayer> get alreadyPrayed {
    if (_prayed.isNotEmpty && _openWindow()?.start != _prayedWindow) {
      _prayed.clear();
    }
    return Set.unmodifiable(_prayed);
  }

  NamedPlace? get origin => _origin;
  // A new origin or destination is a new trip: no diff against the old plan.
  set origin(NamedPlace? v) => _input(() {
    _origin = v;
    _last = null;
  });
  NamedPlace? get destination => _destination;
  set destination(NamedPlace? v) => _input(() {
    _destination = v;
    _last = null;
  });

  /// UTC.
  DateTime get departure => _departure;
  set departure(DateTime v) => _input(() => _departure = v.toUtc());
  PlanState get state => _state;
  set state(PlanState v) => _edit(() => _state = v);

  void _edit(void Function() f) {
    f();
    notifyListeners();
  }

  void _input(void Function() f) {
    _rev++;
    if (state is Failed) state = Idle(); // the old error no longer applies
    _edit(f);
  }

  bool get canPlan =>
      origin != null && destination != null && state is! Planning;

  /// The prayer whose window is open now at the origin.
  Prayer? get currentPrayer => _openWindow()?.prayer;

  PrayerWindow? _openWindow() {
    final o = origin;
    if (o == null) return null;
    final s = settings();
    return AdhanWindowSource(
      s.params,
      ishaDeadline: s.ishaDeadline,
    ).windowAt(o.location, now());
  }

  /// The later prayer that may be prayed with [currentPrayer] (jam' taqdim).
  Prayer? get combinablePartner => !settings().combine
      ? null
      : switch (currentPrayer) {
          Prayer.dhuhr => Prayer.asr,
          Prayer.maghrib => Prayer.isha,
          _ => null,
        };

  /// Sets the origin to the device position; on any failure it stays null.
  Future<void> locateOrigin() async {
    final l = locate;
    if (l == null || origin != null) return;
    try {
      // locate bounds its own wait (see currentPosition).
      final at = await l();
      origin ??= NamedPlace(S.currentLocation, at);
    } catch (_) {} // denied or GPS off: the user searches instead
  }

  void setPrayed(Prayer p, bool v) => _input(() {
    alreadyPrayed; // drop ticks from an earlier window first
    if (v) {
      _prayed.add(p);
      _prayedWindow = _openWindow()?.start;
    } else {
      _prayed.remove(p);
      if (p == currentPrayer) _prayed.remove(combinablePartner);
    }
  });

  void addStop(NamedPlace p, StopType type) =>
      _add(userStops.length, p, type, switch (type) {
        StopType.tea => const Duration(minutes: 15),
        StopType.fuel => const Duration(minutes: 10),
        _ => settings().prayerDwell,
      });

  void _add(int at, NamedPlace p, StopType type, Duration dwell) => _input(() {
    userStops.insert(
      at,
      Stop(
        id: 'user-${++_ids}',
        type: type,
        name: p.name,
        location: p.location,
        dwell: dwell,
        userAdded: true,
      ),
    );
  });

  /// The planner settings changed: a plan still running used the old ones.
  void settingsChanged() => _input(() {});

  void removeStop(String id) =>
      _input(() => userStops.removeWhere((s) => s.id == id));

  void setDwell(String id, Duration d) => _input(() {
    final i = userStops.indexWhere((s) => s.id == id);
    if (i >= 0) userStops[i] = userStops[i].copyWith(dwell: d);
  });

  /// Fuel stations along the direct route, near its midpoint.
  Future<List<NamedPlace>> suggestFuel() async {
    final o = origin, d = destination;
    if (o == null || d == null) return [];
    final r = await routes.route(o.location, d.location, [], departure);
    final line = [for (final l in r.legs) ...l.points];
    if (line.isEmpty) return [];
    return [
      for (final c in await places.alongRoute(
        'gas station',
        line,
        line[line.length ~/ 2],
      ))
        NamedPlace(c.name, c.location),
    ];
  }

  Future<void> plan() async {
    final o = origin, d = destination;
    if (o == null || d == null || state is Planning) return;
    state = Planning();
    final rev = _rev;
    try {
      final r = await planner().plan(
        TripRequest(
          origin: o.location,
          destination: d.location,
          departure: departure,
          userStops: List.of(userStops),
          alreadyPrayed: {...alreadyPrayed},
        ),
      );
      if (rev != _rev) {
        state = Idle(); // the inputs changed while planning
        return;
      }
      final notices = diffNotices(_last, r);
      _last = r;
      state = r is Planned ? Done(r, [...r.notices, ...notices]) : NoRisk();
    } catch (e) {
      // Any failure, never NoRisk: a failed lookup must not read as safe.
      state = rev != _rev ? Idle() : Failed(errorText(e));
    }
  }

  /// Replaces [planned] with [alt] as the user's own mosque stop, in route
  /// order, and plans again.
  Future<void> swapMosque(Stop planned, PlaceCandidate alt) async {
    if (state is Planning) return;
    final last = _last;
    final at = last is Planned
        ? last.stops
              .takeWhile((s) => s.id != planned.id)
              .where((s) => s.userAdded)
              .length
        : userStops.length;
    _add(
      at > userStops.length ? userStops.length : at,
      NamedPlace(alt.name, alt.location),
      StopType.mosque,
      settings().prayerDwell,
    );
    await plan();
  }
}
