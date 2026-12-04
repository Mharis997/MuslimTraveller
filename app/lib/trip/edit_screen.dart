import 'package:material_ui/material_ui.dart';

import '../settings/settings_screen.dart';
import '../settings/settings_store.dart';
import '../strings.dart';

/// Placeholder; Task 4 replaces the body.
class EditScreen extends StatelessWidget {
  const EditScreen({super.key, required this.store});
  final SettingsStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(S.appName),
      actions: [
        IconButton(
          icon: const Icon(Icons.settings),
          tooltip: S.settingsTitle,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SettingsScreen(store: store),
            ),
          ),
        ),
      ],
    ),
    body: const SizedBox.expand(),
  );
}
