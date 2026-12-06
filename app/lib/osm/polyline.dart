import 'package:planner/planner.dart';

/// Decodes a Google encoded polyline (precision 5).
List<LatLng> decodePolyline(String encoded) {
  final pts = <LatLng>[];
  var i = 0, lat = 0, lng = 0;
  int next() {
    var shift = 0, result = 0;
    int b;
    do {
      b = encoded.codeUnitAt(i++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
  }

  while (i < encoded.length) {
    lat += next();
    lng += next();
    pts.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return pts;
}

String encodePolyline(List<LatLng> pts) {
  final sb = StringBuffer();
  var pLat = 0, pLng = 0;
  void put(int v) {
    var n = v < 0 ? ~(v << 1) : v << 1;
    while (n >= 0x20) {
      sb.writeCharCode((0x20 | (n & 0x1f)) + 63);
      n >>= 5;
    }
    sb.writeCharCode(n + 63);
  }

  for (final p in pts) {
    final lat = (p.lat * 1e5).round(), lng = (p.lng * 1e5).round();
    put(lat - pLat);
    put(lng - pLng);
    pLat = lat;
    pLng = lng;
  }
  return sb.toString();
}
