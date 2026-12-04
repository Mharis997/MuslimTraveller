import 'package:planner/planner.dart';

abstract final class S {
  static const appName = 'Muslim Traveller';

  static const settingsTitle = 'Settings';
  static const onboardingTitle = 'Welcome';
  static const madhabQuestion = 'Which school of law do you follow?';
  static const madhabHanafi = 'Hanafi';
  static const madhabHanafiNote = 'Later Asr; no combining by default.';
  static const madhabShafii = 'Shafi\u2019i';
  static const madhabShafiiNote = 'Earlier Asr; combining while travelling.';
  static const madhabMaliki = 'Maliki';
  static const madhabMalikiNote = 'Earlier Asr; combining while travelling.';
  static const madhabHanbali = 'Hanbali';
  static const madhabHanbaliNote = 'Earlier Asr; combining while travelling.';
  static const detecting = 'Detecting your country\u2026';
  static const countryNotDetected =
      'Couldn\'t detect your country \u2014 using Muslim World League. You can change it in Settings.';
  static const methodLabel = 'Calculation method';
  static const combineLabel = 'Combine prayers while travelling';
  static const combineOn = 'Combining: on';
  static const combineOff = 'Combining: off';
  static const ishaDeadlineLabel = 'Isha ends at';
  static const ishaFajr = 'Fajr';
  static const ishaMidnight = 'Islamic midnight';
  static const countryNone = '-';
  static const countryLabel = 'Country';
  static const continueLabel = 'Continue';

  static const currentLocation = 'Current location';
  static const searchStart = 'Search for a starting point';
  static const searchDestination = 'Search for a destination';
  static const departureLabel = 'Departure';
  static String prayerName(Prayer p) => switch (p) {
    Prayer.fajr => 'Fajr',
    Prayer.dhuhr => 'Dhuhr',
    Prayer.asr => 'Asr',
    Prayer.maghrib => 'Maghrib',
    Prayer.isha => 'Isha',
  };
  static String alreadyPrayed(Prayer p) => 'Already prayed ${prayerName(p)}';
  static String alsoPrayed(Prayer p) =>
      'Also prayed ${prayerName(p)} (combined)';
  static String stopType(StopType t) => switch (t) {
    StopType.mosque => 'Mosque',
    StopType.tea => 'Tea break',
    StopType.fuel => 'Fuel stop',
    StopType.prayerStop => 'Prayer stop',
  };
  static const addTea = 'Add tea break';
  static const addFuel = 'Add fuel stop';
  static const minutes = 'min';
  static const removeStop = 'Remove stop';
  static const planTrip = 'Plan trip';
  static const noRisk = 'No prayer will be missed, in sha Allah';
  static const ok = 'OK';
  static String couldntPlan(String m) => 'Couldn\'t plan the trip: $m';
  static const searchHint = 'Search places';
  static const noPlacesFound = 'No places found';
  static String searchFailed(String m) => 'Search failed: $m';

  static const overviewTitle = 'Your trip';
  static const stopsHeader = 'Stops';
  static const prayersHeader = 'Prayers';
  static const chooseMosque = 'Choose another mosque';
  static const edit = 'Edit';
  static const accept = 'Accept';
  static const mapsFailed = 'Couldn\'t open Google Maps';
  static String atStop(String name) => 'At $name';
  static const atDestination = 'At destination';
  static const prayedBefore = 'Already prayed';
  static String atRisk(String reason) => 'At risk: $reason';
}
