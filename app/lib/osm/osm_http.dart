import 'dart:convert';

import 'package:http/http.dart' as http;

import '../strings.dart';

class MapServiceException implements Exception {
  final String message;
  const MapServiceException(this.message);
  @override
  String toString() => 'MapServiceException: $message';
}

/// Caps network requests (fallbacks included) for one plan.
class RequestBudget {
  RequestBudget([this.limit = 40]);
  final int limit;
  int used = 0;

  void spend() {
    if (used >= limit) {
      throw const MapServiceException(S.planningLimit);
    }
    used++;
  }
}

class OsmHttp {
  OsmHttp({http.Client? client, this.timeout = const Duration(seconds: 20)})
    : _client = client ?? http.Client();
  final http.Client _client;
  final Duration timeout;

  /// Tries each base in order; the first [accept]ed-status body that parses as JSON
  /// (and passes [valid], when given) wins.
  Future<Object?> getJson(
    String service,
    List<String> bases,
    String pathAndQuery, {
    RequestBudget? budget,
    Set<int> accept = const {200},
    bool Function(Object?)? valid,
  }) => _try(
    service,
    bases,
    budget,
    accept,
    valid,
    (b) => _client.get(Uri.parse('$b$pathAndQuery')),
  );

  /// Like [getJson] but POSTs [form] to each base URL as-is.
  Future<Object?> postForm(
    String service,
    List<String> bases,
    Map<String, String> form, {
    RequestBudget? budget,
    Set<int> accept = const {200},
    bool Function(Object?)? valid,
  }) => _try(
    service,
    bases,
    budget,
    accept,
    valid,
    (b) => _client.post(Uri.parse(b), body: form),
  );

  Future<Object?> _try(
    String service,
    List<String> bases,
    RequestBudget? budget,
    Set<int> accept,
    bool Function(Object?)? valid,
    Future<http.Response> Function(String base) send,
  ) async {
    final failed = <String>[];
    for (final b in bases) {
      budget?.spend();
      final (body, why) = await _attempt(b, send, accept, valid);
      if (why == null) return body;
      failed.add('${Uri.parse(b).host} $why');
    }
    throw MapServiceException(
      '$service unavailable: ${failed.isEmpty ? 'no servers' : failed.join(', ')}',
    );
  }

  // No `continue` inside try: dart2js then re-caught the final throw, which
  // doubled the message in the browser.
  Future<(Object?, String?)> _attempt(
    String base,
    Future<http.Response> Function(String base) send,
    Set<int> accept,
    bool Function(Object?)? valid,
  ) async {
    try {
      final r = await send(base).timeout(timeout);
      if (!accept.contains(r.statusCode)) return (null, 'HTTP ${r.statusCode}');
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      if (valid != null && !valid(body)) return (null, 'bad response');
      return (body, null);
    } on FormatException {
      return (null, 'bad response');
    } catch (e) {
      return (null, '$e');
    }
  }
}
