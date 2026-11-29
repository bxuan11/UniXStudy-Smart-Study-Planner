import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';

/// Academic cloud state and account-scoped device settings.
/// JWT `sub` is used solely as a storage namespace, not for authorization.
/// Backend authorization continues to validate the bearer token and RLS.
class StudentLocalStorage {
  static Future<double?> readPreviousCgpa() async {
    final goal = await readGoal();
    final simulation = goal == null ? await readSimulation() : null;
    final credits = double.tryParse(
      (goal?['previous_credits'] ?? simulation?['previousCredits'])
              ?.toString() ??
          '',
    );
    final value = double.tryParse(
      (goal?['previous_cgpa'] ?? simulation?['previousCgpa'])?.toString() ?? '',
    );
    if (credits == null ||
        !credits.isFinite ||
        credits <= 0 ||
        value == null ||
        !value.isFinite ||
        value < 0 ||
        value > 4) {
      return null;
    }
    return value;
  }

  static const String _goalPrefix = 'unixstudy_applied_goal_v2';

  static Future<String> scopedKey(String prefix) async {
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please log in to access saved study settings.');
    }
    return _keyForToken(prefix, token);
  }

  static String _keyForToken(String prefix, String token) {
    try {
      final segments = token.split('.');
      if (segments.length != 3) {
        throw const FormatException('Malformed access token.');
      }
      final decoded = utf8.decode(
        base64Url.decode(base64Url.normalize(segments[1])),
      );
      final claims = jsonDecode(decoded);
      if (claims is! Map) {
        throw const FormatException('Invalid token claims.');
      }
      final sub = claims['sub'];
      if (sub is! String || sub.isEmpty) {
        throw const FormatException('Missing user ID in access token.');
      }
      // URL-safe encoding avoids delimiters and handles unusual account IDs.
      final encodedId = base64Url.encode(utf8.encode(sub)).replaceAll('=', '');
      return '${prefix}_$encodedId';
    } catch (error) {
      throw StateError('Unable to identify logged-in account: $error');
    }
  }

  // UX_ACADEMIC_CLOUD_V1: the server is authoritative, not SharedPreferences.
  static const _simulationPrefix = 'gpa_what_if_simulation_v1';
  @visibleForTesting
  static http.Client? testClient;

  static Future<Map<String, dynamic>?> _cloud(
    String kind, {
    required bool write,
    Map<String, dynamic>? payload,
    String? expectedOwner,
  }) async {
    final prefix = kind == 'goal' ? _goalPrefix : _simulationPrefix;
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please log in to access saved study settings.');
    }
    final owner = _keyForToken(prefix, token);
    if (expectedOwner != null && owner != expectedOwner) {
      throw StateError('Account changed. Changes were not saved.');
    }
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic>? data = payload;
    if (!write) {
      final legacy = prefs.getString(owner);
      if (legacy != null && legacy.isNotEmpty) {
        final parsed = jsonDecode(legacy);
        if (parsed is Map) {
          data = Map<String, dynamic>.from(parsed);
        }
      }
    }
    // A captured bearer token binds this request to the original account.
    // Never fall back to local data when the server is unavailable.
    if (token != await AuthService.getToken()) {
      throw StateError('Account changed. Please reopen the page.');
    }
    final client = testClient ?? http.Client();
    try {
      final request = http.Request(
        write ? 'PUT' : 'POST',
        Uri.parse(
          '${AuthService.baseUrl}/academic-state/$kind${write ? '' : '/read'}',
        ),
      );
      request.headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      });
      request.body = jsonEncode({'payload': data});
      final response = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(
          'Unable to sync academic data (${response.statusCode}). Please try again.',
        );
      }
      final result = jsonDecode(response.body);
      if (result is! Map || !result.containsKey('payload')) {
        throw StateError('Invalid academic cloud response.');
      }
      final saved = result['payload'];
      if (saved != null && saved is! Map) {
        throw StateError('Invalid academic data.');
      }
      if (owner != await scopedKey(prefix)) {
        throw StateError('Account changed. Please reopen the page.');
      }
      // Remove only the legacy academic key after confirmed server response.
      await prefs.remove(owner);
      return saved == null ? null : Map<String, dynamic>.from(saved as Map);
    } finally {
      if (testClient == null) client.close();
    }
  }

  static bool sameValue(dynamic a, dynamic b) {
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && sameValue(a[k], b[k]));
    }
    if (a is List && b is List) {
      return a.length == b.length &&
          List.generate(a.length, (i) => i).every((i) => sameValue(a[i], b[i]));
    }
    return a == b;
  }

  static Future<Map<String, dynamic>?> readGoal() =>
      _cloud('goal', write: false);
  static Future<bool> saveGoal(Map<String, dynamic> goal) async =>
      sameValue(await _cloud('goal', write: true, payload: goal), goal);
  static Future<void> clearGoal() async {
    if (await _cloud('goal', write: true) != null) {
      throw StateError('Goal reset could not be verified.');
    }
  }

  static Future<Map<String, dynamic>?> readSimulation() =>
      _cloud('simulation', write: false);
  static Future<bool> saveSimulation(
    Map<String, dynamic> simulation, {
    required String expectedOwner,
  }) async => sameValue(
    await _cloud(
      'simulation',
      write: true,
      payload: simulation,
      expectedOwner: expectedOwner,
    ),
    simulation,
  );
}
