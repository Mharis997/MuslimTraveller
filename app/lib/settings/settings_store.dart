import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:flutter/foundation.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _M = adhan.CalculationMethodParameters;

/// Every selectable method (all but `other`), keyed by adhan's enum name.
final Map<String, adhan.CalculationParameters Function()> methodFactories = {
  'algerian': _M.algerian,
  'dubai': _M.dubai,
  'egyptian': _M.egyptian,
  'france': _M.france,
  'gulfRegion': _M.gulfRegion,
  'indonesian': _M.indonesian,
  'jafari': _M.jafari,
  'jordan': _M.jordan,
  'karachi': _M.karachi,
  'kuwait': _M.kuwait,
  'moonsightingCommittee': _M.moonsightingCommittee,
  'morocco': _M.morocco,
  'muslimWorldLeague': _M.muslimWorldLeague,
  'northAmerica': _M.northAmerica,
  'portugal': _M.portugal,
  'qatar': _M.qatar,
  'russia': _M.russia,
  'singapore': _M.singapore,
  'tehran': _M.tehran,
  'tunisia': _M.tunisia,
  'turkiye': _M.turkiye,
  'ummAlQura': _M.ummAlQura,
};

class AppSettings {
  final bool onboarded;
  final String countryIso2;
  final Madhab2 madhab;

  /// adhan `CalculationMethod.name`; null means the country's default.
  final String? methodOverride;
  final bool? combineOverride;
  final IshaDeadline ishaDeadline;
  final bool keepScreenOn;

  const AppSettings({
    this.onboarded = false,
    this.countryIso2 = '',
    this.madhab = Madhab2.hanafi,
    this.methodOverride,
    this.combineOverride,
    this.ishaDeadline = IshaDeadline.fajr,
    this.keepScreenOn = false,
  });

  /// Pass null to clear an override: the overrides are set through
  /// [clearMethod] / [clearCombine] so that "unchanged" stays distinct.
  AppSettings copyWith({
    bool? onboarded,
    String? countryIso2,
    Madhab2? madhab,
    String? methodOverride,
    bool clearMethod = false,
    bool? combineOverride,
    bool clearCombine = false,
    IshaDeadline? ishaDeadline,
    bool? keepScreenOn,
  }) => AppSettings(
    onboarded: onboarded ?? this.onboarded,
    countryIso2: countryIso2 ?? this.countryIso2,
    madhab: madhab ?? this.madhab,
    methodOverride: clearMethod
        ? null
        : (methodOverride ?? this.methodOverride),
    combineOverride: clearCombine
        ? null
        : (combineOverride ?? this.combineOverride),
    ishaDeadline: ishaDeadline ?? this.ishaDeadline,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
  );

  PlannerSettings toPlanner({LatLng? at}) {
    final base = defaultSettings(
      countryIso2: countryIso2,
      madhab: madhab,
      lat: at?.lat,
      lng: at?.lng,
    );
    final factory = methodFactories[methodOverride];
    final params = factory == null
        ? base.params
        // Re-apply what defaultSettings set on the country's params.
        : (factory()
            ..madhab = base.params.madhab
            ..polarCircleResolution = base.params.polarCircleResolution);
    if (factory != null && at != null) {
      params.highLatitudeRule = base.params.highLatitudeRule;
    }
    return PlannerSettings(
      params: params,
      madhab: madhab,
      combine: combineOverride ?? base.combine,
      ishaDeadline: ishaDeadline,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.onboarded == onboarded &&
      other.countryIso2 == countryIso2 &&
      other.madhab == madhab &&
      other.methodOverride == methodOverride &&
      other.combineOverride == combineOverride &&
      other.ishaDeadline == ishaDeadline &&
      other.keepScreenOn == keepScreenOn;

  @override
  int get hashCode => Object.hash(
    onboarded,
    countryIso2,
    madhab,
    methodOverride,
    combineOverride,
    ishaDeadline,
    keepScreenOn,
  );
}

class SettingsStore extends ChangeNotifier {
  SettingsStore._(this._prefs, this._value);

  final SharedPreferences _prefs;
  AppSettings _value;

  AppSettings get value => _value;

  static Future<SettingsStore> load() async {
    final p = await SharedPreferences.getInstance();
    T pick<T extends Enum>(List<T> all, String key, T fallback) {
      final name = p.getString(key);
      return all.where((e) => e.name == name).firstOrNull ?? fallback;
    }

    // Typed getters throw on a wrong-typed stored value; treat as unset.
    T? safe<T>(T? Function() read) {
      try {
        return read();
      } catch (_) {
        return null;
      }
    }

    final method = safe(() => p.getString('methodOverride'));
    return SettingsStore._(
      p,
      AppSettings(
        onboarded: safe(() => p.getBool('onboarded')) ?? false,
        countryIso2: safe(() => p.getString('country')) ?? '',
        madhab:
            safe(() => pick(Madhab2.values, 'madhab', Madhab2.hanafi)) ??
            Madhab2.hanafi,
        methodOverride: methodFactories.containsKey(method) ? method : null,
        combineOverride: safe(() => p.getBool('combineOverride')),
        ishaDeadline:
            safe(
              () =>
                  pick(IshaDeadline.values, 'ishaDeadline', IshaDeadline.fajr),
            ) ??
            IshaDeadline.fajr,
        keepScreenOn: safe(() => p.getBool('keepScreenOn')) ?? false,
      ),
    );
  }

  Future<void> save(AppSettings s) async {
    _value = s;
    await _prefs.setString('country', s.countryIso2);
    await _prefs.setString('madhab', s.madhab.name);
    await _setOrRemove('methodOverride', s.methodOverride);
    await _setOrRemove('combineOverride', s.combineOverride);
    await _prefs.setString('ishaDeadline', s.ishaDeadline.name);
    await _prefs.setBool('keepScreenOn', s.keepScreenOn);
    // Last, so a partial write never leaves onboarded=true with stale answers.
    await _prefs.setBool('onboarded', s.onboarded);
    notifyListeners();
  }

  Future<void> _setOrRemove(String key, Object? v) => switch (v) {
    null => _prefs.remove(key),
    final bool b => _prefs.setBool(key, b),
    final String s => _prefs.setString(key, s),
    _ => throw ArgumentError(v),
  };
}
