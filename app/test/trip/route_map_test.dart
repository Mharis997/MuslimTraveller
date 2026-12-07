import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muslim_traveller/trip/route_map.dart';
import 'package:planner/planner.dart';

void main() {
  test('maps_link_format', () {
    expect(
      mapsLink(const LatLng(24.86, 67.01)).toString(),
      'https://www.google.com/maps/dir/?api=1&destination=24.86,67.01&travelmode=driving',
    );
  });

  testWidgets('route_map_renders_markers_and_attribution', (t) async {
    const a = LatLng(24.86, 67.01), b = LatLng(26.0, 67.1);
    await t.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          height: 300,
          child: RouteMap(
            tileUrl: '',
            line: [a, b],
            markers: [
              RouteMarker(a, null),
              RouteMarker(LatLng(25.5, 67.05), StopType.mosque),
              RouteMarker(b, null),
            ],
          ),
        ),
      ),
    );
    await t.pump();
    expect(find.byKey(const ValueKey('route-marker')), findsNWidgets(3));
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
  });

  testWidgets('attribution_links_to_osm_copyright', (t) async {
    final got = <Uri>[];
    await t.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 300,
          child: RouteMap(
            tileUrl: '',
            line: const [LatLng(24.86, 67.01), LatLng(26.0, 67.1)],
            markers: const [],
            launch: (u) async {
              got.add(u);
              return true;
            },
          ),
        ),
      ),
    );
    await t.tap(find.text('© OpenStreetMap contributors'));
    expect(got, [Uri.parse('https://www.openstreetmap.org/copyright')]);
  });

  testWidgets('route_map_empty_line_is_blank', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: RouteMap(tileUrl: '', line: [], markers: []),
      ),
    );
    expect(find.byType(SizedBox), findsWidgets);
    expect(find.textContaining('OpenStreetMap'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
