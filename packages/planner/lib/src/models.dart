import 'dart:math';

/// A WGS84 position in degrees.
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

/// The five daily prayers.
enum Prayer { fajr, dhuhr, asr, maghrib, isha }

/// What a stop is: a mosque, the user's tea or fuel break, or a generic
/// prayer stop (e.g. a fuel station) when no mosque is on the route.
enum StopType { mosque, tea, fuel, prayerStop }

/// A place returned by `PlaceSearch`.
class PlaceCandidate {
  final String placeId, name;
  final LatLng location;
  final double? rating;

  /// The round-trip detour: leaving the route, visiting, and rejoining it.
  /// The planner adds half of it to the time the route passes the place.
  final Duration detour;
  const PlaceCandidate({
    required this.placeId,
    required this.name,
    required this.location,
    this.rating,
    this.detour = Duration.zero,
  });
}

/// A stop on the trip.
class Stop {
  /// The place's [PlaceCandidate.placeId] for planned stops; the caller's id
  /// for user stops. `diffNotices` matches stops by id.
  final String id;
  final StopType type;
  final String name;
  final LatLng location;

  /// Time spent at the stop, prayers included; never negative.
  final Duration dwell;

  /// The prayers prayed here. In a `Planned` result this is derived from
  /// `Planned.coverage`, the source of truth; on input it is only a hint.
  final List<Prayer> covers;

  /// Up to three other places that fit, for the user to swap in.
  final List<PlaceCandidate> alternatives;

  /// Whether the user added this stop rather than the planner. A user-added
  /// mosque is trusted as a mosque without a nearby check; a user tea or fuel
  /// stop needs a mosque within 500 m to count for prayer.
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

  /// A copy with [dwell] and/or [covers] replaced.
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

/// What the user asked for: a trip and its breaks.
class TripRequest {
  final LatLng origin, destination;

  /// Departure time in UTC. A departure in the past is moved to now.
  final DateTime departure;

  /// The user's breaks, in route order; each dwell must not be negative.
  final List<Stop> userStops;

  /// Prayers already prayed: these skip only windows already open at planning
  /// time (`now`), never later windows of the same prayer. With combining on,
  /// a pair ticked together also skips the later prayer of that pair.
  final Set<Prayer> alreadyPrayed;
  const TripRequest({
    required this.origin,
    required this.destination,
    required this.departure,
    this.userStops = const [],
    this.alreadyPrayed = const {},
  });
}
