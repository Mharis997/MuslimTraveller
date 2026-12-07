import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

void printPage() => web.window.print();

/// Throws when the browser has no Web Share API, or the user cancels.
Future<void> shareText(String text) async {
  final nav = web.window.navigator;
  if (!(nav as JSObject).hasProperty('share'.toJS).toDart) {
    throw UnsupportedError('share unavailable');
  }
  await nav.share(web.ShareData(text: text)).toDart;
}
