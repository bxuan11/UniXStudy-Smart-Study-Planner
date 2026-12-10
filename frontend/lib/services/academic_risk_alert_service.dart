import 'exam_notification_navigation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'enrollment_service.dart';
import 'student_local_storage.dart';

class AcademicRiskAlertService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _id = 1999000001;
  static bool _ready = false;
  static Future<Map<String, dynamic>?>? _pending;
  static int _generation = 0;
  static String? _signature;

  static Future<void> _init() async {
    if (_ready) return;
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
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        'unixstudy_academic_risk_v1',
        'Academic Risk Alerts',
        description: 'Academic risk and study recommendations',
        importance: Importance.high,
      ),
    );
    _ready = true;
  }

  static Future<void> clear() async {
    _generation++;
    _signature = null;
    try {
      await _init();
      await _plugin.cancel(_id);
    } catch (e) {
      debugPrint('Risk alert cancellation unavailable: $e');
    }
  }

  static Future<Map<String, dynamic>?> sync() {
    final pending = _pending;
    if (pending != null) return pending;
    final task = _sync();
    _pending = task;
    return task.whenComplete(() {
      _pending = null;
    });
  }

  static Future<Map<String, dynamic>?> _sync() async {
    final generation = _generation;
    try {
      final token = await AuthService.getToken();
      if (token == null || token.isEmpty) {
        await clear();
        return null;
      }
      final key = await StudentLocalStorage.scopedKey('academic_risk_alert_v1');
      final prefs = await SharedPreferences.getInstance();
      final owner = prefs.getString('academic_risk_alert_owner_v1');
      if (owner != key) {
        await _init();
        await _plugin.cancel(_id);
        _signature = null;
        await prefs.setString('academic_risk_alert_owner_v1', key);
      }
      final raw = await EnrollmentService.request(
        'POST',
        '/planner/risk-alert/sync',
      );
      if (generation != _generation ||
          await StudentLocalStorage.scopedKey('academic_risk_alert_v1') !=
              key) {
        return null;
      }
      final data = Map<String, dynamic>.from(raw as Map);
      final courses = data['Courses'];
      final notice = data['Notification'];
      if (data['Enabled'] != true ||
          courses is! List ||
          courses.isEmpty ||
          notice is! Map) {
        await _init();
        await _plugin.cancel(_id);
        _signature = null;
        return data;
      }
      final signature =
          'risk_v3:$key:${notice['NotificationID']}:'
          '${data['Title']}:${notice['Message']}';
      if (_signature != signature) {
        await _init();
        if (generation != _generation) return null;
        await _plugin.show(
          _id,
          data['Title']?.toString() ?? 'High Risk Alert',
          notice['Message'].toString(),
          
          NotificationDetails(
            android: AndroidNotificationDetails(
              'unixstudy_academic_risk_v1',
              'Academic Risk Alerts',
              importance: Importance.high,
              priority: Priority.high,
              visibility: NotificationVisibility.private,
              styleInformation: BigTextStyleInformation(
                notice['Message'].toString(),
                contentTitle: data['Title']?.toString() ?? 'High Risk Alert',
              ),
              ongoing: true,
              autoCancel: false,
              onlyAlertOnce: false,
            ),
          ),
          payload: 'academic-risk',
        );
        if (generation != _generation) {
          await _plugin.cancel(_id);
          return null;
        }
        _signature = signature;
      }
      return data;
    } catch (e) {
      debugPrint('Academic risk alert sync unavailable: $e');
      // Never invent a risk result on network failure.
      return null;
    }
  }
}
