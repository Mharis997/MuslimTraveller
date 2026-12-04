import 'package:material_ui/material_ui.dart';

import 'strings.dart';

void main() => runApp(const MuslimTravellerApp());

class MuslimTravellerApp extends StatelessWidget {
  const MuslimTravellerApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
        title: S.appName,
        // Placeholder home until Task 3.
        home: Scaffold(body: Center(child: Text(S.appName))),
      );
}
