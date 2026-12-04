import 'models.dart';
import 'ports.dart';
import 'settings.dart';
import 'timeline.dart';
import 'windows.dart';

/// How a prayer is met: at a stop, at the destination, already prayed before
/// the trip, or not at all (at risk).
enum CoverageKind { stop, destination, alreadyPrayed, atRisk }

/// How one prayer window on the trip is met. This is the source of truth:
/// [Stop.covers] is derived from it.
class PrayerCoverage {
  final PrayerWindow window;
  final CoverageKind kind;

  /// For [CoverageKind.stop]: the index into [Planned.stops].
  final int? stopIndex;

  /// For [CoverageKind.atRisk]: why, for the user. An extra atRisk entry with
  /// [unreliableReason] means the trip's prayer times can't be trusted.
  final String? reason;
  const PrayerCoverage(this.window, this.kind, {this.stopIndex, this.reason});
}

/// The outcome of [TripPlanner.plan].
sealed class PlanResult {}

/// No stops were needed and every prayer is met at the destination or was
/// already prayed. Never returned when any prayer is at risk, nor when
/// prayer times are unreliable.
class NoPrayerAtRisk extends PlanResult {}

/// A plan with stops, or with at least one prayer at risk.
class Planned extends PlanResult {
  /// User and planned stops in route order; covers follows [coverage].
  final List<Stop> stops;
  final RouteResult route;
  final Timeline timeline;

  /// One entry per prayer window on the trip, in time order, plus the
  /// [unreliableReason] entry when that applies.
  final List<PrayerCoverage> coverage;

  /// Messages for the user, e.g. a prayer stop used in place of a mosque.
  final List<String> notices;
  Planned({
    required this.stops,
    required this.route,
    required this.timeline,
    required this.coverage,
    required this.notices,
  });
}

/// Invalid input, a broken port contract, or a provider failure. Thrown
/// instead of any result: a failed lookup must never look like "no prayer
/// at risk".
class PlannerException implements Exception {
  final String message;
  const PlannerException(this.message);
  @override
  String toString() => 'PlannerException: $message';
}

const _pair = {
  Prayer.dhuhr: Prayer.asr,
  Prayer.asr: Prayer.dhuhr,
  Prayer.maghrib: Prayer.isha,
  Prayer.isha: Prayer.maghrib,
};

/// The reason of the extra atRisk coverage added when the window source's
/// prayer times are inconsistent somewhere on the trip (R10).
const unreliableReason = 'Prayer times are unreliable at this latitude';

String _name(Prayer p) => p.name[0].toUpperCase() + p.name.substring(1);

bool _within(DateTime t, DateTime from, DateTime to) =>
    !t.isBefore(from) && !t.isAfter(to);

/// I5: whether a stay [a, d] and the window [from, to] overlap by at least
/// [need], i.e. the prayer can start in [from, to - need] inside the stay.
bool _fits(DateTime a, DateTime d, DateTime from, DateTime to, Duration need) {
  final lo = a.isAfter(from) ? a : from, hi = d.isBefore(to) ? d : to;
  return hi.difference(lo) >= need;
}

/// Plans prayer stops for a trip (spec section 6).
class TripPlanner {
  final RouteProvider routes;
  final PlaceSearch places;
  final WindowSource windows;
  final PlannerSettings settings;

  /// The clock; its time is converted to UTC.
  final DateTime Function() now;

  /// How many stops may be added or extended before the remaining prayers
  /// are marked at risk ("Planning limit reached").
  final int maxIterations;

  /// Prefer [TripPlanner.adhan]: here [windows] may disagree with
  /// [settings].
  TripPlanner(this.routes, this.places, this.windows, this.settings,
      {DateTime Function()? now, this.maxIterations = 10})
      : now = now ?? (() => DateTime.now().toUtc());

  /// A planner whose prayer times come from [settings]: its calculation
  /// parameters and Isha deadline. Prefer this over the default constructor,
  /// which lets a [WindowSource] disagree with [settings].
  factory TripPlanner.adhan(
          RouteProvider routes, PlaceSearch places, PlannerSettings settings,
          {DateTime Function()? now, int maxIterations = 10}) =>
      TripPlanner(
          routes,
          places,
          AdhanWindowSource(settings.params,
              ishaDeadline: settings.ishaDeadline),
          settings,
          now: now,
          maxIterations: maxIterations);

  /// Plans [req]. A departure before [now] leaves now. Returns
  /// [NoPrayerAtRisk] only when no stop was needed and every prayer is met
  /// at the destination or already prayed; otherwise [Planned].
  ///
  /// Throws [PlannerException] on invalid input and on any provider failure:
  /// a failed lookup must never look like "no prayer at risk".
  Future<PlanResult> plan(TripRequest req) async {
    if (!req.departure.isUtc) {
      throw const PlannerException('departure must be UTC');
    }
    if (distanceMeters(req.origin, req.destination) < 50) {
      throw const PlannerException('origin equals destination');
    }
    if (req.userStops.any((x) => x.dwell.isNegative)) {
      throw const PlannerException('stop dwell must not be negative');
    }
    final n = now().toUtc();
    final dep = req.departure.isBefore(n) ? n : req.departure;
    try {
      return await _plan(req, dep, n);
    } on PlannerException {
      rethrow;
    } catch (e) {
      throw PlannerException(e.toString());
    }
  }

  /// [n] is the planning time: alreadyPrayed only covers windows open then.
  Future<PlanResult> _plan(TripRequest req, DateTime dep, DateTime n) async {
    final s = settings;
    var stops = [...req.userStops];
    Future<RouteResult> reroute() async {
      final r = await routes.route(req.origin, req.destination,
          [for (final x in stops) x.location], dep);
      // Release builds too: a broken adapter must not yield a wrong plan.
      if (r.legs.length != stops.length + 1) {
        throw PlannerException('route has ${r.legs.length} legs for '
            '${stops.length} stops; expected ${stops.length + 1}');
      }
      for (final l in r.legs) {
        if (l.points.isEmpty) {
          throw const PlannerException('route leg has no points');
        }
        if (l.duration.isNegative) {
          throw const PlannerException('route leg has a negative duration');
        }
      }
      return r;
    }

    var route = await reroute();
    // Snapshots: later edits to [stops] must not leak into a built timeline.
    Timeline retime() => Timeline(route, List.unmodifiable(stops), dep);
    var tl = retime();
    final risks = <(PrayerWindow, String)>[];
    final tried = <(PrayerWindow, String)>[]; // windows a stop was planned for
    final notices = <String>[];
    var changed = false;

    bool prayed(PrayerWindow w, List<PrayerWindow> ws) {
      if (!req.alreadyPrayed.contains(w.prayer)) return false;
      if (!w.start.isAfter(n)) return true;
      // R9: the later prayer of a pair already prayed early with its partner.
      final pw = _partner(w, ws);
      return s.combine &&
          pw != null &&
          pw.start.isBefore(w.start) &&
          !pw.start.isAfter(n) &&
          req.alreadyPrayed.contains(pw.prayer);
    }

    // Windows shift a little between timelines; the same prayer recurs ~24 h on.
    String? find(List<(PrayerWindow, String)> l, PrayerWindow w) => l
        .where((r) =>
            r.$1.prayer == w.prayer &&
            r.$1.start.difference(w.start).abs() < const Duration(hours: 6))
        .firstOrNull
        ?.$2;
    String? riskOf(PrayerWindow w) => find(risks, w);

    /// Reuses a user break or inserts a stop inside [tw] that covers [covers]
    /// for [need]; returns why it couldn't, or null.
    Future<String?> place(
        PrayerWindow tw, List<Prayer> covers, Duration need) async {
      final p = covers.map(_name).join(' and ');
      // A user-added mosque is trusted as a mosque without a nearby check; a
      // user tea/fuel stop needs a mosque within 500 m. Inside the window: pray there.
      for (var i = 0; i < stops.length; i++) {
        final x = stops[i];
        final a = tl.arrivalAt(i), d = tl.departureFrom(i);
        final end = tw.end.subtract(s.margin);
        // A break already long enough keeps its dwell; else it grows by need.
        final add = _fits(a, d, tw.start, end, need) ? Duration.zero : need;
        if (x.userAdded &&
            !covers.any(x.covers.contains) &&
            _fits(a, d.add(add), tw.start, end, need) &&
            // The user chose this mosque; Google may type it only as a
            // place_of_worship, so don't ask whether a mosque is near.
            (x.type == StopType.mosque ||
                (await places.near('mosque', x.location, 500)).isNotEmpty)) {
          stops[i] = x.copyWith(
              covers: [...x.covers, ...covers]
                ..sort((a, b) => a.index.compareTo(b.index)),
              dwell: x.dwell + add);
          return null;
        }
      }

      final lo = tw.start.isAfter(tl.departure) ? tw.start : tl.departure;
      final hi = tw.end.subtract(need + s.margin);
      var target = lo.add(const Duration(minutes: 10));
      if (target.isAfter(hi)) target = hi;
      if (target.isBefore(lo)) {
        return 'Too little of the ${_name(tw.prayer)} window left to fit a stop';
      }
      final at = tl.positionAt(target);
      Future<List<PlaceCandidate>> ranked(String query) async {
        DateTime eta(PlaceCandidate c) =>
            tl.timeAtNearest(c.location).add(c.detour ~/ 2);
        final cs = [
          for (final c in await places.alongRoute(query, tl.polyline, at))
            if (c.detour <= s.detourCap && _within(eta(c), tw.start, hi)) c
        ];
        int fit(PlaceCandidate c) => eta(c).difference(target).abs().inSeconds;
        return cs
          ..sort((a, b) => fit(a) != fit(b)
              ? fit(a).compareTo(fit(b))
              : a.detour != b.detour
                  ? a.detour.compareTo(b.detour)
                  : (b.rating ?? 0).compareTo(a.rating ?? 0));
      }

      var type = StopType.mosque;
      var cs = await ranked('mosque');
      if (cs.isEmpty) {
        type = StopType.prayerStop;
        cs = await ranked('gas station');
        if (cs.isEmpty) return 'No mosque or prayer stop found on route for $p';
        notices.add(
            'No mosque on route for $p — planned a prayer stop at ${cs.first.name}.');
      }
      final c = cs.first;
      final t = tl.timeAtNearest(c.location);
      // R7: insert by time along the current route; others keep their order.
      final idx = [for (var i = 0; i < stops.length; i++) tl.arrivalAt(i)]
          .where((a) => !a.isAfter(t))
          .length;
      stops.insert(
          idx,
          Stop(
              id: c.placeId,
              type: type,
              name: c.name,
              location: c.location,
              dwell: need,
              covers: covers,
              alternatives: cs.skip(1).take(3).toList()));
      return null;
    }

    var capped = true; // until the loop finds nothing left to do
    iterations:
    for (var it = 0; it < maxIterations; it++) {
      final ws = windowsAlong(tl, windows);
      for (final w in ws) {
        if (prayed(w, ws) || _covered(w, ws, tl, stops) != null) continue;
        if (riskOf(w) != null) continue;
        final p = _name(w.prayer);
        // Don't stack stops for a window whose planned stop got pushed out.
        if (find(tried, w) != null) {
          risks.add((w, 'The planned stop no longer reaches $p in time'));
          continue;
        }
        final before = stops.length;
        final pw = s.combine ? _partner(w, ws) : null;
        final acted = [w];

        var done = false;
        // Combine into the paired prayer's stop (R1 span, new dwell, margin).
        if (pw != null) {
          final extra = s.combinedDwell - s.prayerDwell;
          final (from, to) = _span(w, pw);
          for (var i = 0; i < stops.length && !done; i++) {
            final x = stops[i];
            final a = tl.arrivalAt(i), d = tl.departureFrom(i);
            final end = to.subtract(s.margin), need = s.combinedDwell;
            final add = _fits(a, d, from, end, need) ? Duration.zero : extra;
            if (x.covers.contains(pw.prayer) &&
                !x.covers.contains(w.prayer) &&
                _fits(a, d.add(add), from, end, need)) {
              stops[i] = x.copyWith(
                  covers: [...x.covers, w.prayer]
                    ..sort((a, b) => a.index.compareTo(b.index)),
                  dwell: x.dwell + add);
              done = true;
            }
          }
        }
        if (!done) {
          // R8: the later prayer's stop also takes a still-uncovered earlier
          // partner (jam' ta'khir).
          final late = pw != null &&
              pw.start.isBefore(w.start) &&
              !prayed(pw, ws) &&
              _covered(pw, ws, tl, stops) == null;
          String? why;
          if (late) {
            why = await place(w, [pw.prayer, w.prayer], s.combinedDwell);
            if (why == null) acted.add(pw);
          }
          // Solo, also when the combined stop's extra dwell didn't fit; the
          // earlier prayer then keeps its atRisk mark.
          if (!late || why != null) {
            why = await place(w, [w.prayer], s.prayerDwell);
          }
          // R8: an earlier prayer that doesn't fit its own window is combined
          // into a stop in its partner's window.
          if (why != null && pw != null && w.start.isBefore(pw.start)) {
            final why2 =
                await place(pw, [w.prayer, pw.prayer], s.combinedDwell);
            if (why2 == null) {
              why = null;
              acted.add(pw);
            } else {
              why = '$why; no combined stop with ${_name(pw.prayer)} either: '
                  '$why2';
            }
          }
          if (why != null) {
            risks.add((w, why));
            continue;
          }
        }

        changed = true;
        tried.addAll([for (final a in acted) (a, '')]);
        // A stop was inserted: only then is a new route needed.
        if (stops.length != before) route = await reroute();
        tl = retime();
        continue iterations;
      }
      capped = false; // every window is covered or marked at risk
      break;
    }

    final (windows: ws, :unreliable) = windowsAlongChecked(tl, windows);
    final coverage = [
      for (final w in ws)
        prayed(w, ws)
            ? PrayerCoverage(w, CoverageKind.alreadyPrayed)
            : _covered(w, ws, tl, stops) ??
                PrayerCoverage(w, CoverageKind.atRisk,
                    reason: riskOf(w) ??
                        (capped
                            ? 'Planning limit reached before '
                                '${_name(w.prayer)} could be planned'
                            : 'No planned stop reaches ${_name(w.prayer)} '
                                'in time')),
      // R10: windows may be missing, so never claim that nothing is at risk.
      if (unreliable != null)
        PrayerCoverage(unreliable, CoverageKind.atRisk,
            reason: unreliableReason),
    ];
    if (!changed &&
        coverage.every((c) =>
            c.kind == CoverageKind.destination ||
            c.kind == CoverageKind.alreadyPrayed)) {
      return NoPrayerAtRisk();
    }
    return Planned(
        // Coverage is the source of truth: covers lists what each stop
        // actually reaches in the final timeline.
        stops: List.unmodifiable([
          for (var i = 0; i < stops.length; i++)
            stops[i].copyWith(covers: [
              for (final c in coverage)
                if (c.stopIndex == i) c.window.prayer
            ])
        ]),
        route: route,
        timeline: tl,
        coverage: coverage,
        notices: notices);
  }

  PrayerCoverage? _covered(
      PrayerWindow w, List<PrayerWindow> ws, Timeline tl, List<Stop> stops) {
    // A planned stop wins over the destination: a late-combined pair is
    // prayed together at its stop even if the destination is reached in time.
    final pw = _partner(w, ws);
    for (var i = 0; i < stops.length; i++) {
      final x = stops[i];
      if (!x.covers.contains(w.prayer)) continue;
      // R1: a combined stop may land anywhere in the pair's joint span, but
      // only when combining is on (I2): never trust a caller's covers.
      final both =
          settings.combine && pw != null && x.covers.contains(pw.prayer);
      final (from, to) = both ? _span(w, pw) : (w.start, w.end);
      // I5: the prayer must fit inside both the stay and the window.
      if (_fits(tl.arrivalAt(i), tl.departureFrom(i), from, to,
          both ? settings.combinedDwell : settings.prayerDwell)) {
        return PrayerCoverage(w, CoverageKind.stop, stopIndex: i);
      }
    }
    if (!tl.arrival.isBefore(w.start) &&
        !tl.arrival.add(settings.margin).isAfter(w.end)) {
      return PrayerCoverage(w, CoverageKind.destination);
    }
    return null;
  }

  /// The paired prayer's window next to [w] in [ws], if any.
  static PrayerWindow? _partner(PrayerWindow w, List<PrayerWindow> ws) {
    final i = ws.indexOf(w);
    if (i < 0) return null;
    for (final j in [i - 1, i + 1]) {
      if (j >= 0 && j < ws.length && ws[j].prayer == _pair[w.prayer]) {
        return ws[j];
      }
    }
    return null;
  }

  static (DateTime, DateTime) _span(PrayerWindow a, PrayerWindow b) => (
        a.start.isBefore(b.start) ? a.start : b.start,
        a.end.isAfter(b.end) ? a.end : b.end,
      );
}
