import 'package:adhan_dart/adhan_dart.dart' as adhan;

import 'windows.dart';

/// The user's school of law: sets the Asr shadow factor and whether
/// combining is on by default.
enum Madhab2 { hanafi, shafii, maliki, hanbali }

/// The user's planning settings. Use `TripPlanner.adhan` so that [params]
/// and [ishaDeadline] are what the planner calculates with.
class PlannerSettings {
  /// adhan calculation parameters (method, madhab, high-latitude rules).
  final adhan.CalculationParameters params;
  final Madhab2 madhab;

  /// Whether to combine Dhuhr+Asr and Maghrib+Isha while travelling (jam').
  final bool combine;

  /// [prayerDwell]: a stop for one prayer; [combinedDwell]: for a combined
  /// pair; [margin]: arrival safety margin before a window ends;
  /// [detourCap]: the largest round-trip detour to a mosque.
  final Duration prayerDwell, combinedDwell, margin, detourCap;

  /// Where the Isha window ends.
  final IshaDeadline ishaDeadline;

  const PlannerSettings({
    required this.params,
    required this.madhab,
    required this.combine,
    this.prayerDwell = const Duration(minutes: 20),
    this.combinedDwell = const Duration(minutes: 25),
    this.margin = const Duration(minutes: 15),
    this.detourCap = const Duration(minutes: 15),
    this.ishaDeadline = IshaDeadline.fajr,
  });
}

typedef _M = adhan.CalculationMethodParameters;

// Factories, not instances: adhan parameters are mutable.
const Map<String, adhan.CalculationParameters Function()> _byCountry = {
  'PK': _M.karachi,
  'IN': _M.karachi,
  'BD': _M.karachi,
  'AF': _M.karachi,
  'US': _M.moonsightingCommittee,
  'CA': _M.moonsightingCommittee,
  'GB': _M.moonsightingCommittee,
  'SA': _M.ummAlQura,
  'YE': _M.ummAlQura,
  'AE': _M.dubai,
  'QA': _M.qatar,
  'BH': _M.qatar,
  'KW': _M.kuwait,
  'EG': _M.egyptian,
  'SD': _M.egyptian,
  'LY': _M.egyptian,
  'SY': _M.egyptian,
  'LB': _M.egyptian,
  'IQ': _M.egyptian,
  'TR': _M.turkiye,
  'MY': _M.singapore,
  'BN': _M.singapore,
  'SG': _M.singapore,
  'ID': _M.indonesian,
  'IR': _M.tehran,
  'FR': _M.france,
  'RU': _M.russia,
  'MA': _M.morocco,
  'DZ': _M.algerian,
  'TN': _M.tunisia,
  'JO': _M.jordan,
  'PT': _M.portugal,
};

/// Fresh, mutable parameters for [iso2]; unknown countries get MWL.
adhan.CalculationParameters methodForCountry(String iso2) =>
    (_byCountry[iso2.trim().toUpperCase()] ?? _M.muslimWorldLeague)();

/// Onboarding defaults: the country's method, [madhab]'s Asr, combining for
/// non-Hanafi, aqrabYaum in polar regions, and adhan's recommended
/// high-latitude rule when [lat] and [lng] are given.
PlannerSettings defaultSettings({
  required String countryIso2,
  required Madhab2 madhab,
  double? lat,
  double? lng,
}) {
  final params = methodForCountry(countryIso2)
    ..madhab =
        madhab == Madhab2.hanafi ? adhan.Madhab.hanafi : adhan.Madhab.shafi
    ..polarCircleResolution = adhan.PolarCircleResolution.aqrabYaum;
  if (lat != null && lng != null) {
    params.highLatitudeRule =
        adhan.HighLatitudeRule.recommended(adhan.Coordinates(lat, lng));
  }
  return PlannerSettings(
    params: params,
    madhab: madhab,
    combine: madhab != Madhab2.hanafi,
  );
}
