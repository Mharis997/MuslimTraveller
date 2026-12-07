import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import 'trip_controller.dart';

/// Searches for [text]; [typing] when it runs as the user types rather than
/// on submit.
typedef PlaceSearchFn = Future<List<NamedPlace>> Function(
  String text, {
  bool typing,
});

/// A bottom sheet to search for a place; pops with the chosen one or null.
/// [initial] results (e.g. fuel suggestions) show before any search.
Future<NamedPlace?> showPlaceSearch(
  BuildContext context,
  PlaceSearchFn search, {
  Future<List<NamedPlace>>? initial,
}) => showModalBottomSheet<NamedPlace>(
  context: context,
  isScrollControlled: true,
  builder: (_) => PlaceSearchSheet(search: search, initial: initial),
);

class PlaceSearchSheet extends StatefulWidget {
  const PlaceSearchSheet({super.key, required this.search, this.initial});
  final PlaceSearchFn search;
  final Future<List<NamedPlace>>? initial;

  @override
  State<PlaceSearchSheet> createState() => _PlaceSearchSheetState();
}

class _PlaceSearchSheetState extends State<PlaceSearchSheet> {
  late Future<List<NamedPlace>>? _results = widget.initial;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _run(String t, {bool typing = false}) {
    _debounce?.cancel();
    if (t.trim().isNotEmpty) {
      setState(() {
        _results = widget.search(t.trim(), typing: typing);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 16,
      right: 16,
      top: 16,
      bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: S.searchHint,
            prefixIcon: Icon(Icons.search),
          ),
          // Free services are rate-limited: search once typing pauses.
          onChanged: (t) {
            _debounce?.cancel();
            if (t.trim().length >= 3) {
              _debounce = Timer(
                const Duration(milliseconds: 500),
                () => _run(t, typing: true),
              );
            }
          },
          onSubmitted: _run,
        ),
        if (_results != null)
          Flexible(
            child: FutureBuilder<List<NamedPlace>>(
              future: _results,
              builder: (context, snap) {
                final Widget body;
                if (snap.hasError) {
                  body = Text(S.searchFailed(errorText(snap.error!)));
                } else if (!snap.hasData) {
                  body = const CircularProgressIndicator();
                } else if (snap.data!.isEmpty) {
                  body = const Text(S.noPlacesFound);
                } else {
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      for (final p in snap.data!)
                        ListTile(
                          title: Text(p.name),
                          onTap: () => Navigator.of(context).pop(p),
                        ),
                    ],
                  );
                }
                return Padding(padding: const EdgeInsets.all(16), child: body);
              },
            ),
          ),
      ],
    ),
  );
}
