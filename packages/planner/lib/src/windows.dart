import 'package:adhan_dart/adhan_dart.dart' as adhan;

import 'models.dart';
import 'timeline.dart';

class PrayerWindow {
  final Prayer prayer;
  final DateTime start, end; // UTC, start < end
  const PrayerWindow(this.prayer, this.start, this.end);

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  @override
  String toString() => 'PrayerWindow($prayer, $start, $end)';
}

enum IshaDeadline { fajr, midnight }

abstract class WindowSource {
  /// The window containing [t] at [at], or null (e.g. sunrise to dhuhr).
  PrayerWindow? windowAt(LatLng at, DateTime t);
}

/// Test helper: location-independent windows.
class FixedWindowSource implements WindowSource {
  final List<PrayerWindow> windows;
  FixedWindowSource(this.windows);

  @override
  PrayerWindow? windowAt(LatLng at, DateTime t) {
    for (final w in windows) {
      if (w.contains(t)) return w;
    }
    return null;
  }
}

class AdhanWindowSource implements WindowSource {
  final adhan.CalculationParameters params;
  final IshaDeadline ishaDeadline;
  AdhanWindowSource(this.params, {this.ishaDeadline = IshaDeadline.fajr});

  @override
  PrayerWindow? windowAt(LatLng at, DateTime t) {
    final u = t.toUtc();
    final coords = adhan.Coordinates(at.lat, at.lng);
    // adhan reads y/m/d from a UTC date and returns UTC instants; trying
    // d-1..d+1 covers every longitude without needing time zones.
    PrayerWindow? best;
    for (final off in [-1, 0, 1]) {
      final day = DateTime.utc(u.year, u.month, u.day + off);
      final pt = adhan.PrayerTimes(
          date: day, coordinates: coords, calculationParameters: params);
      final next = adhan.PrayerTimes(
          date: DateTime.utc(u.year, u.month, u.day + off + 1),
          coordinates: coords,
          calculationParameters: params);
      // Polar-resolved days can put the deadline at or before isha; fall back
      // to the next fajr, then the next sunrise, so isha is never empty.
      final ishaEnd = [
        if (ishaDeadline == IshaDeadline.midnight)
          adhan.SunnahTimes(pt).middleOfTheNight
        else
          next.fajr,
        next.fajr,
        next.sunrise,
      ].firstWhere((e) => e.isAfter(pt.isha), orElse: () => next.sunrise);
      final ws = [
        (Prayer.fajr, pt.fajr, pt.sunrise),
        (Prayer.dhuhr, pt.dhuhr, pt.asr),
        (Prayer.asr, pt.asr, pt.maghrib),
        (Prayer.maghrib, pt.maghrib, pt.isha),
        (Prayer.isha, pt.isha, ishaEnd),
      ];
      for (final (p, s, e) in ws) {
        final w = PrayerWindow(p, s.toUtc(), e.toUtc());
        // Only polar-resolved data overlaps; the most recently begun window wins.
        if (w.start.isBefore(w.end) &&
            w.contains(u) &&
            (best == null || w.start.isAfter(best.start))) {
          best = w;
        }
      }
    }
    return best;
  }
}

List<PrayerWindow> windowsAlong(Timeline t, WindowSource src,
    {Duration step = const Duration(minutes: 5)}) {
  const sameWindow = Duration(minutes: 30);
  final out = <PrayerWindow>[];
  PrayerWindow? first, last;

  void flush() {
    if (first == null) return;
    var start = first!.start;
    final end = last!.end;
    // Windows come from slightly different places: stay disjoint by cutting
    // the earlier window back to where the later one begins.
    if (out.isNotEmpty && start.isBefore(out.last.end)) {
      final prev = out.last;
      if (prev.start.isBefore(start)) {
        out[out.length - 1] = PrayerWindow(prev.prayer, prev.start, start);
      } else {
        start = prev.end;
      }
    }
    if (start.isBefore(end)) out.add(PrayerWindow(first!.prayer, start, end));
    first = last = null;
  }

  final dep = t.departure.toUtc(), arr = t.arrival.toUtc();
  for (var s = dep;; s = s.add(step)) {
    if (s.isAfter(arr)) s = arr;
    final w = src.windowAt(t.positionAt(s), s);
    if (w == null) {
      flush();
    } else {
      if (first != null &&
          (first!.prayer != w.prayer ||
              (w.start.difference(first!.start)).abs() >= sameWindow)) {
        flush();
      }
      first ??= w;
      last = w;
    }
    if (s == arr) break;
  }
  flush();
  return out;
}
