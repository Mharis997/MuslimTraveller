import 'package:adhan_dart/adhan_dart.dart' as adhan;

import 'models.dart';
import 'timeline.dart';

/// The time a prayer may be prayed: [start] inclusive to [end] exclusive.
class PrayerWindow {
  final Prayer prayer;

  /// UTC, with start < end.
  final DateTime start, end;
  PrayerWindow(this.prayer, this.start, this.end)
      : assert(start.isBefore(end), 'start must precede end'),
        assert(start.isUtc && end.isUtc, 'times must be UTC');

  /// Whether [t] lies in [start, end).
  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  @override
  String toString() => 'PrayerWindow($prayer, $start, $end)';
}

/// Where the Isha window ends: next Fajr, or Islamic midnight (falling back
/// to Fajr when midnight isn't after Isha).
enum IshaDeadline { fajr, midnight }

/// Port for prayer times. All times are UTC.
abstract class WindowSource {
  /// The window containing [t] at [at], or null (e.g. sunrise to dhuhr).
  PrayerWindow? windowAt(LatLng at, DateTime t);

  /// Window starts in [from, to) at [at]; lets sampling see windows shorter
  /// than its step. Sources must override this to report windows shorter than
  /// the sampling step, or `windowsAlong` can miss them.
  Iterable<DateTime> startsBetween(LatLng at, DateTime from, DateTime to) =>
      const [];

  /// R10: a window near [t] at [at] when the source's prayer times there are
  /// out of order (so windows may be missing), else null.
  PrayerWindow? unreliableAt(LatLng at, DateTime t) => null;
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

  @override
  PrayerWindow? unreliableAt(LatLng at, DateTime t) => null;
}

/// Prayer windows computed by adhan at each position. Prefer
/// `TripPlanner.adhan`, which builds this from the planner's settings.
class AdhanWindowSource implements WindowSource {
  final adhan.CalculationParameters params;
  final IshaDeadline ishaDeadline;
  AdhanWindowSource(this.params, {this.ishaDeadline = IshaDeadline.fajr});

  /// Prayer times for the UTC dates d-1 .. d+2 of [u] at [at]. adhan reads
  /// y/m/d from a UTC date and returns UTC instants; days d-1..d+1 (each with
  /// the next day's Fajr) cover every longitude without needing time zones.
  List<adhan.PrayerTimes> _days(LatLng at, DateTime u) {
    final coords = adhan.Coordinates(at.lat, at.lng);
    return [
      for (var off = -1; off <= 2; off++)
        adhan.PrayerTimes(
            date: DateTime.utc(u.year, u.month, u.day + off),
            coordinates: coords,
            calculationParameters: params)
    ];
  }

  Iterable<PrayerWindow> _windows(List<adhan.PrayerTimes> days) sync* {
    for (var i = 0; i + 1 < days.length; i++) {
      final pt = days[i], next = days[i + 1];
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
    for (final w in _windows(_days(at, u))) {
      // Only polar-resolved data overlaps; the most recently begun window wins.
      if (w.contains(u) && (best == null || w.start.isAfter(best.start))) {
        best = w;
      }
    }
    return best;
  }

  @override
  Iterable<DateTime> startsBetween(LatLng at, DateTime from, DateTime to) => [
        for (final w in _windows(_days(at, from.toUtc())))
          if (!w.start.isBefore(from) && w.start.isBefore(to)) w.start
      ];

  /// Flags days d-1..d+1 whose times aren't ordered fajr < sunrise < dhuhr <
  /// asr < maghrib < isha < next fajr, or that are a polar day or night,
  /// returning the window nearest [t] there: the one containing it, else the
  /// closest.
  @override
  PrayerWindow? unreliableAt(LatLng at, DateTime t) {
    final u = t.toUtc(), days = _days(at, u);
    bool unordered(int i) {
      final pt = days[i];
      final ts = [
        pt.fajr, pt.sunrise, pt.dhuhr, pt.asr, pt.maghrib, pt.isha, //
        days[i + 1].fajr,
      ];
      for (var k = 0; k + 1 < ts.length; k++) {
        if (!ts[k].isBefore(ts[k + 1])) return true;
      }
      return false;
    }

    // With no sunrise or sunset adhan borrows another day's sun times, and
    // which day it borrows changes from place to place: windows then jump
    // between nearby samples even when each day looks ordered (p7). The sun
    // rises and sets every day below about 65.7 degrees.
    bool polar(int i) {
      if (at.lat.abs() < 65) return false;
      adhan.PrayerTimes sun(adhan.PolarCircleResolution r) => adhan.PrayerTimes(
          date: DateTime.utc(u.year, u.month, u.day + i - 1),
          coordinates: adhan.Coordinates(at.lat, at.lng),
          calculationParameters: params.copyWith(polarCircleResolution: r));
      return sun(adhan.PolarCircleResolution.aqrabYaum).sunrise !=
          sun(adhan.PolarCircleResolution.unresolved).sunrise;
    }

    for (var i = 0; i + 1 < days.length; i++) {
      if (unordered(i) || polar(i)) {
        Duration gap(PrayerWindow w) => w.contains(u)
            ? Duration.zero
            : u.isBefore(w.start)
                ? w.start.difference(u)
                : u.difference(w.end);
        return _windows(days).reduce((a, b) => gap(b) < gap(a) ? b : a);
      }
    }
    return null;
  }
}

/// The prayer windows a vehicle on [t] passes through, in time order and
/// disjoint, sampled every [step] (plus window boundaries in between).
List<PrayerWindow> windowsAlong(Timeline t, WindowSource src,
        {Duration step = const Duration(minutes: 5)}) =>
    _along(t, src, step, false).windows;

/// [windowsAlong] plus R10's signal: `unreliable` is a window affected by
/// inconsistent source data (out-of-order prayer times per
/// [WindowSource.unreliableAt], or a window this function had to drop or cut
/// back by more than position drift explains), else null.
({List<PrayerWindow> windows, PrayerWindow? unreliable}) windowsAlongChecked(
        Timeline t, WindowSource src,
        {Duration step = const Duration(minutes: 5)}) =>
    _along(t, src, step, true);

/// [check]: ask the source about unreliable days, which costs adhan time.
({List<PrayerWindow> windows, PrayerWindow? unreliable}) _along(
    Timeline t, WindowSource src, Duration step, bool check) {
  assert(step > Duration.zero);
  const sameWindow = Duration(minutes: 30);
  // Consecutive samples see a boundary from slightly different places; a
  // cut-back up to this much is that drift, not inconsistent data.
  const drift = Duration(minutes: 5);
  final out = <PrayerWindow>[];
  final rawStarts = <DateTime>[]; // raw start of each window in [out]
  PrayerWindow? first, last, prev; // prev: the previous sample's window
  PrayerWindow? unreliable;

  void flush() {
    if (first == null) return;
    // Inconsistent polar data can re-offer a prayer already emitted; the
    // earlier (shorter) fragment stands.
    for (var i = 0; i < out.length; i++) {
      if (out[i].prayer == first!.prayer &&
          rawStarts[i].difference(first!.start).abs() < sameWindow) {
        unreliable ??= first;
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
        if (prev.end.difference(start) > drift) unreliable ??= prev;
      } else {
        start = prev.end;
        unreliable ??= first;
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
    final at = t.positionAt(s);
    if (check) unreliable ??= src.unreliableAt(at, s);
    final w = src.windowAt(at, s);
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
    final starts = src.startsBetween(t.positionAt(s), s, next).toList()..sort();
    var w = sample(s);
    // Also probe each boundary and window start inside the step so short
    // windows aren't skipped, in time order: probing back in time re-offers
    // windows already flushed, which would look like inconsistent data.
    for (var at = s, k = 0;;) {
      while (k < starts.length && !starts[k].isAfter(at)) {
        k++;
      }
      final end = w != null && w.end.isBefore(next) ? w.end : null;
      final b = k < starts.length ? starts[k] : null;
      if (end == null && b == null) break;
      at = end == null || (b != null && b.isBefore(end)) ? b! : end;
      w = sample(at);
    }
    if (s == arr) break;
  }
  flush();
  return (windows: out, unreliable: unreliable);
}
