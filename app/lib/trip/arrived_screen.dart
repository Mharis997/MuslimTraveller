import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import 'format.dart';
import 'trip_record.dart';
import 'trip_session.dart';

/// At a stop: its name, when the user got there, the prayers due, and
/// Start journey to the next leg.
class ArrivedScreen extends StatelessWidget {
  const ArrivedScreen({super.key, required this.session});
  final TripSession session;

  @override
  Widget build(BuildContext context) {
    final l = session.leg, big = Theme.of(context).textTheme.headlineMedium;
    return Scaffold(
      appBar: AppBar(title: const Text(S.arrived)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(l.name, style: big),
          if (l.actualArrival != null)
            Text(S.arrivedAt(hhmm(l.actualArrival!)), style: big),
          if (l.covers.isNotEmpty)
            Text(
              S.prayersDue(l.covers.map(S.prayerName).join(', ')),
              style: big,
            ),
        ],
      ),
      persistentFooterButtons: [
        FilledButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            await session.startJourney();
            nav.pop();
          },
          child: const Text(S.startJourney),
        ),
      ],
    );
  }
}

// shortcut: placeholder until the Task 7 report replaces it.
class TripReportScreen extends StatelessWidget {
  const TripReportScreen({super.key, required this.trip, required this.onDone});
  final TripRecord trip;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(S.tripCompleted),
      automaticallyImplyLeading: false,
    ),
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        S.tripCompleted,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
    ),
    persistentFooterButtons: [
      FilledButton(onPressed: onDone, child: const Text(S.edit)),
    ],
  );
}
