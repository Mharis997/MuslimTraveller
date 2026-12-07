import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'trip_record.dart';

/// Trips in local storage: key `trips` is a JSON list, `activeTrip` an id.
class TripStore {
  final SharedPreferences _prefs;
  final List<TripRecord> _trips;
  String? _activeId;

  TripStore._(this._prefs, this._trips, this._activeId);

  static const keep = 20;

  static Future<TripStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('trips');
    try {
      final trips = raw == null
          ? <TripRecord>[]
          : [
              for (final j in jsonDecode(raw) as List)
                TripRecord.fromJson(Map<String, dynamic>.from(j as Map)),
            ];
      return TripStore._(prefs, trips, prefs.getString('activeTrip'));
    } catch (_) {
      // Corrupt or old data: start empty; the raw value stays until a save.
      return TripStore._(prefs, [], null);
    }
  }

  /// Every trip, newest start first.
  List<TripRecord> get history =>
      List.of(_trips)..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  TripRecord? get active {
    for (final t in _trips) {
      if (t.id == _activeId) return t;
    }
    return null;
  }

  /// Upserts by id; the trip is active until it has ended. Only the newest
  /// [keep] ended trips are kept.
  Future<void> save(TripRecord t) async {
    final i = _trips.indexWhere((x) => x.id == t.id);
    if (i < 0) {
      _trips.add(t);
    } else {
      _trips[i] = t;
    }
    final old = history.where((x) => x.endedAt != null).skip(keep).toSet();
    _trips.removeWhere(old.contains);
    _activeId = t.endedAt == null
        ? t.id
        : (_activeId == t.id ? null : _activeId);
    await _prefs.setString(
      'trips',
      jsonEncode([for (final x in _trips) x.toJson()]),
    );
    if (_activeId == null) {
      await _prefs.remove('activeTrip');
    } else {
      await _prefs.setString('activeTrip', _activeId!);
    }
  }
}
