import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';

import '../strings.dart';
import 'settings_store.dart';

String madhabLabel(Madhab2 m) => switch (m) {
  Madhab2.hanafi => S.madhabHanafi,
  Madhab2.shafii => S.madhabShafii,
  Madhab2.maliki => S.madhabMaliki,
  Madhab2.hanbali => S.madhabHanbali,
};

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store});
  final SettingsStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final s = store.value;
      final plan = s.toPlanner();
      final method = plan.params.method;
      return Scaffold(
        appBar: AppBar(title: const Text(S.settingsTitle)),
        body: ListView(
          children: [
            ListTile(
              title: const Text(S.countryLabel),
              subtitle: Text(
                s.countryIso2.isEmpty ? S.countryNone : s.countryIso2,
              ),
            ),
            ListTile(
              title: const Text(S.methodLabel),
              // Below the title: long method names overflow a phone's width.
              subtitle: DropdownButton<String>(
                isExpanded: true,
                value: method.name,
                onChanged: (v) => store.save(s.copyWith(methodOverride: v)),
                items: [
                  for (final m in adhan.CalculationMethod.values)
                    if (m != adhan.CalculationMethod.other)
                      DropdownMenuItem(
                        value: m.name,
                        child: Text(m.displayName),
                      ),
                ],
              ),
            ),
            ListTile(
              title: const Text(S.madhabQuestion),
              trailing: DropdownButton<Madhab2>(
                value: s.madhab,
                onChanged: (v) => store.save(s.copyWith(madhab: v)),
                items: [
                  for (final m in Madhab2.values)
                    DropdownMenuItem(value: m, child: Text(madhabLabel(m))),
                ],
              ),
            ),
            SwitchListTile(
              title: const Text(S.combineLabel),
              value: plan.combine,
              onChanged: (v) => store.save(s.copyWith(combineOverride: v)),
            ),
            ListTile(
              title: const Text(S.ishaDeadlineLabel),
              trailing: DropdownButton<IshaDeadline>(
                value: s.ishaDeadline,
                onChanged: (v) => store.save(s.copyWith(ishaDeadline: v)),
                items: const [
                  DropdownMenuItem(
                    value: IshaDeadline.fajr,
                    child: Text(S.ishaFajr),
                  ),
                  DropdownMenuItem(
                    value: IshaDeadline.midnight,
                    child: Text(S.ishaMidnight),
                  ),
                ],
              ),
            ),
            SwitchListTile(
              title: const Text(S.keepScreenOn),
              value: s.keepScreenOn,
              onChanged: (v) => store.save(s.copyWith(keepScreenOn: v)),
            ),
          ],
        ),
      );
    },
  );
}
