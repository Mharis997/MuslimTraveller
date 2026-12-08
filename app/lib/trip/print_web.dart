import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../strings.dart';

/// Prints [text] from a plain page in a new window: printing the app itself
/// would only print the visible part of its canvas. Call it inside the tap,
/// or the browser blocks the window.
void printPage(String text) {
  final w = web.window.open('', '_blank');
  if (w == null) return; // pop-up blocked
  const e = HtmlEscape();
  w.document
    ..write(
      '<!doctype html><meta charset="utf-8">'
              '<title>${e.convert(S.tripReport)}</title>'
              '<pre style="white-space:pre-wrap">${e.convert(text)}</pre>'
          .toJS,
    )
    ..close();
  w.print();
}

/// Throws when the browser has no Web Share API. Returns quietly when the
/// user closes the share sheet.
Future<void> shareText(String text) async {
  final nav = web.window.navigator;
  if (!(nav as JSObject).hasProperty('share'.toJS).toDart) {
    throw UnsupportedError('share unavailable');
  }
  try {
    await nav.share(web.ShareData(text: text)).toDart;
  } catch (e) {
    if (e.isA<web.DOMException>() &&
        (e as web.DOMException).name == 'AbortError') {
      return; // cancelled: nothing to copy either
    }
    rethrow;
  }
}
