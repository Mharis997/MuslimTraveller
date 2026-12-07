import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/strings.dart';
import 'package:muslim_traveller/trip/history_screen.dart';
import 'package:muslim_traveller/trip/report_screen.dart';
import 'package:muslim_traveller/trip/route_map.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muslim_traveller/trip/trip_controller.dart';

import 'trip_fixtures.dart';

const dwell = Duration(minutes: 20);

TripRecord trip(String id, DateTime start, {String? dest}) {
  final r = TripRecord.fromPlan(
    fixturePlan(),
    home,
    dest == null ? away : NamedPlace(dest, away.location),
    id: id,
    startedAt: start,
  );
  r.legs[0]
    ..actualArrival = start.add(const Duration(hours: 1))
    ..actualDeparture = start.add(const Duration(hours: 1, minutes: 20));
  r.endedAt = start.add(const Duration(hours: 5));
  r.completed = true;
  return r;
}

Future<void> wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1200, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('report_screen_shows_sections', (t) async {
    await wide(t);
    await t.pumpWidget(
      MaterialApp(
        home: ReportScreen(
          trip: trip('a', t0),
          prayerDwell: dwell,
          tileUrl: '',
        ),
      ),
    );
    expect(find.text(S.tripCompleted), findsWidgets);
    expect(find.textContaining('Home'), findsWidgets);
    expect(find.textContaining('Away'), findsWidgets);
    expect(find.byType(RouteMap), findsOneWidget);
    expect(find.text('m1'), findsOneWidget); // a row per stop
    expect(find.text('tea'), findsOneWidget);
    expect(find.text('m2'), findsOneWidget);
    expect(find.textContaining(S.reachedInTime), findsOneWidget);
    expect(find.textContaining(S.notReached), findsWidgets);
    expect(find.textContaining('rayed'), findsNothing);
  });

  testWidgets('print_calls_handler', (t) async {
    await wide(t);
    var n = 0;
    await t.pumpWidget(
      MaterialApp(
        home: ReportScreen(
          trip: trip('a', t0),
          prayerDwell: dwell,
          tileUrl: '',
          onPrint: () => n++,
        ),
      ),
    );
    await t.tap(find.text(S.print));
    expect(n, 1);
  });

  testWidgets('share_falls_back_to_clipboard', (t) async {
    await wide(t);
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'Clipboard.setData') {
          copied = (c.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: ReportScreen(
          trip: trip('a', t0),
          prayerDwell: dwell,
          tileUrl: '',
          share: (_) async => throw UnsupportedError('no share'),
        ),
      ),
    );
    await t.tap(find.text(S.share));
    await t.pump();
    expect(copied, contains('Home'));
    expect(find.text(S.copied), findsOneWidget);
  });

  testWidgets('history_lists_trips_newest_first', (t) async {
    await wide(t);
    SharedPreferences.setMockInitialValues({});
    final store = await TripStore.load();
    await store.save(trip('old', t0, dest: 'Oldtown'));
    await store.save(
      trip('new', t0.add(const Duration(days: 1)), dest: 'Newtown'),
    );
    expect([for (final x in store.history) x.id], ['new', 'old']);
    await t.pumpWidget(
      MaterialApp(
        home: HistoryScreen(store: store, prayerDwell: dwell, tileUrl: ''),
      ),
    );
    expect(
      t.getTopLeft(find.textContaining('Newtown')).dy,
      lessThan(t.getTopLeft(find.textContaining('Oldtown')).dy),
    );
    await t.tap(find.textContaining('Oldtown'));
    await t.pumpAndSettle();
    expect(find.byType(ReportScreen), findsOneWidget);
    expect(find.textContaining('Oldtown'), findsWidgets);
  });
}
