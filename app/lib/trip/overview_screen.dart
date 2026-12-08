import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';

import '../strings.dart';
import 'format.dart';
import 'route_map.dart';
import 'trip_controller.dart';
import 'trip_record.dart';
import 'trip_store.dart';

/// The planned trip: map, stops with times, how each prayer is met.
///
/// [plan] and [notices] are only the first values: the screen follows the
/// controller so it never shows a plan a swap has replaced.
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({
    super.key,
    required this.plan,
    required this.notices,
    required this.controller,
    Widget Function(Planned)? mapBuilder,
    Future<bool> Function(Uri)? launch,
    this.trips,
    this.tripScreen,
  }) : mapBuilder = mapBuilder ?? _routeMap,
       launch = launch ?? launchExternal;
  final Planned plan;
  final List<String> notices;
  final TripController controller;
  final Widget Function(Planned) mapBuilder;
  final Future<bool> Function(Uri) launch;

  /// With both set, Accept starts the trip: it is saved and [tripScreen]
  /// replaces this screen.
  final TripStore? trips;
  final Widget Function(TripRecord)? tripScreen;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  TripController get c => widget.controller;
  late Planned _plan = widget.plan;
  late List<String> _notices = widget.notices;
  late PlanState _seen;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _seen = c.state;
    c.addListener(_onChange);
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    super.dispose();
  }

  Future<void> _onChange() async {
    final s = c.state;
    if (identical(s, _seen) || !mounted) return;
    _seen = s;
    switch (s) {
      case Done():
        setState(() {
          _plan = s.plan;
          _notices = s.notices;
        });
      case Planning() || Failed():
        setState(() {});
      case NoRisk() || Idle() when ModalRoute.of(context)?.isCurrent != true:
        setState(() {}); // never pop or dialog from under another route
      case NoRisk():
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: const Text(S.noRisk),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(S.ok),
              ),
            ],
          ),
        );
        if (mounted) await Navigator.of(context).maybePop();
      case Idle():
        await Navigator.of(context).maybePop();
    }
  }

  bool _swappable(Stop s) =>
      s.type == StopType.mosque && s.alternatives.isNotEmpty;

  Future<void> _swap(Stop s) async {
    final alt = await showModalBottomSheet<PlaceCandidate>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text(S.chooseMosque)),
          for (final a in s.alternatives)
            ListTile(
              title: Text(a.name),
              onTap: () => Navigator.of(ctx).pop(a),
            ),
        ],
      ),
    );
    if (alt != null) await c.swapMosque(s, alt);
  }

  Future<void> _accept() async {
    // A plan left open a while starts in the past: plan again from now.
    if (c.now().difference(_plan.timeline.departure) >
        const Duration(minutes: 10)) {
      await c.plan();
      return;
    }
    final at = _plan.stops.isEmpty
        ? c.destination?.location ?? _plan.route.legs.last.points.last
        : _plan.stops.first.location;
    final messenger = ScaffoldMessenger.of(context);
    // Opened first, still inside the tap, so the browser allows the tab.
    final launched = Future.sync(() => widget.launch(mapsLink(at)));
    final trips = widget.trips, screen = widget.tripScreen;
    final o = c.origin, d = c.destination;
    if (trips != null &&
        screen != null &&
        o != null &&
        d != null &&
        !_starting) {
      _starting = true; // one trip per Accept, however often it is tapped
      final now = c.now();
      final r = TripRecord.fromPlan(
        _plan,
        o,
        d,
        c.settings(),
        id: '${now.microsecondsSinceEpoch}',
        startedAt: now,
      );
      final nav = Navigator.of(context), self = ModalRoute.of(context);
      try {
        await trips.save(r);
        // Edit stays underneath, for when the trip ends.
        nav.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => screen(r)),
          (route) => route.isFirst && route != self,
        );
      } catch (_) {
        // Storage full or blocked: stay here so Accept can be tried again.
        _starting = false;
        messenger.showSnackBar(const SnackBar(content: Text(S.startFailed)));
      }
    }
    var ok = false;
    try {
      ok = await launched;
    } catch (_) {}
    if (!ok) {
      messenger.showSnackBar(const SnackBar(content: Text(S.mapsFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = c.state, p = _plan, tl = p.timeline;
    final busy = state is! Done;
    final error = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text(S.overviewTitle)),
      body: switch (state) {
        Failed(:final message) => Padding(
          padding: const EdgeInsets.all(16),
          child: Text(S.couldntPlan(message), style: TextStyle(color: error)),
        ),
        // Only Done has a current plan: anything else must not show one.
        Done() => Column(
          children: [
            SizedBox(height: 240, child: widget.mapBuilder(p)),
            Expanded(
              child: ListView(
                children: [
                  for (final n in _notices)
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: Text(n),
                      ),
                    ),
                  const ListTile(title: Text(S.stopsHeader)),
                  for (final (i, s) in p.stops.indexed)
                    ListTile(
                      title: Text(s.name),
                      subtitle: Text(
                        '${S.stopType(s.type)} · '
                        '${hhmm(tl.arrivalAt(i))}–${hhmm(tl.departureFrom(i))}',
                      ),
                      trailing: _swappable(s)
                          ? const Icon(Icons.swap_horiz)
                          : null,
                      onTap: _swappable(s) ? () => _swap(s) : null,
                    ),
                  const ListTile(title: Text(S.prayersHeader)),
                  for (final cov in p.coverage)
                    ListTile(
                      leading: cov.kind == CoverageKind.atRisk
                          ? Icon(Icons.warning, color: error)
                          : const Icon(Icons.check),
                      title: Text(S.prayerName(cov.window.prayer)),
                      subtitle: Text(coverageLabel(cov, p.stops)),
                    ),
                ],
              ),
            ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      persistentFooterButtons: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(S.edit),
        ),
        FilledButton(
          onPressed: busy ? null : _accept,
          child: const Text(S.accept),
        ),
      ],
    );
  }
}

Widget _routeMap(Planned p) {
  final line = [for (final l in p.route.legs) ...l.points];
  return RouteMap(
    line: line,
    markers: [
      if (line.isNotEmpty) RouteMarker(line.first, null),
      for (final s in p.stops) RouteMarker(s.location, s.type),
      if (line.isNotEmpty) RouteMarker(line.last, null),
    ],
  );
}
