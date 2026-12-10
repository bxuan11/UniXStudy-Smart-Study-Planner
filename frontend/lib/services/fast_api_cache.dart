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

  static const Duration _timeout = Duration(seconds: 15);

  
  // Keep GET coalescing separate from the bounded, short-lived cache.
  static int _generation = 0;
  static const int _maxEntries = 128;
  static const Duration _snapshotAge = Duration(seconds: 20);

  static void clear() {
    _generation++;
    _cache.clear();
    _pending.clear();
  }

  static Duration _ttl(String path) {
    if (path == '/catalog/universities' ||
        path == '/academic/universities' ||
        path == '/academic/programmes' ||
        path == '/academic/curriculum-versions') {
      return const Duration(seconds: 20);
    }
    // Progress, risk, timetable, reports and other mutable data must be fresh.
    return Duration.zero;
  }

  static Future<dynamic> request({
    required String token,
    required String baseUrl,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool forceRefresh = false,
    void Function(dynamic)? onCached,
  }) async {
    final parsed = Uri.parse('$baseUrl$path');
    final uri = query == null ? parsed : parsed.replace(queryParameters: query);
    final verb = method.toUpperCase();
    final key = '$token|$uri';
    if (verb != 'GET') {
      clear();
      try {
        return await _fetch(token: token, method: verb, uri: uri, body: body);
      } finally {
        clear();
      }
    }
    final ttl = _ttl(uri.path);
    final cached = _cache[key];
    if (cached != null) {
      final age = DateTime.now().difference(cached.savedAt);
      if (age < _snapshotAge) {
        // Existing score screens may show a short-lived snapshot while awaiting
        // a real response. Mutable data is never returned as the final result.
        onCached?.call(cached.data);
        if (!forceRefresh && age < ttl) {
          return cached.data;
        }
      } else {
        _cache.remove(key);
      }
    }
    final inFlight = _pending[key];
    if (inFlight != null) {
      return inFlight;
    }
    final generation = _generation;
    late final Future<dynamic> future;
    future = (() async {
      try {
        final result = await _fetch(
          token: token,
          method: verb,
          uri: uri,
          body: body,
        );
        if (generation == _generation) {
          if (_cache.length >= _maxEntries) {
            _cache.remove(_cache.keys.first);
          }
          _cache[key] = _CacheEntry(result);
        }
        return result;
      } on FastApiUnauthorizedException {
        if (generation == _generation) {
          clear();
        }
        rethrow;
      } finally {
        if (identical(_pending[key], future)) {
          _pending.remove(key);
        }
      }
    })();
    _pending[key] = future;
    return future;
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
