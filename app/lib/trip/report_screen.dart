import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../osm/endpoints.dart';
import '../strings.dart';
import 'format.dart';
import 'print_stub.dart' if (dart.library.js_interop) 'print_web.dart';
import 'report.dart';
import 'route_map.dart';
import 'trip_record.dart';

/// A finished (or ended-early) trip. [onDone], when set, adds an Edit button
/// that leads back to planning; otherwise the app bar back button is used.
class ReportScreen extends StatelessWidget {
  const ReportScreen({
    super.key,
    required this.trip,
    required this.prayerDwell,
    this.onPrint,
    this.share,
    this.onDone,
    this.tileUrl = osmTileUrl,
  });
  final TripRecord trip;
  final Duration prayerDwell;
  final void Function()? onPrint;
  final Future<void> Function(String text)? share;
  final VoidCallback? onDone;
  final String tileUrl;

  Future<void> _share(BuildContext context, String text) async {
    final m = ScaffoldMessenger.of(context);
    try {
      await (share ?? shareText)(text);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      m.showSnackBar(const SnackBar(content: Text(S.copied)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = TripReport(trip, prayerDwell: prayerDwell);
    final th = Theme.of(context), t = trip;
    String h(DateTime? d) => d == null ? S.notRecorded : hhmm(d);
    final line = [for (final l in t.legs) ...l.points];
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.tripReport),
        automaticallyImplyLeading: onDone == null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            t.completed ? S.tripCompleted : S.tripEnded,
            style: th.textTheme.headlineMedium,
          ),
          Text('${t.origin.name} → ${t.destination.name}'),
          Text(S.startEnd(h(t.startedAt), h(t.endedAt))),
          if (t.legs.isNotEmpty)
            Text(
              S.planned(
                S.startEnd(
                  h(t.legs.first.plannedStart),
                  h(t.legs.last.plannedArrival),
                ),
              ),
            ),
          Text(S.totalLine(hoursMinutes(r.total))),
          Text(
            S.drivingStopped(hoursMinutes(r.driving), hoursMinutes(r.stopped)),
          ),
          Text(S.distanceLine(km(r.distanceMeters))),
          SizedBox(
            height: 240,
            child: RouteMap(
              line: line,
              tileUrl: tileUrl,
              markers: [
                if (line.isNotEmpty) RouteMarker(line.first, null),
                for (final l in t.legs) RouteMarker(l.to, l.type),
              ],
            ),
          ),
          for (final l in t.legs) _StopRow(l, prayerDwell),
          const ListTile(title: Text(S.prayersHeader)),
          for (final p in r.prayers)
            ListTile(
              title: Text(S.prayerName(p.prayer)),
              subtitle: Text('${p.stopName} · ${p.label}'),
            ),
        ],
      ),
      persistentFooterButtons: [
        OutlinedButton(
          onPressed: onPrint ?? printPage,
          child: const Text(S.print),
        ),
        OutlinedButton(
          onPressed: () => _share(context, r.asText()),
          child: const Text(S.share),
        ),
        if (onDone != null)
          FilledButton(onPressed: onDone, child: const Text(S.edit)),
      ],
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow(this.l, this.dwell);
  final TripLeg l;
  final Duration dwell;

  @override
  Widget build(BuildContext context) {
    String h(DateTime? d) => d == null ? S.notRecorded : hhmm(d);
    final type = l.type == null ? S.atDestination : S.stopType(l.type!);
    return ListTile(
      title: Text(l.name),
      isThreeLine: true,
      subtitle: Text(
        [
          '$type · ${l.to.lat.toStringAsFixed(5)}, ${l.to.lng.toStringAsFixed(5)}',
          S.arrivalLine(h(l.actualArrival), S.planned(h(l.plannedArrival))),
          if (l.type != null)
            S.departureLine(
              h(l.actualDeparture),
              S.planned(h(l.plannedDeparture)),
            ),
          if (l.actualArrival != null && l.actualDeparture != null)
            S.dwellLine(
              l.actualDeparture!
                  .difference(l.actualArrival!)
                  .inMinutes
                  .toString(),
            ),
          if (l.covers.isNotEmpty)
            S.coversLine(
              [for (final p in l.covers) S.prayerName(p)].join(', '),
            ),
        ].join('\n'),
      ),
    );
  }
}
