import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class FastApiUnauthorizedException implements Exception {}

class _CacheEntry {
  final dynamic data;
  final DateTime savedAt;

  _CacheEntry(this.data) : savedAt = DateTime.now();
}

class FastApiCache {
  static final http.Client _client = http.Client();

  static final Map<String, _CacheEntry> _cache = {};
  static final Map<String, Future<dynamic>> _pending = {};

  static const Duration _refreshAfter = Duration(seconds: 30);
  static const Duration _timeout = Duration(seconds: 15);

  static void clear() {
    _cache.clear();
    _pending.clear();
  }

  static void _invalidate(String token) {
    final prefix = '$token|';
    _cache.removeWhere((key, value) => key.startsWith(prefix));
  }

  static Future<dynamic> request({
    required String token,
    required String baseUrl,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);

    final verb = method.toUpperCase();
    final key = '$token|$uri';
    final isGet = verb == 'GET';

    if (isGet) {
      final cached = _cache[key];

      if (cached != null) {
        final expired =
            DateTime.now().difference(cached.savedAt) > _refreshAfter;

        if (expired && !_pending.containsKey(key)) {
          unawaited(
            _fetch(token: token, method: verb, uri: uri, body: body)
                .then((data) {
                  _cache[key] = _CacheEntry(data);
                })
                .catchError((Object error) {
                  // Keep the previous data if background refresh fails.
                  // Authentication failures must never keep the cache.
                  if (error is FastApiUnauthorizedException) {
                    _invalidate(token);
                  }
                })
                .whenComplete(() {
                  _pending.remove(key);
                }),
          );
        }

        // Return cached data immediately.
        return cached.data;
      }

      final inFlight = _pending[key];
      if (inFlight != null) return inFlight;
    }

    final future = _fetch(token: token, method: verb, uri: uri, body: body);

    if (isGet) _pending[key] = future;

    try {
      final result = await future;

      if (isGet) {
        _cache[key] = _CacheEntry(result);
      } else {
        // POST/PUT/PATCH/DELETE may change student data.
        _invalidate(token);
      }

      return result;
    } on FastApiUnauthorizedException {
      _invalidate(token);
      rethrow;
    } finally {
      if (isGet) _pending.remove(key);
    }
  }

  static Future<dynamic> _fetch({
    required String token,
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
  }) async {
    try {
      final request = http.Request(method, uri);
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Content-Type'] = 'application/json';

      if (body != null) {
        request.body = jsonEncode(body);
      }

      final response = await (() async {
        final streamed = await _client.send(request);
        return http.Response.fromStream(streamed);
      })().timeout(_timeout);

      if (response.statusCode == 401) {
        throw FastApiUnauthorizedException();
      }

      dynamic data;
      if (response.body.trim().isNotEmpty) {
        try {
          data = jsonDecode(response.body);
        } catch (_) {
          throw Exception('Invalid server response (${response.statusCode})');
        }
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          data is Map
              ? data['detail']?.toString() ?? 'Request failed'
              : 'Request failed (${response.statusCode})',
        );
      }

      return data;
    } on TimeoutException {
      throw Exception('Server timed out. Please retry.');
    } on http.ClientException catch (e) {
      throw Exception('Connection error: ${e.message}');
    }
  }
}
