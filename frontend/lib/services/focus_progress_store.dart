import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'enrollment_service.dart';

class FocusProgress {
  final bool started;
  final int studiedSeconds;

  const FocusProgress({required this.started, required this.studiedSeconds});
}

class FocusProgressStore {
  
  
  static Future<FocusProgress> loadRemote(int sessionId) async {
    final local = await load(sessionId);

    try {
      final result = await EnrollmentService.request(
        'GET',
        '/session-progress/sessions/$sessionId/focus-progress',
      );

      final data = Map<String, dynamic>.from(result as Map);

      final remoteSeconds = int.tryParse('${data['StudiedSeconds']}') ?? 0;

      final seconds = remoteSeconds > local.studiedSeconds
          ? remoteSeconds
          : local.studiedSeconds;

      final started =
          local.started || data['FocusStarted'] == true || seconds > 0;
      if (data['Status'] != 'Completed' &&
          (local.studiedSeconds > remoteSeconds ||
              (local.started && data['FocusStarted'] != true))) {
        try {
          await syncRemote(
            sessionId: sessionId,
            studiedSeconds: seconds,
            started: started,
          );
        } catch (e) {
          debugPrint('Deferred focus sync: $e');
        }
      }
      return FocusProgress(started: started, studiedSeconds: seconds);
    } catch (e) {
      debugPrint('[FOCUS GET ERROR] $e');
      return local;
    }
  }

  static Future<void> syncRemote({
    required int sessionId,
    required int studiedSeconds,
    required bool started,
  }) async {
    debugPrint(
      '[FOCUS SYNC] Session=$sessionId Seconds=$studiedSeconds Started=$started',
    );

    try {
      final result = await EnrollmentService.request(
        'PATCH',
        '/session-progress/sessions/$sessionId/focus-progress',
        body: {'studied_seconds': studiedSeconds, 'started': started},
      );

      debugPrint('[FOCUS SYNC RESPONSE] $result');
      if (result is! Map ||
          (int.tryParse('${result['StudiedSeconds']}') ?? -1) <
              studiedSeconds ||
          (started && result['FocusStarted'] != true)) {
        throw StateError('Server did not confirm focus progress');
      }
    } catch (e) {
      debugPrint('[FOCUS SYNC ERROR] $e');
      rethrow;
    }
  }

  static Future<String> _prefix(int sessionId) async {
    final token = await AuthService.getToken();

    if (token == null) {
      throw Exception('Please login again.');
    }

    final parts = token.split('.');

    if (parts.length != 3) {
      throw Exception('Invalid login session.');
    }

    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );

    final userId = payload['sub']?.toString();

    if (userId == null || userId.isEmpty) {
      throw Exception('Student identity not found.');
    }

    return 'unixstudy_focus_${userId}_$sessionId';
  }

  static Future<FocusProgress> load(int sessionId) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _prefix(sessionId);

    return FocusProgress(
      started: prefs.getBool('${key}_started') ?? false,
      studiedSeconds: prefs.getInt('${key}_seconds') ?? 0,
    );
  }

  static Future<void> save({
    required int sessionId,
    required int studiedSeconds,
    required bool started,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _prefix(sessionId);

    await prefs.setBool('${key}_started', started);
    await prefs.setInt(
      '${key}_seconds',
      studiedSeconds < 0 ? 0 : studiedSeconds,
    );
  }

  static Future<void> clear(int sessionId) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _prefix(sessionId);

    await prefs.remove('${key}_started');
    await prefs.remove('${key}_seconds');
  }
}
