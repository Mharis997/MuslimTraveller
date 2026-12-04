import 'package:material_ui/material_ui.dart';
import 'package:planner/planner.dart';

import '../settings/settings_screen.dart';
import '../settings/settings_store.dart';
import '../strings.dart';
import 'overview_screen.dart';
import 'place_search_sheet.dart';
import 'trip_controller.dart';

String _two(int n) => n.toString().padLeft(2, '0');

class EditScreen extends StatefulWidget {
  const EditScreen({
    super.key,
    required this.store,
    required this.controller,
    this.onPlanned,
  });
  final SettingsStore store;
  final TripController controller;

  /// Called when planning ends in [Done]; null pushes the overview.
  final void Function(BuildContext, Done)? onPlanned;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> {
  TripController get c => widget.controller;
  late PlanState _seen;

  @override
  void initState() {
    super.initState();
    _seen = c.state;
    c.addListener(_onChange);
    c.locateOrigin();
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    final s = c.state;
    if (identical(s, _seen) || !mounted) return;
    _seen = s;
    // Never pop up over Settings or the overview.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (s is NoRisk) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text(S.noRisk),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(S.ok),
            ),
          ],
        ),
      );
    } else if (s is Done) {
      (widget.onPlanned ?? _overview)(context, s);
    }
  }

  void _overview(BuildContext context, Done d) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          OverviewScreen(plan: d.plan, notices: d.notices, controller: c),
    ),
  );

  Future<NamedPlace?> _pick({Future<List<NamedPlace>>? initial}) =>
      showPlaceSearch(context, (t) async {
        return [
          for (final p in await c.searchText(t, near: c.origin?.location))
            NamedPlace(p.name, p.location),
        ];
      }, initial: initial);

  Future<void> _pickDeparture() async {
    final n = c.now().toLocal();
    final today = DateTime(n.year, n.month, n.day);
    final d = c.departure.toLocal();
    final day = await showDatePicker(
      context: context,
      // Departure can predate today if the app stayed alive overnight.
      initialDate: d.isBefore(today) ? today : d,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(d),
    );
    if (time == null) return;
    c.departure = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
  }

  Future<void> _addStop(StopType type) async {
    final p = await _pick(
      initial: type == StopType.fuel && c.canPlan ? c.suggestFuel() : null,
    );
    if (p != null) c.addStop(p, type);
  }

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
              builder: (_) => SettingsScreen(store: widget.store),
            ),
          ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([c, widget.store]),
      builder: (context, _) {
        final dep = c.departure.toLocal();
        final now = c.currentPrayer, partner = c.combinablePartner;
        final state = c.state;
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            ListTile(
              leading: const Icon(Icons.trip_origin),
              title: Text(c.origin?.name ?? S.searchStart),
              onTap: () async {
                final p = await _pick();
                if (p != null) c.origin = p;
              },
            ),
            ListTile(
              leading: const Icon(Icons.place),
              title: Text(c.destination?.name ?? S.searchDestination),
              onTap: () async {
                final p = await _pick();
                if (p != null) c.destination = p;
              },
            ),
            ListTile(
              leading: const Icon(Icons.schedule),
              title: const Text(S.departureLabel),
              subtitle: Text(
                '${dep.year}-${_two(dep.month)}-${_two(dep.day)} '
                '${_two(dep.hour)}:${_two(dep.minute)}',
              ),
              onTap: _pickDeparture,
            ),
            if (now != null)
              CheckboxListTile(
                title: Text(S.alreadyPrayed(now)),
                value: c.alreadyPrayed.contains(now),
                onChanged: (v) => c.setPrayed(now, v ?? false),
              ),
            if (now != null && partner != null && c.alreadyPrayed.contains(now))
              CheckboxListTile(
                title: Text(S.alsoPrayed(partner)),
                value: c.alreadyPrayed.contains(partner),
                onChanged: (v) => c.setPrayed(partner, v ?? false),
              ),
            for (final s in c.userStops)
              ListTile(
                title: Text(s.name),
                subtitle: Text(S.stopType(s.type)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 72,
                      child: TextFormField(
                        key: ValueKey(s.id),
                        initialValue: '${s.dwell.inMinutes}',
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: S.minutes,
                        ),
                        onChanged: (v) {
                          final m = int.tryParse(v);
                          if (m != null && m >= 0) {
                            c.setDwell(s.id, Duration(minutes: m));
                          }
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: S.removeStop,
                      onPressed: () => c.removeStop(s.id),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.local_cafe),
                  label: const Text(S.addTea),
                  onPressed: () => _addStop(StopType.tea),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.local_gas_station),
                  label: const Text(S.addFuel),
                  onPressed: () => _addStop(StopType.fuel),
                ),
              ],
            ),
            if (state is Failed)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  S.couldntPlan(state.message),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: c.canPlan ? c.plan : null,
                child: state is Planning
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(S.planTrip),
              ),
            ),
          ],
        );
      },
    ),
  );
}
