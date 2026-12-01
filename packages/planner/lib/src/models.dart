import 'dart:math';

class LatLng {
  final double lat, lng;
  const LatLng(this.lat, this.lng);
}

/// Haversine great-circle distance in meters.
double distanceMeters(LatLng a, LatLng b) {
  const r = 6371000.0;
  double rad(double d) => d * pi / 180;
  final dLat = rad(b.lat - a.lat), dLng = rad(b.lng - a.lng);
  final h = pow(sin(dLat / 2), 2) +
      cos(rad(a.lat)) * cos(rad(b.lat)) * pow(sin(dLng / 2), 2);
  return 2 * r * asin(sqrt(h));
}

enum Prayer { fajr, dhuhr, asr, maghrib, isha }

enum StopType { mosque, tea, fuel, prayerStop }

class PlaceCandidate {
  final String placeId, name;
  final LatLng location;
  final double? rating;
  final Duration detour;
  const PlaceCandidate({
    required this.placeId,
    required this.name,
    required this.location,
    this.rating,
    this.detour = Duration.zero,
  });
}

class Stop {
  final String id;
  final StopType type;
  final String name;
  final LatLng location;
  final Duration dwell;
  final List<Prayer> covers;
  final List<PlaceCandidate> alternatives;
  final bool userAdded;
  const Stop({
    required this.id,
    required this.type,
    required this.name,
    required this.location,
    required this.dwell,
    this.covers = const [],
    this.alternatives = const [],
    this.userAdded = false,
  });

  Stop copyWith({Duration? dwell, List<Prayer>? covers}) => Stop(
        id: id,
        type: type,
        name: name,
        location: location,
        dwell: dwell ?? this.dwell,
        covers: covers ?? this.covers,
        alternatives: alternatives,
        userAdded: userAdded,
      );
}

class TripRequest {
  final LatLng origin, destination;
  final DateTime departure; // UTC
  final List<Stop> userStops;
  final Set<Prayer> alreadyPrayed;
  const TripRequest({
    required this.origin,
    required this.destination,
    required this.departure,
    this.userStops = const [],
    this.alreadyPrayed = const {},
  });
}
