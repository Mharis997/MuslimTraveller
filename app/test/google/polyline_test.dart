import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/google/polyline.dart';

void main() {
  test('polyline_round_trip', () {
    const s = r'_p~iF~ps|U_ulLnnqC_mqNvxq`@';
    final pts = decodePolyline(s);
    expect(pts.length, 3);
    final want = [(38.5, -120.2), (40.7, -120.95), (43.252, -126.453)];
    for (var i = 0; i < 3; i++) {
      expect(pts[i].lat, closeTo(want[i].$1, 1e-9));
      expect(pts[i].lng, closeTo(want[i].$2, 1e-9));
    }
    expect(encodePolyline(pts), s);
  });
}
