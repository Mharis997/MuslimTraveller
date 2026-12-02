import 'dart:math';

import 'models.dart';
import 'ports.dart';

class Timeline {
  final RouteResult _route;
  final List<Stop> _stops;
  final DateTime departure;
  late final List<DateTime> _legStart; // driving start of each leg
  late final List<DateTime> _legEnd;

  Timeline(this._route, this._stops, DateTime departureUtc)
      : departure = departureUtc {
    if (_stops.length != _route.legs.length - 1) {
      throw ArgumentError('${_route.legs.length} legs for ${_stops.length} '
          'stops; a route needs one leg more than it has stops');
    }
    for (var i = 0; i < _route.legs.length; i++) {
      if (_route.legs[i].points.isEmpty) {
        throw ArgumentError('leg $i has no points');
      }
    }
    var t = departureUtc;
    _legStart = [];
    _legEnd = [];
    for (var i = 0; i < _route.legs.length; i++) {
      _legStart.add(t);
      t = t.add(_route.legs[i].duration);
      _legEnd.add(t);
      if (i < _stops.length) t = t.add(_stops[i].dwell);
    }
  }

  DateTime get arrival => _legEnd.last;
  DateTime arrivalAt(int stopIndex) => _legEnd[stopIndex];
  DateTime departureFrom(int stopIndex) => _legStart[stopIndex + 1];

  List<LatLng> get polyline => [
        for (var i = 0; i < _route.legs.length; i++)
          ..._route.legs[i].points.skip(i == 0 ? 0 : 1),
      ];

  LatLng positionAt(DateTime t) {
    final legs = _route.legs;
    if (!t.isAfter(departure)) return legs.first.points.first;
    if (!t.isBefore(arrival)) return legs.last.points.last;
    for (var i = 0; i < legs.length; i++) {
      if (t.isBefore(_legEnd[i])) {
        final total = legs[i].duration.inMicroseconds;
        final f = total == 0
            ? 0.0
            : t.difference(_legStart[i]).inMicroseconds / total;
        return _along(legs[i].points, f);
      }
      // in the dwell after leg i
      if (i < _stops.length && t.isBefore(_legStart[i + 1])) {
        return _stops[i].location;
      }
    }
    return legs.last.points.last;
  }

  DateTime timeAtNearest(LatLng p) {
    var best = double.infinity;
    var bestTime = departure;
    for (var i = 0; i < _route.legs.length; i++) {
      final pts = _route.legs[i].points;
      final cum = _cumulative(pts);
      for (var k = 0; k + 1 < pts.length; k++) {
        final (d, s) = _project(p, pts[k], pts[k + 1]);
        if (d < best) {
          best = d;
          final dist = cum[k] + s * (cum[k + 1] - cum[k]);
          final f = cum.last == 0 ? 0.0 : dist / cum.last;
          bestTime = _legStart[i].add(Duration(
              microseconds:
                  (f * _route.legs[i].duration.inMicroseconds).round()));
        }
      }
    }
    return bestTime;
  }

  static List<double> _cumulative(List<LatLng> pts) {
    final c = [0.0];
    for (var k = 1; k < pts.length; k++) {
      c.add(c.last + distanceMeters(pts[k - 1], pts[k]));
    }
    return c;
  }

  static LatLng _along(List<LatLng> pts, double f) {
    final cum = _cumulative(pts);
    final target = f * cum.last;
    for (var k = 0; k + 1 < pts.length; k++) {
      if (target <= cum[k + 1]) {
        final seg = cum[k + 1] - cum[k];
        final s = seg == 0 ? 0.0 : (target - cum[k]) / seg;
        return LatLng(pts[k].lat + (pts[k + 1].lat - pts[k].lat) * s,
            pts[k].lng + (pts[k + 1].lng - pts[k].lng) * s);
      }
    }
    return pts.last;
  }

  /// Distance (meters, local equirectangular) from p to segment ab, and the
  /// clamped fraction along ab of the nearest point.
  static (double, double) _project(LatLng p, LatLng a, LatLng b) {
    final kx = cos(a.lat * pi / 180);
    double x(LatLng q) => (q.lng - a.lng) * kx;
    double y(LatLng q) => q.lat - a.lat;
    final dx = x(b), dy = y(b);
    final len2 = dx * dx + dy * dy;
    final s =
        len2 == 0 ? 0.0 : ((x(p) * dx + y(p) * dy) / len2).clamp(0.0, 1.0);
    final ex = x(p) - s * dx, ey = y(p) - s * dy;
    return (sqrt(ex * ex + ey * ey) * 111320, s);
  }
}
