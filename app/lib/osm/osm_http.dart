import 'dart:convert';

import 'package:http/http.dart' as http;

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
      throw const MapServiceException('Planning limit reached');
    }
    used++;
  }
}

class OsmHttp {
  OsmHttp({http.Client? client, this.timeout = const Duration(seconds: 20)})
    : _client = client ?? http.Client();
  final http.Client _client;
  final Duration timeout;

  /// Tries each base in order; the first 200 body that parses as JSON wins.
  Future<Object?> getJson(
    String service,
    List<String> bases,
    String pathAndQuery, {
    RequestBudget? budget,
  }) => _try(
    service,
    bases,
    budget,
    (b) => _client.get(Uri.parse('$b$pathAndQuery')),
  );

  /// Like [getJson] but POSTs [form] to each base URL as-is.
  Future<Object?> postForm(
    String service,
    List<String> bases,
    Map<String, String> form, {
    RequestBudget? budget,
  }) => _try(
    service,
    bases,
    budget,
    (b) => _client.post(Uri.parse(b), body: form),
  );

  Future<Object?> _try(
    String service,
    List<String> bases,
    RequestBudget? budget,
    Future<http.Response> Function(String base) send,
  ) async {
    var reason = 'no servers';
    for (final b in bases) {
      budget?.spend();
      try {
        final r = await send(b).timeout(timeout);
        if (r.statusCode != 200) {
          reason = 'HTTP ${r.statusCode}';
          continue;
        }
        return jsonDecode(utf8.decode(r.bodyBytes));
      } on FormatException {
        reason = 'bad response';
      } catch (e) {
        reason = e.toString();
      }
    }
    throw MapServiceException('$service unavailable: $reason');
  }
}
