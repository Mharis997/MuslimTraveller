import 'package:material_ui/material_ui.dart';

import '../osm/endpoints.dart';
import '../strings.dart';
import 'format.dart';
import 'report_screen.dart';
import 'trip_store.dart';

/// Saved trips, newest first.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    super.key,
    required this.store,
    required this.prayerDwell,
    this.tileUrl = osmTileUrl,
  });
  final TripStore store;
  final Duration prayerDwell;
  final String tileUrl;

  @override
  Widget build(BuildContext context) {
    final trips = store.history;
    return Scaffold(
      appBar: AppBar(title: const Text(S.historyTitle)),
      body: trips.isEmpty
          ? const Center(child: Text(S.noTrips))
          : ListView(
              children: [
                for (final t in trips)
                  ListTile(
                    title: Text('${t.origin.name} → ${t.destination.name}'),
                    subtitle: Text(
                      '${t.startedAt.toLocal().toString().substring(0, 10)} '
                      '${hhmm(t.startedAt)}'
                      '${t.completed ? '' : ' · ${S.tripEnded}'}',
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReportScreen(
                          trip: t,
                          prayerDwell: prayerDwell,
                          tileUrl: tileUrl,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
