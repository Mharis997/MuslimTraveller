import 'models.dart';
import 'planner.dart';

String _cap(Prayer p) => p.name[0].toUpperCase() + p.name.substring(1);

/// Human-readable changes between two plans of the same trip. Stops are
/// matched by [Stop.id]. Empty when there is no [before] to compare with.
List<String> diffNotices(Planned? before, PlanResult after) {
  if (before == null) return [];
  final a = after is Planned ? after : null;
  final afterStops = a?.stops ?? const <Stop>[];
  final beforeIds = {for (final s in before.stops) s.id};
  final afterIds = {for (final s in afterStops) s.id};
  final added = [
    for (final s in afterStops)
      if (!beforeIds.contains(s.id)) s
  ];
  final auto = added.where((s) => !s.userAdded).map((s) => s.name).toList();
  final user = added.where((s) => s.userAdded).map((s) => s.name).toList();

  // Prayers that were met at the destination and now need a stop.
  final was = {for (final c in before.coverage) c.window.prayer: c.kind};
  final pushed = <String>{
    for (final c in a?.coverage ?? const <PrayerCoverage>[])
      if (was[c.window.prayer] == CoverageKind.destination &&
          c.kind == CoverageKind.stop)
        _cap(c.window.prayer)
  };

  final out = <String>[];
  if (user.isNotEmpty && (pushed.isNotEmpty || auto.isNotEmpty)) {
    out.add('Adding ${user.join(', ')}'
        '${pushed.isEmpty ? '' : ' pushes arrival past ${pushed.join(' and ')}'}'
        '${auto.isEmpty ? '' : '; added ${auto.join(', ')}'}');
  } else if (user.isEmpty && auto.isNotEmpty) {
    out.add('Added ${auto.join(', ')}');
  }
  for (final s in before.stops) {
    if (!afterIds.contains(s.id)) {
      out.add('Removed stop ${s.name} (no longer needed)');
    }
  }
  for (final c in a?.coverage ?? const <PrayerCoverage>[]) {
    if (c.kind == CoverageKind.atRisk &&
        was[c.window.prayer] != CoverageKind.atRisk) {
      out.add('${_cap(c.window.prayer)} is now at risk: ${c.reason}');
    }
  }
  return out;
}
