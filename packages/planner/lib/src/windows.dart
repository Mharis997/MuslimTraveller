import 'package:adhan_dart/adhan_dart.dart' as adhan;

import 'models.dart';
import 'timeline.dart';

class PrayerWindow {
  final Prayer prayer;
  final DateTime start, end; // UTC, start < end
  PrayerWindow(this.prayer, this.start, this.end)
      : assert(start.isBefore(end), 'start must precede end'),
        assert(start.isUtc && end.isUtc, 'times must be UTC');

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  @override
  String toString() => 'PrayerWindow($prayer, $start, $end)';
}

enum IshaDeadline { fajr, midnight }

abstract class WindowSource {
  /// The window containing [t] at [at], or null (e.g. sunrise to dhuhr).
  PrayerWindow? windowAt(LatLng at, DateTime t);

  /// Window starts in [from, to) at [at]; lets sampling see windows shorter
  /// than its step. Sources must override this to report windows shorter than
  /// the sampling step, or `windowsAlong` can miss them.
  Iterable<DateTime> startsBetween(LatLng at, DateTime from, DateTime to) =>
      const [];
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

  @override
  Iterable<DateTime> startsBetween(LatLng at, DateTime from, DateTime to) => [
        for (final w in windows)
          if (!w.start.isBefore(from) && w.start.isBefore(to)) w.start
      ];
}

class AdhanWindowSource implements WindowSource {
  final adhan.CalculationParameters params;
  final IshaDeadline ishaDeadline;
  AdhanWindowSource(this.params, {this.ishaDeadline = IshaDeadline.fajr});

  Iterable<PrayerWindow> _windows(LatLng at, DateTime u) sync* {
    final coords = adhan.Coordinates(at.lat, at.lng);
    // adhan reads y/m/d from a UTC date and returns UTC instants; trying
    // d-1..d+1 covers every longitude without needing time zones.
    for (final off in [-1, 0, 1]) {
      final pt = adhan.PrayerTimes(
          date: DateTime.utc(u.year, u.month, u.day + off),
          coordinates: coords,
          calculationParameters: params);
      final next = adhan.PrayerTimes(
          date: DateTime.utc(u.year, u.month, u.day + off + 1),
          coordinates: coords,
          calculationParameters: params);
      var ishaEnd = ishaDeadline == IshaDeadline.midnight
          ? adhan.SunnahTimes(pt).middleOfTheNight
          : next.fajr;
      if (!ishaEnd.isAfter(pt.isha)) ishaEnd = next.fajr;
      // Inconsistent polar data: a 1-minute window can't fit a stop, so the
      // planner flags Isha at risk instead of us inventing a longer window.
      if (!ishaEnd.isAfter(pt.isha)) {
        ishaEnd = pt.isha.add(const Duration(minutes: 1));
      }
      for (final (p, s, e) in [
        (Prayer.fajr, pt.fajr, pt.sunrise),
        (Prayer.dhuhr, pt.dhuhr, pt.asr),
        (Prayer.asr, pt.asr, pt.maghrib),
        (Prayer.maghrib, pt.maghrib, pt.isha),
        (Prayer.isha, pt.isha, ishaEnd),
      ]) {
        if (s.isBefore(e)) yield PrayerWindow(p, s.toUtc(), e.toUtc());
      }
    }
  }

  @override
  PrayerWindow? windowAt(LatLng at, DateTime t) {
    final u = t.toUtc();
    PrayerWindow? best;
    for (final w in _windows(at, u)) {
      // Only polar-resolved data overlaps; the most recently begun window wins.
      if (w.contains(u) && (best == null || w.start.isAfter(best.start))) {
        best = w;
      }
    }
    return best;
  }

  @override
  Iterable<DateTime> startsBetween(LatLng at, DateTime from, DateTime to) => [
        for (final w in _windows(at, from.toUtc()))
          if (!w.start.isBefore(from) && w.start.isBefore(to)) w.start
      ];
}

List<PrayerWindow> windowsAlong(Timeline t, WindowSource src,
    {Duration step = const Duration(minutes: 5)}) {
  assert(step > Duration.zero);
  const sameWindow = Duration(minutes: 30);
  final out = <PrayerWindow>[];
  final rawStarts = <DateTime>[]; // raw start of each window in [out]
  PrayerWindow? first, last, prev; // prev: the previous sample's window

  void flush() {
    if (first == null) return;
    // Inconsistent polar data can re-offer a prayer already emitted; the
    // earlier (shorter) fragment stands.
    for (var i = 0; i < out.length; i++) {
      if (out[i].prayer == first!.prayer &&
          rawStarts[i].difference(first!.start).abs() < sameWindow) {
        first = last = prev = null;
        return;
      }
    }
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
    // Only reachable with a window that begins before its predecessor does
    // (inconsistent source data); dropping it keeps output ordered.
    if (start.isBefore(end)) {
      out.add(PrayerWindow(first!.prayer, start, end));
      rawStarts.add(first!.start);
    }
    first = last = prev = null;
  }

  PrayerWindow? sample(DateTime s) {
    final w = src.windowAt(t.positionAt(s), s);
    if (w == null) {
      flush();
    } else {
      if (first != null &&
          (first!.prayer != w.prayer ||
              w.start.difference(prev!.start).abs() >= sameWindow)) {
        flush();
      }
      first ??= w;
      last = prev = w;
    }
    return w;
  }

  final dep = t.departure.toUtc(), arr = t.arrival.toUtc();
  for (var s = dep;; s = s.add(step)) {
    if (s.isAfter(arr)) s = arr;
    final next = s.add(step).isAfter(arr) ? arr : s.add(step);
    var w = sample(s);
    // Also probe each boundary inside the step so short windows aren't skipped.
    while (w != null && w.end.isBefore(next)) {
      w = sample(w.end);
    }
    final starts = src.startsBetween(t.positionAt(s), s, next).toList()..sort();
    for (final b in starts) {
      sample(b);
    }
    if (s == arr) break;
  }
  flush();
  return out;
}
