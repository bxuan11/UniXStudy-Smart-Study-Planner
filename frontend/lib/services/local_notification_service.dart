import 'auth_service.dart';

import 'notification_history_service.dart';
import 'study_reminder_service.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'exam_notification_navigation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class LocalNotificationService {
  static bool _launchExamPayloadRead = false;
  static Future<void> openLaunchNotification() async {
    if (_launchExamPayloadRead) {
      return;
    }
    _launchExamPayloadRead = true;
    try {
      await initialize();
      // native Activity retains the one-shot state
      // across Flutter hot restarts. Normal Android launches return null.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final payload = await const MethodChannel(
          'unixstudy/notification_launch_once',
        ).invokeMethod<String>('consumeLaunchPayload');
        if (payload != null) {
          ExamNotificationNavigation.receive(payload);
        }
      } else {
        final details = await _plugin.getNotificationAppLaunchDetails();
        if (details?.didNotificationLaunchApp == true) {
          ExamNotificationNavigation.receive(
            details?.notificationResponse?.payload,
          );
        }
      }
    } catch (_) {
      _launchExamPayloadRead = false;
    }
    await ExamNotificationNavigation.drain();
  }

  // dedicated Android channel; assessment channel unchanged.
  static Future<Set<int>> examDayPendingIds() async {
    await initialize();
    return (await _plugin.pendingNotificationRequests())
        .map((item) => item.id)
        .toSet();
  }

  static Future<void> scheduleExamDay({
    required int id,
    required String title,
    required String body,
    required String examDate,
  }) async {
    final historyToken = await AuthService.getToken();
    if (historyToken == null || historyToken.isEmpty) {
      return;
    }
    await initialize();
    final androidPlatform = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (await androidPlatform?.areNotificationsEnabled() == false) {
      throw StateError('Android notifications are disabled');
    }
    final day = DateTime.parse(examDate);
    final malaysia = tz.getLocation('Asia/Kuala_Lumpur');
    final now = tz.TZDateTime.now(malaysia);
    final when = tz.TZDateTime(malaysia, day.year, day.month, day.day, 8);
    final end = tz.TZDateTime(malaysia, day.year, day.month, day.day + 1);
    if (!end.isAfter(now)) {
      await _plugin.cancel(id);
      await NotificationHistoryService.cancel(id, expectedToken: historyToken);
      return;
    }
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'unixstudy_exam_day_v1',
        'Exam-day Reminders',
        channelDescription: 'Exam reminders on the examination day',
        importance: Importance.high,
        priority: Priority.high,
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        styleInformation: BigTextStyleInformation(body),
      ),
    );
    if (when.isAfter(now)) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final exact = await android?.canScheduleExactNotifications() ?? false;
      await _plugin.cancel(id);
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          when,
          details,
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'exam-day:$id',
        );
      } catch (_) {
        if (!exact) rethrow;
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          when,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'exam-day:$id',
        );
      }
    } else {
      await _plugin.cancel(id);
      await _plugin.show(id, title, body, details, payload: 'exam-day:$id');
    }
    await NotificationHistoryService.scheduled(
      id: id,
      title: title,
      body: body,
      when: when,
      payload: 'exam-day:$id',
      type: 'ExamCountdown',
      expectedToken: historyToken,
    );
  }

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _ready = false;

  static const NotificationDetails _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'unixstudy_assessments',
      'Assessment Reminders',
      channelDescription: 'Reminders for upcoming assessments',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
    ),
  );

  static Future<void> initialize() async {
    if (_ready) return;

    tzdata.initializeTimeZones();

    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));

    const android = AndroidInitializationSettings('ic_unixstudy_notification');

    const settings = InitializationSettings(android: android);

    
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        ExamNotificationNavigation.receive(response.payload);
      },
    );

    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.requestNotificationsPermission();

    _ready = true;
  }

  
  // Legacy callers still compile, but only server-rendered plans can schedule assessments.
  static Future<void> schedule({
    required int reminderId,
    required String title,
    required String body,
    required DateTime dueAt,
    required int minutesBefore,
  }) async {
    await StudyReminderService.syncAll();
  }

  static Future<void> cancel(int reminderId) async {
    await initialize();
    await _plugin.cancel(reminderId);
    try {
      await NotificationHistoryService.cancel(reminderId);
    } catch (_) {
      // The native cancellation must still succeed during logout.
    }
  }

  static Future<void> showTestNotification() async {
    await initialize();

    await _plugin.show(
      2000000000,
      'UniXStudy Test Notification',
      'Your Android notifications are working.',
      _notificationDetails,
    );
  }
}
