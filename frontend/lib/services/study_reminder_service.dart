

import 'notification_history_service.dart';

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'auth_service.dart';
import 'exam_notification_navigation.dart';
import 'notification_template_service.dart';

class StudyReminderService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static AndroidScheduleMode _mode = AndroidScheduleMode.inexactAllowWhileIdle;
  static Future<void> _tail = Future<void>.value();
  static const _ledgerKey = 'unixstudy_template_mobile_ledger_v1';
  static Future<void> initialise() async {
    if (_ready) {
      return;
    }
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kuala_Lumpur'));
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_unixstudy_notification'),
      ),
      onDidReceiveNotificationResponse: (response) =>
          ExamNotificationNavigation.receive(response.payload),
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.requestNotificationsPermission();
    try {
      var allowed = await android?.canScheduleExactNotifications();
      if (allowed == false) {
        allowed = await android?.requestExactAlarmsPermission();
      }
      if (allowed == true) {
        _mode = AndroidScheduleMode.exactAllowWhileIdle;
      }
    } catch (error) {
      debugPrint('Exact alarm permission unavailable: $error');
    }
    _ready = true;
  }

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return next;
  }

  static Future<void> syncSessions(
    List<Map<String, dynamic>> sessions, {
    required Set<int> startedIds,
  }) => syncAll(startedIds: startedIds);

  static Future<void> syncAll({Set<int> startedIds = const {}}) =>
      _enqueue(() async {
        final token = await AuthService.getToken();
        if (token == null || token.isEmpty) {
          return;
        }
        final plan = await NotificationTemplateService.get('mobile-plan');
        if (token != await AuthService.getToken()) {
          return;
        }
        await initialise();
        final prefs = await SharedPreferences.getInstance();
        final old = Map<String, dynamic>.from(
          jsonDecode(prefs.getString(_ledgerKey) ?? '{}') as Map,
        );
        final desired = <int, Map>{};
        for (final row in (plan['Items'] as List).whereType<Map>()) {
          final payload = row['Payload'].toString();
          if (payload.startsWith('session:') &&
              startedIds.contains(int.tryParse(payload.split(':').last))) {
            continue;
          }
          desired[(row['ID'] as num).toInt()] = row;
        }
        final pending = await _plugin.pendingNotificationRequests();
        final managed = pending
            .where(
              (row) =>
                  (row.payload ?? '').startsWith('session:') ||
                  (row.payload ?? '').startsWith('reminder:'),
            )
            .map((row) => row.id)
            .toSet();
        for (final id in managed) {
          if (token != await AuthService.getToken()) {
            return;
          }
          if (!desired.containsKey(id)) {
            await _plugin.cancel(id);
            await NotificationHistoryService.cancel(id, expectedToken: token);
          }
        }
        for (final key in old.keys) {
          final id = int.tryParse(key);
          if (id != null && !desired.containsKey(id)) {
            await NotificationHistoryService.cancel(id, expectedToken: token);
          }
        }
        final ledger = <String, dynamic>{};
        for (final entry in desired.entries) {
          if (token != await AuthService.getToken()) {
            return;
          }
          final id = entry.key;
          final row = entry.value;
          final when = DateTime.parse(row['NotifyAt'].toString());
          if (!when.isAfter(DateTime.now())) {
            continue;
          }
          final signature = jsonEncode([
            row['TemplateID'],
            row['Title'],
            row['Body'],
            row['NotifyAt'],
            row['Payload'],
          ]);
          final study = row['Channel'] == 'study';
          if (old['$id'] != signature || !managed.contains(id)) {
            await _plugin.cancel(id);
            await NotificationHistoryService.cancel(id, expectedToken: token);
            if (token != await AuthService.getToken()) {
              return;
            }
            final body = row['Body'].toString();
            final details = NotificationDetails(
              android: AndroidNotificationDetails(
                study ? 'unixstudy_reminders_v1' : 'unixstudy_assessments',
                study ? 'UniXStudy Study Reminders' : 'Assessment Reminders',
                channelDescription: study
                    ? 'Upcoming study sessions with sound and vibration'
                    : 'Reminders for upcoming assessments',
                importance: study ? Importance.max : Importance.high,
                priority: Priority.high,
                visibility: NotificationVisibility.public,
                styleInformation: BigTextStyleInformation(body),
              ),
            );
            await _plugin.zonedSchedule(
              id,
              row['Title'].toString(),
              body,
              tz.TZDateTime.from(when, tz.local),
              details,
              androidScheduleMode: study
                  ? _mode
                  : AndroidScheduleMode.inexactAllowWhileIdle,
              payload: row['Payload'].toString(),
            );
            if (token != await AuthService.getToken()) {
              await _plugin.cancel(id);
              return;
            }
          }
          await NotificationHistoryService.scheduled(
            id: id,
            title: row['Title'].toString(),
            body: row['Body'].toString(),
            when: when,
            payload: row['Payload'].toString(),
            type: study ? 'Study Reminder' : 'AssessmentReminder',
            expectedToken: token,
          );
          ledger['$id'] = signature;
        }
        await prefs.setString(_ledgerKey, jsonEncode(ledger));
      });

  static Future<void> clearAll() => _enqueue(() async {
    await initialise();
    final prefs = await SharedPreferences.getInstance();
    final ledger = Map<String, dynamic>.from(
      jsonDecode(prefs.getString(_ledgerKey) ?? '{}') as Map,
    );
    final pending = await _plugin.pendingNotificationRequests();
    final ids = <int>{
      for (final key in ledger.keys) int.parse(key),
      for (final row in pending)
        if ((row.payload ?? '').startsWith('session:') ||
            (row.payload ?? '').startsWith('reminder:'))
          row.id,
    };
    for (final id in {...ids, 88001, 88002}) {
      await _plugin.cancel(id);
    }
    await prefs.remove(_ledgerKey);
  });
}
