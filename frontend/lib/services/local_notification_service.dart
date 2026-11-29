
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class LocalNotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _ready = false;

  static const NotificationDetails _notificationDetails =
      NotificationDetails(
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

    const android = AndroidInitializationSettings(
      'ic_unixstudy_notification',
    );

    const settings = InitializationSettings(
      android: android,
    );

    await _plugin.initialize(settings);

    final androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await androidPlugin?.requestNotificationsPermission();

    _ready = true;
  }

  static Future<void> schedule({
    required int reminderId,
    required String title,
    required String body,
    required DateTime dueAt,
    required int minutesBefore,
  }) async {
    await initialize();

    final notifyAt = dueAt.subtract(
      Duration(minutes: minutesBefore),
    );

    await _plugin.cancel(reminderId);

    if (!notifyAt.isAfter(DateTime.now())) {
      return;
    }

    await _plugin.zonedSchedule(
      reminderId,
      title,
      body,
      tz.TZDateTime.from(notifyAt, tz.local),
      _notificationDetails,
      androidScheduleMode:
          AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'reminder:$reminderId',
    );
  }

  static Future<void> cancel(int reminderId) async {
    await initialize();
    await _plugin.cancel(reminderId);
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
