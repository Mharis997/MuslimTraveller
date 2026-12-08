import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../osm/endpoints.dart';
import '../strings.dart';
import 'arrived_screen.dart';
import 'format.dart';
import 'report_screen.dart';
import 'route_map.dart';
import 'trip_controller.dart' show errorText;
import 'trip_session.dart';

/// Speed in m/s for [p]. Browsers report an unknown speed as 0, so a
/// non-positive one is estimated from the previous fix; with none, it is
/// unknown (infinite), which never counts as stopped.
@visibleForTesting
double speedOf(Position p, Position? prev) {
  if (p.speed > 0) return p.speed;
  if (prev == null) return double.infinity;
  final dt = p.timestamp.difference(prev.timestamp).inMilliseconds / 1000;
  if (dt <= 0) return double.infinity;
  return distanceMeters(
        LatLng(prev.latitude, prev.longitude),
        LatLng(p.latitude, p.longitude),
      ) /
      dt;
}

Future<void> _wakelock(bool on) => WakelockPlus.toggle(enable: on);

/// The device GPS as (position, speed in m/s).
Stream<(LatLng, double)> _gps() {
  Position? prev;
  return Geolocator.getPositionStream(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  ).map((p) {
    final v = speedOf(p, prev);
    prev = p;
    return (LatLng(p.latitude, p.longitude), v);
  });
}

/// The trip being driven: the current leg, progress, prayer deadlines.
class TripScreen extends StatefulWidget {
  const TripScreen({
    super.key,
    required this.session,
    required this.planner,
    this.positions,
    Future<bool> Function(Uri)? launch,
    this.keepScreenOn = false,
    this.tileUrl = osmTileUrl,
    this.exitTo,
    this.onExit,
    Future<void> Function(bool on)? wakeLock,
  }) : launch = launch ?? launchExternal,
       wakeLock = wakeLock ?? _wakelock;
  final TripSession session;

  /// A fresh planner per re-plan.
  final TripPlanner Function() planner;

  /// Null uses the device GPS.
  final Stream<(LatLng, double)>? positions;
  final Future<bool> Function(Uri) launch;
  final bool keepScreenOn;

  /// Turns the screen wake lock on or off (tests replace it).
  final Future<void> Function(bool on) wakeLock;
  final String tileUrl;

  /// Where the trip's end leads; null pops back to the first route (Edit).
  final WidgetBuilder? exitTo;

  /// Called as the trip's end leads away from this screen.
  final VoidCallback? onExit;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  TripSession get s => widget.session;
  StreamSubscription<(LatLng, double)>? _sub;
  Timer? _tick;
  AppLifecycleListener? _life;
  LatLng? _here;
  bool _replanning = false;
  String? _note;
  int? _arrivedShown; // the leg whose Arrived screen has been opened
  late int _legIndex = s.trip.current;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    s.addListener(_changed);
    _sub = (widget.positions ?? _gps()).listen(
      (e) {
        _here = e.$1;
        s.onPosition(e.$1, e.$2);
      },
      onError: (_) {
        // No location: hide progress; everything else keeps working.
        s.progress = null;
        if (mounted) setState(() {});
      },
    );
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    if (widget.keepScreenOn) {
      _wake(true);
      // Browsers drop the wake lock while the tab is hidden (the Google Maps
      // hand-off): take it again on return.
      _life = AppLifecycleListener(onResume: () => _wake(true));
    }
  }

  @override
  void dispose() {
    s.removeListener(_changed);
    _sub?.cancel();
    _tick?.cancel();
    _life?.dispose();
    if (widget.keepScreenOn) _wake(false);
    super.dispose();
  }

  Future<void> _wake(bool on) async {
    try {
      await widget.wakeLock(on);
    } catch (_) {} // not every browser has a wake lock
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (s.trip.current != _legIndex) {
        _legIndex = s.trip.current;
        _note = null;
      }
    });
    if (s.saveFailed) {
      s.saveFailed = false;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(S.startFailed)));
    }
    final nav = Navigator.of(context);
    if (s.trip.completed) {
      if (_reported) return;
      _reported = true;
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ReportScreen(
            trip: s.trip,
            tileUrl: widget.tileUrl,
            onDone: () => _exit(nav),
          ),
        ),
      );
    } else if (!s.finished &&
        s.leg.actualArrival != null &&
        _arrivedShown != s.trip.current) {
      _showArrived();
    }
  }

  void _showArrived() {
    _arrivedShown = s.trip.current;
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ArrivedScreen(session: s)));
  }

  void _exit(NavigatorState nav) {
    widget.onExit?.call();
    final to = widget.exitTo;
    if (to == null) {
      nav.popUntil((r) => r.isFirst);
    } else {
      nav.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: to),
        (_) => false,
      );
    }
  }

  Future<void> _openMaps() async {
    var ok = false;
    try {
      ok = await widget.launch(mapsLink(s.leg.to));
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(S.mapsFailed)));
    }
  }

  Future<void> _endTrip() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: const Text(S.endTripQuestion),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(S.endTrip),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final nav = Navigator.of(context);
    await s.endTrip();
    _exit(nav);
  }

  Future<void> _replan() async {
    final here = _here;
    if (here == null || _replanning) return;
    setState(() {
      _replanning = true;
      _note = null;
    });
    final legs = s.trip.legs, cur = s.trip.current;
    final reached = s.leg.actualArrival;
    // The trip moved on while planning: the answer is for an old state.
    bool stale() =>
        !mounted ||
        s.finished ||
        !identical(legs, s.trip.legs) ||
        cur != s.trip.current ||
        reached != s.leg.actualArrival;
    final planner = widget.planner();
    PlanResult? r;
    String? error;
    try {
      r = await planner.plan(s.replanRequest(here));
    } catch (e) {
      error = S.couldntPlan(errorText(e));
    }
    if (!mounted) return;
    setState(() => _replanning = false);
    if (stale()) return;
    switch (r) {
      case null:
        setState(() => _note = error);
      case NoPrayerAtRisk():
        await s.continueToDestination();
        if (mounted) setState(() => _note = S.noRisk);
      case Planned():
        final ok = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          builder: (_) => ReplanSheet(plan: r as Planned),
        );
        if (ok == true && !stale()) await s.continueWith(r, planner.settings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = s.trip, l = s.leg, p = s.progress, risk = s.atRisk;
    final theme = Theme.of(context);
    final big = theme.textTheme.headlineSmall,
        body = theme.textTheme.titleLarge;
    final total = t.legs.fold<int>(0, (a, x) => a + x.distanceMeters);
    final before = t.legs
        .take(t.current)
        .fold<int>(0, (a, x) => a + x.distanceMeters);
    final isLast = t.current == t.legs.length - 1;
    final deadline = s.nextPrayerLeg;
    final legStart = t.current == 0
        ? t.startedAt
        : (t.legs[t.current - 1].actualDeparture ?? l.plannedStart);
    final line = [for (final x in t.legs) ...x.points];
    return PopScope(
      canPop: false, // leaving mid-trip goes through End trip
      child: Scaffold(
        appBar: AppBar(
          title: const Text(S.appName),
          automaticallyImplyLeading: false,
        ),
        body: ListView(
          children: [
            if (risk != null)
              Card(
                color: theme.colorScheme.errorContainer,
                child: ListTile(
                  leading: const Icon(Icons.warning),
                  title: Text(S.prayerAtRisk(risk), style: body),
                  trailing: FilledButton(
                    onPressed: _replanning ? null : _replan,
                    child: const Text(S.replan),
                  ),
                ),
              ),
            if (_note != null)
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: ListTile(title: Text(_note!, style: body)),
              ),
            SizedBox(
              height: 200,
              child: RouteMap(
                line: line,
                tileUrl: widget.tileUrl,
                markers: [
                  if (line.isNotEmpty) RouteMarker(line.first, null),
                  for (final x in t.legs) RouteMarker(x.to, x.type),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (s.finished)
                    Text(S.tripCompleted, style: theme.textTheme.headlineMedium)
                  else
                    Text(l.name, style: theme.textTheme.headlineMedium),
                  if (p != null && !s.finished) ...[
                    Text(S.eta(hhmm(p.eta)), style: big),
                    LinearProgressIndicator(
                      value: l.distanceMeters == 0
                          ? 1
                          : p.doneMeters / l.distanceMeters,
                    ),
                    Text(
                      S.kmLine(km(p.doneMeters), km(p.remainingMeters)),
                      style: body,
                    ),
                    if (!isLast)
                      Text(
                        S.destinationEta(
                          t.legs.last.name,
                          // Later legs keep their planned spacing.
                          hhmm(
                            t.legs.last.plannedArrival.add(
                              p.eta.difference(l.plannedArrival),
                            ),
                          ),
                        ),
                        style: body,
                      ),
                    LinearProgressIndicator(
                      value: total == 0 ? 1 : (before + p.doneMeters) / total,
                    ),
                    Text(
                      S.kmLine(
                        km(before + p.doneMeters),
                        km(total - before - p.doneMeters),
                      ),
                      style: body,
                    ),
                  ],
                  if (deadline != null)
                    Text(
                      S.prayBy(
                        deadline.deadlinePrayer!,
                        hhmm(deadline.deadline!),
                      ),
                      style: big,
                    ),
                  Text(S.tripStart(hhmm(t.startedAt)), style: body),
                  Text(S.legStart(hhmm(legStart)), style: body),
                  Text(
                    S.elapsed(hoursMinutes(s.now().difference(t.startedAt))),
                    style: body,
                  ),
                ],
              ),
            ),
          ],
        ),
        persistentFooterButtons: [
          if (!s.finished) ...[
            OutlinedButton(
              onPressed: _openMaps,
              child: const Text(S.openInMaps),
            ),
            FilledButton(
              onPressed: () =>
                  l.actualArrival == null ? s.arrived() : _showArrived(),
              child: const Text(S.arrived),
            ),
            TextButton(onPressed: _endTrip, child: const Text(S.endTrip)),
          ],
        ],
      ),
    );
  }
}

/// A re-plan's new stops and prayers, to accept (true) or cancel.
class ReplanSheet extends StatelessWidget {
  const ReplanSheet({super.key, required this.plan});
  final Planned plan;

  @override
  Widget build(BuildContext context) {
    final tl = plan.timeline;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text(S.stopsHeader)),
            for (final (i, st) in plan.stops.indexed)
              ListTile(
                title: Text(st.name),
                subtitle: Text(
                  '${S.stopType(st.type)} · ${hhmm(tl.arrivalAt(i))}',
                ),
              ),
            const ListTile(title: Text(S.prayersHeader)),
            for (final c in plan.coverage)
              ListTile(
                title: Text(S.prayerName(c.window.prayer)),
                subtitle: Text(coverageLabel(c, plan.stops)),
              ),
            OverflowBar(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text(S.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text(S.accept),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
