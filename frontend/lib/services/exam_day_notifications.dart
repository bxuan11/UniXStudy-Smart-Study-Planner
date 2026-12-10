

import 'notification_history_service.dart';

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'local_notification_service.dart';

/// Serialises device scheduling and keeps a separate ledger for exam alerts.
class ExamDayNotifications {
  static const _ledgerKey = 'unixstudy_exam_day_ledger_v1';
  static Future<void> _tail = Future<void>.value();

  static int _id(int courseId) {
    if (courseId <= 0 || courseId >= 100000000) {
      throw StateError('Exam course ID outside notification range');
    }
    return 1500000000 + courseId;
  }

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((Object error) {
      debugPrint('Exam-day notification sync failed: $error');
    });
    return _tail;
  }

  static Map<String, dynamic> _read(SharedPreferences prefs) {
    return Map<String, dynamic>.from(
      jsonDecode(prefs.getString(_ledgerKey) ?? '{}') as Map,
    );
  }

  static Future<void> _write(
    SharedPreferences prefs,
    Map<String, dynamic> ledger,
  ) async {
    if (!await prefs.setString(_ledgerKey, jsonEncode(ledger))) {
      throw StateError('Unable to save exam notification schedule');
    }
  }

  static Future<void> _cancel(
    SharedPreferences prefs,
    Map<String, dynamic> ledger,
    String key,
  ) async {
    await LocalNotificationService.cancel(_id(int.parse(key)));
    ledger.remove(key);
    await _write(prefs, ledger);
  }

  
  static Future<void> acknowledge(int courseId) => _enqueue(() async {
    final prefs = await SharedPreferences.getInstance();
    final ledger = _read(prefs);
    final key = '$courseId';
    final old = ledger[key];
    if (old is Map) {
      ledger[key] = {...old, 'acknowledged': true};
      await _write(prefs, ledger);
    }
    await LocalNotificationService.cancel(_id(courseId));
  });

  static Future<void> clearAll() => _enqueue(() async {
    final prefs = await SharedPreferences.getInstance();
    final ledger = _read(prefs);
    for (final key in ledger.keys.toList()) {
      await _cancel(prefs, ledger, key);
    }
  });

  static Future<void> sync() => _enqueue(() async {
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      return;
    }
    await _sync(token);
  });

  static Future<void> afterUpdate(
    String? token,
    int courseId,
    DateTime? date,
    bool enabled,
  ) => _enqueue(() async {
    if (token == null || token != await AuthService.getToken()) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final ledger = _read(prefs);
    final key = '$courseId';
    final old = ledger[key];
    final day = date == null
        ? null
        : '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    if (!enabled || day == null || (old is Map && old['date'] != day)) {
      // Even if the template API is offline, cancel a disabled or changed alert.
      await _cancel(prefs, ledger, key);
    }
    await _sync(token);
  });

  static Future<void> _sync(String token) async {
    final response = await http
        .get(
          Uri.parse('${AuthService.baseUrl}/exams/day-notification-plan'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw StateError('Exam template plan HTTP ${response.statusCode}');
    }
    final result = jsonDecode(response.body) as Map;
    final rows = (result['Items'] as List).cast<Map>();
    if (token != await AuthService.getToken()) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final ledger = _read(prefs);
    final desired = rows
        .map((row) => row['StudentCourseID'].toString())
        .toSet();
    for (final key in ledger.keys.toList()) {
      if (token != await AuthService.getToken()) {
        return;
      }
      if (!desired.contains(key)) {
        await _cancel(prefs, ledger, key);
      }
    }
    final pending = await LocalNotificationService.examDayPendingIds();
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    for (final row in rows) {
      if (token != await AuthService.getToken()) {
        return;
      }
      final key = row['StudentCourseID'].toString();
      final day = row['ExamDate'].toString();
      final title = row['Title'].toString();
      final body = row['Body'].toString();
      final id = _id(int.parse(key));
      final fingerprint = jsonEncode([day, row['TemplateID'], title, body]);
      final old = ledger[key];
      final exam = DateTime.parse('${day}T08:00:00Z');
      final civilNow = DateTime.utc(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute,
        now.second,
      );
      final alreadyDue = !exam.isAfter(civilNow);
      // Past dates are returned only to retain existing, unacknowledged alerts.
      final today = DateTime.utc(now.year, now.month, now.day);
      final examDay = DateTime.utc(exam.year, exam.month, exam.day);
      if (old is Map && old['date'] == day && old['acknowledged'] == true) {
        continue;
      }
      if (examDay.isBefore(today)) {
        if (old is Map && old['date'] != day) {
          await _cancel(prefs, ledger, key);
        }
        continue;
      }

      if (old is Map &&
          old['pendingWrite'] != true &&
          old['fingerprint'] == fingerprint &&
          (alreadyDue || old['retentionV2'] == true) &&
          (alreadyDue || pending.contains(id))) {
        if (!alreadyDue && pending.contains(id)) {
          await NotificationHistoryService.scheduled(
            id: id,
            title: title,
            body: body,
            when: DateTime.parse('${day}T08:00:00+08:00'),
            payload: 'exam-day:$id',
            type: 'ExamCountdown',
            expectedToken: token,
          );
        }
        continue;
      }
      // Save intent before scheduling so logout can always cancel it.
      ledger[key] = {
        'date': day,
        'fingerprint': fingerprint,
        'pendingWrite': true,
      };
      await _write(prefs, ledger);
      try {
        await LocalNotificationService.scheduleExamDay(
          id: id,
          title: title,
          body: body,
          examDate: day,
        );
        ledger[key] = {
          'date': day,
          'fingerprint': fingerprint,
          'retentionV2': true,
        };
        await _write(prefs, ledger);
      } catch (_) {
        await _cancel(prefs, ledger, key);
        rethrow;
      }
    }
  }
}
