import 'package:material_ui/material_ui.dart';

import 'settings/onboarding_screen.dart';
import 'settings/settings_store.dart';
import 'strings.dart';
import 'trip/edit_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MuslimTravellerApp(store: await SettingsStore.load()));
}

class MuslimTravellerApp extends StatelessWidget {
  const MuslimTravellerApp({super.key, required this.store});
  final SettingsStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: S.appName,
    home: store.value.onboarded
        ? EditScreen(store: store)
        : OnboardingScreen(store: store),
  );
}
