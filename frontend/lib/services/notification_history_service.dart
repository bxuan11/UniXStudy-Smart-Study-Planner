import 'package:flutter/foundation.dart';

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'student_local_storage.dart';
import 'auth_service.dart';

// A scheduled reminder becomes an inbox event when due. This is not an OS
// delivery receipt. Focus events are recorded only after show() succeeds.
class NotificationHistoryService {
  // revision only, no account data cached here.
  static final ValueNotifier<int> badgeRevision = ValueNotifier<int>(0);

  static Future<int> unreadCount() async {
    final items = await rows();
    return items.where((row) => row['ReadStatus'] != true).length;
  }

  static Future<void> _tail = Future<void>.value();
  static const _prefix = 'unixstudy_notification_history_v1';
  static Future<T> _edit<T>(
    T Function(List<Map<String, dynamic>>) action, {
    String? expectedToken,
    bool persist = true,
  }) async {
    final token = await AuthService.getToken();
    if (token == null ||
        token.isEmpty ||
        (expectedToken != null && token != expectedToken)) {
      throw StateError('Sign in to access notification history.');
    }
    final key = await StudentLocalStorage.scopedKey(_prefix);
    final task = _tail.then<T>((_) async {
      if (token != await AuthService.getToken()) {
        throw StateError('Notification account changed.');
      }
      final prefs = await SharedPreferences.getInstance();
      final rows = (jsonDecode(prefs.getString(key) ?? '[]') as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final result = action(rows);
      if (token != await AuthService.getToken()) {
        throw StateError('Notification account changed.');
      }
      if (persist && !await prefs.setString(key, jsonEncode(rows))) {
        throw StateError('Unable to save notification history.');
      }
      if (persist && token == await AuthService.getToken()) {
        badgeRevision.value++;
      }
      return result;
    });
    _tail = task.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return task;
  }

  static bool _due(Map<String, dynamic> row, DateTime now) =>
      !DateTime.parse(row['ScheduledTime'].toString()).isAfter(now);

  static Future<void> scheduled({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
    required String type,
    String? expectedToken,
  }) => _edit<void>((rows) {
    final now = DateTime.now();
    final stamp = when.toUtc().toIso8601String();
    final event = '$type:$id:$stamp';
    rows.removeWhere(
      (row) =>
          row['NativeID'] == id &&
          row['LocalHistoryID'] != event &&
          !_due(row, now),
    );
    final index = rows.indexWhere((row) => row['LocalHistoryID'] == event);
    if (index >= 0 && _due(rows[index], now)) {
      return;
    }
    final row = <String, dynamic>{
      'LocalHistoryID': event,
      'NativeID': id,
      'Type': type,
      'Title': title,
      'Message': body,
      'ScheduledTime': stamp,
      'ReadStatus': false,
      'Payload': payload,
      'LocalScheduled': true,
    };
    if (index < 0) {
      rows.add(row);
    } else {
      rows[index] = row;
    }
  }, expectedToken: expectedToken);

  static Future<void> shown({
    required int id,
    required String title,
    required String body,
    required String payload,
    required String type,
    String? expectedToken,
  }) => _edit<void>((rows) {
    final now = DateTime.now().toUtc();
    final stamp = now.toIso8601String();
    rows.add({
      'LocalHistoryID': '$type:$id:$stamp',
      'NativeID': id,
      'Type': type,
      'Title': title,
      'Message': body,
      'ScheduledTime': stamp,
      'ReadStatus': false,
      'Payload': payload,
      'LocalScheduled': false,
    });
  }, expectedToken: expectedToken);

  static Future<void> cancel(int id, {String? expectedToken}) =>
      _edit<void>((rows) {
        final now = DateTime.now();
        rows.removeWhere((row) => row['NativeID'] == id && !_due(row, now));
      }, expectedToken: expectedToken);

  static Future<void> clearUpcoming() => _edit<void>((rows) {
    final now = DateTime.now();
    rows.removeWhere((row) => !_due(row, now));
  });

  static Future<List<Map<String, dynamic>>> rows() =>
      _edit<List<Map<String, dynamic>>>((rows) {
        final now = DateTime.now();
        return rows
            .where((row) => _due(row, now))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      }, persist: false);

  static Future<void> markRead(String id) => _edit<void>((rows) {
    for (final row in rows) {
      if (row['LocalHistoryID'] == id) {
        row['ReadStatus'] = true;
      }
    }
  });

  static Future<void> markAllRead() => _edit<void>((rows) {
    final now = DateTime.now();
    for (final row in rows) {
      if (_due(row, now)) {
        row['ReadStatus'] = true;
      }
    }
  });
}
