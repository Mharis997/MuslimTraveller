import 'package:planner/planner.dart';

import '../strings.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// [utc] as 24-hour `HH:mm` in the device's zone, or at [offset] from UTC.
String hhmm(DateTime utc, {Duration? offset}) {
  final t = offset == null ? utc.toLocal() : utc.toUtc().add(offset);
  return '${_two(t.hour)}:${_two(t.minute)}';
}

/// [d] as `h:mm`.
String hoursMinutes(Duration d) =>
    '${d.inHours}:${_two(d.inMinutes.remainder(60))}';

/// [meters] as kilometres with one decimal.
String km(int meters) => (meters / 1000).toStringAsFixed(1);

String coverageLabel(PrayerCoverage c, List<Stop> stops) => switch (c.kind) {
  CoverageKind.stop => S.atStop(stops[c.stopIndex!].name),
  CoverageKind.destination => S.atDestination,
  CoverageKind.alreadyPrayed => S.prayedBefore,
  CoverageKind.atRisk => S.atRisk(c.reason ?? ''),
};
