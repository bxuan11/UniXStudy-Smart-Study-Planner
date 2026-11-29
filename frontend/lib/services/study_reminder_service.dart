import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class StudyReminderService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _ready = false;
  static AndroidScheduleMode _mode = AndroidScheduleMode.inexactAllowWhileIdle;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'unixstudy_reminders_v1',
      'UniXStudy Study Reminders',
      channelDescription: 'Upcoming study sessions with sound and vibration',
      importance: Importance.max,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      playSound: true,
      enableVibration: true,
      showWhen: true,
    ),
  );

  static Future<void> initialise() async {
    if (_ready) return;

    // This project uses Malaysian local study times.
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kuala_Lumpur'));

    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_unixstudy_notification'),
      ),
    );

    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await android?.requestNotificationsPermission();

    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        'unixstudy_reminders_v1',
        'UniXStudy Study Reminders',
        description: 'Upcoming study sessions with sound and vibration',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );

    try {
      var allowed = await android?.canScheduleExactNotifications();

      if (allowed == false) {
        allowed = await android?.requestExactAlarmsPermission();
      }

      if (allowed == true) {
        _mode = AndroidScheduleMode.exactAllowWhileIdle;
      }
    } catch (e) {
      debugPrint('Exact alarm permission unavailable: $e');
    }

    _ready = true;
  }

  static int _id(int sessionId, int index) {
    return 100000 + sessionId * 3 + index;
  }

  static DateTime? _sessionTime(Map<String, dynamic> session, String field) {
    final day = DateTime.tryParse(session['ScheduledDate']?.toString() ?? '');

    final parts = (session[field]?.toString() ?? '').split(':');

    if (day == null || parts.length < 2) return null;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);

    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }

    return DateTime(day.year, day.month, day.day, hour, minute);
  }

  static Future<void> _schedule(
    int id,
    DateTime when,
    String title,
    String body,
    int sessionId,
  ) async {
    if (!when.isAfter(DateTime.now())) return;

    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        tz.TZDateTime.from(when, tz.local),
        _details,
        androidScheduleMode: _mode,
        payload: 'session:$sessionId',
      );
    } catch (e) {
      debugPrint('Unable to schedule notification $id: $e');
    }
  }

  static Future<void> syncSessions(
    List<Map<String, dynamic>> sessions, {
    required Set<int> startedIds,
  }) async {
    await initialise();

    final ordered = [...sessions];

    ordered.sort((a, b) {
      final left = _sessionTime(a, 'StartTime') ?? DateTime(2100);
      final right = _sessionTime(b, 'StartTime') ?? DateTime(2100);
      return left.compareTo(right);
    });

    DateTime? previousEnd;

    for (final session in ordered) {
      final sid = int.tryParse(session['SessionID']?.toString() ?? '');

      if (sid == null || sid <= 0) continue;

      // Remove stale reminders for this session first.
      for (var i = 0; i < 3; i++) {
        await _plugin.cancel(_id(sid, i));
      }

      final status = session['Status']?.toString() ?? 'Planned';

      if (status != 'Planned' && status != 'Rescheduled') {
        continue;
      }

      final start = _sessionTime(session, 'StartTime');

      final end = _sessionTime(session, 'EndTime');

      if (start == null || end == null) continue;

      if (startedIds.contains(sid)) continue;

      if (!start.isAfter(DateTime.now())) continue;

      final course =
          session['CourseCode']?.toString() ??
          session['StudentCourseID']?.toString() ??
          'Study Session';

      // Suppress advance reminders for back-to-back sessions.
      final closeToPrevious =
          previousEnd != null && start.difference(previousEnd).inMinutes < 10;

      if (!closeToPrevious) {
        await _schedule(
          _id(sid, 0),
          start.subtract(const Duration(minutes: 10)),
          'UniXStudy · In 10 minutes',
          '$course study session starts soon.',
          sid,
        );

        await _schedule(
          _id(sid, 1),
          start.subtract(const Duration(minutes: 5)),
          'UniXStudy · In 5 minutes',
          '$course · Prepare for your Focus Session.',
          sid,
        );
      }

      await _schedule(
        _id(sid, 2),
        start,
        'UniXStudy · Time to Focus!',
        '$course · Tap to open UniXStudy.',
        sid,
      );

      if (previousEnd == null || end.isAfter(previousEnd)) {
        previousEnd = end;
      }
    }
  }
}
