import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';

import '../strings.dart';
import '../trip/edit_screen.dart';
import '../trip/trip_controller.dart';
import 'settings_screen.dart';
import 'settings_store.dart';

/// The device position; throws when permission is denied, GPS is off, or no
/// fix arrives within 10 s. The permission dialog itself is not timed.
Future<LatLng> currentPosition() async {
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) {
    perm = await Geolocator.requestPermission();
  }
  if (perm == LocationPermission.denied ||
      perm == LocationPermission.deniedForever) {
    throw Exception('location permission denied');
  }
  final pos = await Geolocator.getCurrentPosition().timeout(
    const Duration(seconds: 10),
  );
  return LatLng(pos.latitude, pos.longitude);
}

/// Throws on any failure; the screen falls back to '' (Muslim World League).
Future<String> detectCountryFromGps() async {
  final at = await currentPosition();
  final code =
      (await Geocoding()
              .placemarkFromCoordinates(at.lat, at.lng)
              .timeout(const Duration(seconds: 10)))
          .first
          .isoCountryCode;
  if (code == null || code.isEmpty) throw Exception('no country code');
  return code;
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.store,
    required this.trip,
    this.detectCountry = detectCountryFromGps,
  });
  final SettingsStore store;
  final TripController trip;
  final Future<String> Function() detectCountry;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  Madhab2 _madhab = Madhab2.hanafi;
  String? _country; // null while detecting
  bool _failed = false;
  bool _saving = false;
  late final Future<void> _detected = _detect();

  @override
  void initState() {
    super.initState();
    _detected;
  }

  Future<void> _detect() async {
    String code;
    try {
      code = await widget.detectCountry(); // bounds its own waits
    } catch (_) {
      code = '';
      _failed = true;
    }
    if (mounted) setState(() => _country = code);
  }

  Future<void> _continue() async {
    setState(() => _saving = true);
    await _detected;
    await widget.store.save(
      widget.store.value.copyWith(
        onboarded: true,
        countryIso2: _country ?? '',
        madhab: _madhab,
      ),
    );
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            EditScreen(store: widget.store, controller: widget.trip),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = AppSettings(
      countryIso2: _country ?? '',
      madhab: _madhab,
    ).toPlanner();
    const notes = {
      Madhab2.hanafi: S.madhabHanafiNote,
      Madhab2.shafii: S.madhabShafiiNote,
      Madhab2.maliki: S.madhabMalikiNote,
      Madhab2.hanbali: S.madhabHanbaliNote,
    };
    return Scaffold(
      appBar: AppBar(title: const Text(S.onboardingTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(S.madhabQuestion),
          RadioGroup<Madhab2>(
            groupValue: _madhab,
            onChanged: (v) => setState(() => _madhab = v ?? _madhab),
            child: Column(
              children: [
                for (final m in Madhab2.values)
                  RadioListTile<Madhab2>(
                    value: m,
                    title: Text(madhabLabel(m)),
                    subtitle: Text(notes[m]!),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_country == null)
            const Text(S.detecting)
          else ...[
            if (_failed) const Text(S.countryNotDetected),
            Text(plan.params.method.displayName),
            Text(plan.combine ? S.combineOn : S.combineOff),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _continue,
            child: const Text(S.continueLabel),
          ),
        ],
      ),
    );
  }
}
