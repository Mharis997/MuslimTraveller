import 'models.dart';
import 'ports.dart';
import 'settings.dart';
import 'timeline.dart';
import 'windows.dart';

enum CoverageKind { stop, destination, alreadyPrayed, atRisk }

class PrayerCoverage {
  final PrayerWindow window;
  final CoverageKind kind;
  final int? stopIndex;
  final String? reason;
  const PrayerCoverage(this.window, this.kind, {this.stopIndex, this.reason});
}

sealed class PlanResult {}

class NoPrayerAtRisk extends PlanResult {}

class Planned extends PlanResult {
  final List<Stop> stops;
  final RouteResult route;
  final Timeline timeline;
  final List<PrayerCoverage> coverage;
  final List<String> notices;
  Planned({
    required this.stops,
    required this.route,
    required this.timeline,
    required this.coverage,
    required this.notices,
  });
}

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

String _name(Prayer p) => p.name[0].toUpperCase() + p.name.substring(1);

bool _within(DateTime t, DateTime from, DateTime to) =>
    !t.isBefore(from) && !t.isAfter(to);

class TripPlanner {
  final RouteProvider routes;
  final PlaceSearch places;
  final WindowSource windows;
  final PlannerSettings settings;
  final DateTime Function() now; // departure clamping lands in Task 5
  final int maxIterations;

  TripPlanner(this.routes, this.places, this.windows, this.settings,
      {DateTime Function()? now, this.maxIterations = 10})
      : now = now ?? (() => DateTime.now().toUtc());

  Future<PlanResult> plan(TripRequest req) async {
    final s = settings, dep = req.departure;
    var stops = [...req.userStops];
    Future<RouteResult> reroute() => routes.route(
        req.origin, req.destination, [for (final x in stops) x.location], dep);
    var route = await reroute();
    // Snapshots: later edits to [stops] must not leak into a built timeline.
    Timeline retime() => Timeline(route, List.unmodifiable(stops), dep);
    var tl = retime();
    final risks = <(PrayerWindow, String)>[];
    final tried = <(PrayerWindow, String)>[]; // windows a stop was planned for
    final notices = <String>[];
    var changed = false;

    bool prayed(PrayerWindow w) =>
        req.alreadyPrayed.contains(w.prayer) && !w.start.isAfter(dep);
    // Windows shift a little between timelines; the same prayer recurs ~24 h on.
    String? find(List<(PrayerWindow, String)> l, PrayerWindow w) => l
        .where((r) =>
            r.$1.prayer == w.prayer &&
            r.$1.start.difference(w.start).abs() < const Duration(hours: 6))
        .firstOrNull
        ?.$2;
    String? riskOf(PrayerWindow w) => find(risks, w);

    iterations:
    for (var it = 0; it < maxIterations; it++) {
      final ws = windowsAlong(tl, windows);
      for (final w in ws) {
        if (prayed(w) || _covered(w, ws, tl, stops) != null) continue;
        if (riskOf(w) != null) continue;
        final p = _name(w.prayer);
        // Don't stack stops for a window whose planned stop got pushed out.
        if (find(tried, w) != null) {
          risks.add((w, 'The planned stop no longer reaches $p in time'));
          continue;
        }
        int? reuse;
        // Combine into the paired prayer's stop (R1 span, new dwell, margin).
        final pw = _partner(w, ws);
        if (s.combine && pw != null) {
          final extra = s.combinedDwell - s.prayerDwell;
          final (from, to) = _span(w, pw);
          for (var i = 0; i < stops.length && reuse == null; i++) {
            final x = stops[i];
            if (x.covers.contains(pw.prayer) &&
                !x.covers.contains(w.prayer) &&
                _within(tl.arrivalAt(i), from,
                    to.subtract(x.dwell + extra + s.margin))) {
              stops[i] = x.copyWith(
                  covers: [...x.covers, w.prayer]
                    ..sort((a, b) => a.index.compareTo(b.index)),
                  dwell: x.dwell + extra);
              reuse = i;
            }
          }
        }
        // A user break inside the window, at or near a mosque: pray there.
        for (var i = 0; i < stops.length && reuse == null; i++) {
          final x = stops[i];
          if (x.userAdded &&
              !x.covers.contains(w.prayer) &&
              _within(tl.arrivalAt(i), w.start,
                  w.end.subtract(x.dwell + s.prayerDwell + s.margin)) &&
              (await places.near('mosque', x.location, 500)).isNotEmpty) {
            stops[i] = x.copyWith(
                covers: [...x.covers, w.prayer],
                dwell: x.dwell + s.prayerDwell);
            reuse = i;
          }
        }

        if (reuse == null) {
          final lo = w.start.isAfter(tl.departure) ? w.start : tl.departure;
          final hi = w.end.subtract(s.prayerDwell + s.margin);
          var target = lo.add(const Duration(minutes: 10));
          if (target.isAfter(hi)) target = hi;
          if (target.isBefore(lo)) {
            risks.add((w, 'Too little of the $p window left to fit a stop'));
            continue;
          }
          final at = tl.positionAt(target);
          Future<List<PlaceCandidate>> ranked(String query) async {
            DateTime eta(PlaceCandidate c) =>
                tl.timeAtNearest(c.location).add(c.detour ~/ 2);
            final cs = [
              for (final c in await places.alongRoute(query, tl.polyline, at))
                if (c.detour <= s.detourCap && _within(eta(c), w.start, hi)) c
            ];
            int fit(PlaceCandidate c) =>
                eta(c).difference(target).abs().inSeconds;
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
            if (cs.isEmpty) {
              risks.add((w, 'No mosque or prayer stop found on route for $p'));
              continue;
            }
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
                  dwell: s.prayerDwell,
                  covers: [w.prayer],
                  alternatives: cs.skip(1).take(3).toList()));
        }

        changed = true;
        tried.add((w, ''));
        if (reuse == null) route = await reroute(); // a stop was inserted
        tl = retime();
        continue iterations;
      }
      break; // every window is covered or marked at risk
    }

    final ws = windowsAlong(tl, windows);
    final coverage = [
      for (final w in ws)
        prayed(w)
            ? PrayerCoverage(w, CoverageKind.alreadyPrayed)
            : _covered(w, ws, tl, stops) ??
                PrayerCoverage(w, CoverageKind.atRisk,
                    reason: riskOf(w) ??
                        'No planned stop reaches ${_name(w.prayer)} in time'),
    ];
    if (!changed &&
        coverage.every((c) =>
            c.kind == CoverageKind.destination ||
            c.kind == CoverageKind.alreadyPrayed)) {
      return NoPrayerAtRisk();
    }
    return Planned(
        stops: List.unmodifiable(stops),
        route: route,
        timeline: tl,
        coverage: coverage,
        notices: notices);
  }

  PrayerCoverage? _covered(
      PrayerWindow w, List<PrayerWindow> ws, Timeline tl, List<Stop> stops) {
    if (!tl.arrival.isBefore(w.start) &&
        !tl.arrival.add(settings.margin).isAfter(w.end)) {
      return PrayerCoverage(w, CoverageKind.destination);
    }
    final pw = _partner(w, ws);
    for (var i = 0; i < stops.length; i++) {
      final x = stops[i];
      if (!x.covers.contains(w.prayer)) continue;
      // R1: a combined stop may land anywhere in the pair's joint span.
      final (from, to) = pw != null && x.covers.contains(pw.prayer)
          ? _span(w, pw)
          : (w.start, w.end);
      if (_within(tl.arrivalAt(i), from, to.subtract(x.dwell))) {
        return PrayerCoverage(w, CoverageKind.stop, stopIndex: i);
      }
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
