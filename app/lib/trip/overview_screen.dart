import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../strings.dart';
import 'format.dart';
import 'trip_controller.dart';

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
  }) : mapBuilder = mapBuilder ?? _googleMap,
       launch = launch ?? launchUrl;
  final Planned plan;
  final List<String> notices;
  final TripController controller;
  final Widget Function(Planned) mapBuilder;
  final Future<bool> Function(Uri) launch;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  TripController get c => widget.controller;
  late Planned _plan = widget.plan;
  late List<String> _notices = widget.notices;
  late PlanState _seen;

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

  // shortcut: Accept only opens Google Maps to the first stop; tracking, notifications and per-leg flow arrive in Plan 4
  Future<void> _accept() async {
    final at = _plan.stops.isEmpty
        ? _plan.route.legs.last.points.last
        : _plan.stops.first.location;
    var ok = false;
    try {
      ok = await widget.launch(
        Uri.parse('google.navigation:q=${at.lat},${at.lng}&mode=d'),
      );
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(S.mapsFailed)));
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

gm.LatLng _gm(LatLng p) => gm.LatLng(p.lat, p.lng);

gm.Marker _marker(String id, LatLng at, double hue) => gm.Marker(
  markerId: gm.MarkerId(id),
  position: _gm(at),
  icon: gm.BitmapDescriptor.defaultMarkerWithHue(hue),
);

Widget _googleMap(Planned p) {
  final line = p.timeline.polyline;
  if (line.isEmpty) return const SizedBox();
  double lo(double Function(LatLng) f) =>
      line.map(f).reduce((a, b) => a < b ? a : b);
  double hi(double Function(LatLng) f) =>
      line.map(f).reduce((a, b) => a > b ? a : b);
  final bounds = gm.LatLngBounds(
    southwest: gm.LatLng(lo((q) => q.lat), lo((q) => q.lng)),
    northeast: gm.LatLng(hi((q) => q.lat), hi((q) => q.lng)),
  );
  return gm.GoogleMap(
    initialCameraPosition: gm.CameraPosition(target: _gm(line.first), zoom: 8),
    onMapCreated: (m) =>
        m.moveCamera(gm.CameraUpdate.newLatLngBounds(bounds, 48)),
    polylines: {
      gm.Polyline(
        polylineId: const gm.PolylineId('route'),
        points: [for (final q in line) _gm(q)],
        width: 5,
      ),
    },
    markers: {
      _marker('start', line.first, gm.BitmapDescriptor.hueRed),
      _marker('end', line.last, gm.BitmapDescriptor.hueRed),
      for (final s in p.stops)
        _marker(s.id, s.location, switch (s.type) {
          StopType.mosque => gm.BitmapDescriptor.hueGreen,
          StopType.tea => gm.BitmapDescriptor.hueOrange,
          StopType.fuel => gm.BitmapDescriptor.hueAzure,
          StopType.prayerStop => gm.BitmapDescriptor.hueViolet,
        }),
    },
  );
}
