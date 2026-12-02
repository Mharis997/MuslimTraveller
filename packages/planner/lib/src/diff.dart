import 'models.dart';
import 'planner.dart';

String _cap(Prayer p) => p.name[0].toUpperCase() + p.name.substring(1);

/// Human-readable changes between two plans of the same trip. Stops are
/// matched by [Stop.id]. Empty when there is no [before] to compare with.
///
/// A [NoPrayerAtRisk] counts as a plan with no automatic stops in which every
/// prayer is met at the destination or was already prayed.
List<String> diffNotices(PlanResult? before, PlanResult after) {
  if (before == null) return [];
  final b = before is Planned ? before : null;
  final a = after is Planned ? after : null;
  final beforeStops = b?.stops ?? const <Stop>[];
  final afterStops = a?.stops ?? const <Stop>[];
  final beforeIds = {for (final s in beforeStops) s.id};
  final afterIds = {for (final s in afterStops) s.id};
  final added = [
    for (final s in afterStops)
      if (!beforeIds.contains(s.id)) s
  ];
  final auto = added.where((s) => !s.userAdded).map((s) => s.name).toList();
  final user = added.where((s) => s.userAdded).map((s) => s.name).toList();

  // Prayers that were met at the destination and now need a stop.
  final was = {
    for (final c in b?.coverage ?? const []) c.window.prayer: c.kind
  };
  CoverageKind? wasKind(Prayer p) =>
      b == null ? CoverageKind.destination : was[p];
  final pushed = <String>{
    for (final c in a?.coverage ?? const <PrayerCoverage>[])
      if (wasKind(c.window.prayer) == CoverageKind.destination &&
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
  for (final s in beforeStops) {
    // NoPrayerAtRisk lists no stops: the user's own stops are still there.
    if (!afterIds.contains(s.id) && (a != null || !s.userAdded)) {
      out.add('Removed stop ${s.name} (no longer needed)');
    }
  }
  for (final c in a?.coverage ?? const <PrayerCoverage>[]) {
    if (c.kind == CoverageKind.atRisk &&
        wasKind(c.window.prayer) != CoverageKind.atRisk) {
      out.add('${_cap(c.window.prayer)} is now at risk: ${c.reason}');
    }
  }
  return out;
}
