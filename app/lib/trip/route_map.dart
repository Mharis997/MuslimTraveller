import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../osm/endpoints.dart';

/// Google Maps directions hand-off to [to].
Uri mapsLink(LatLng to) => Uri.parse(
  'https://www.google.com/maps/dir/?api=1'
  '&destination=${to.lat},${to.lng}&travelmode=driving',
);

/// Opens [uri] outside the app (a new tab on the web).
Future<bool> launchExternal(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// A pin on the overview map; [type] null means start or destination.
class RouteMarker {
  final LatLng at;
  final StopType? type;
  const RouteMarker(this.at, this.type);
}

Color _colour(StopType? t) => switch (t) {
  null => Colors.red,
  StopType.mosque => Colors.green,
  StopType.tea => Colors.orange,
  StopType.fuel => Colors.blue,
  StopType.prayerStop => Colors.purple,
};

ll.LatLng _ll(LatLng p) => ll.LatLng(p.lat, p.lng);

/// OpenStreetMap overview of the route. An empty [tileUrl] draws no tiles.
class RouteMap extends StatelessWidget {
  const RouteMap({
    super.key,
    required this.line,
    required this.markers,
    this.tileUrl = osmTileUrl,
    Future<bool> Function(Uri)? launch,
  }) : launch = launch ?? launchExternal;
  final List<LatLng> line;
  final List<RouteMarker> markers;
  final String tileUrl;

  /// Opens the attribution link (tests replace it).
  final Future<bool> Function(Uri) launch;

  @override
  Widget build(BuildContext context) {
    if (line.isEmpty) return const SizedBox();
    final pts = [for (final p in line) _ll(p)];
    final camera = pts.length == 1
        ? CameraFit.coordinates(coordinates: pts, maxZoom: 14, minZoom: 14)
        : CameraFit.coordinates(
            coordinates: pts,
            padding: const EdgeInsets.all(32),
          );
    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(initialCameraFit: camera),
          children: [
            if (tileUrl.isNotEmpty)
              TileLayer(
                urlTemplate: tileUrl,
                userAgentPackageName: 'com.muslimtraveller.app',
              ),
            PolylineLayer(
              polylines: [
                Polyline(
                  points: pts,
                  strokeWidth: 4,
                  color: Colors.blue.shade700,
                ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final m in markers)
                  Marker(
                    point: _ll(m.at),
                    width: 24,
                    height: 24,
                    child: Icon(
                      Icons.location_on,
                      key: const ValueKey('route-marker'),
                      color: _colour(m.type),
                      size: 24,
                    ),
                  ),
              ],
            ),
          ],
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Semantics(
            link: true,
            child: GestureDetector(
              onTap: () =>
                  launch(Uri.parse('https://www.openstreetmap.org/copyright'))
                      .catchError((_) => false),
              child: const ColoredBox(
                color: Color(0xB3FFFFFF),
                child: Padding(
                  padding: EdgeInsets.all(2),
                  child: Text(
                    '© OpenStreetMap contributors',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.black87,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
