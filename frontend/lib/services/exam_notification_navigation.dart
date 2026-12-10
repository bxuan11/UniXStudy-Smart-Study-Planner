
import 'package:flutter/material.dart';
import 'auth_service.dart';
import 'exam_day_notifications.dart';
import 'local_notification_service.dart';

class ExamNotificationNavigation {
  static final navigatorKey = GlobalKey<NavigatorState>();
  static String? _queued;
  static bool _opening = false;

  static void receive(String? payload) {
    if (payload == null ||
        !(payload.startsWith('exam-day:') || payload.startsWith('reminder:'))) {
      return;
    }
    _queued = payload;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      drain();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static Future<void> drain() async {
    if (_opening || _queued == null || navigatorKey.currentState == null) {
      return;
    }
    _opening = true;
    try {
      if (!await AuthService.hasValidSession()) {
        return;
      }
      final nav = navigatorKey.currentState;
      final payload = _queued;
      if (nav == null || payload == null) {
        return;
      }
      final parts = payload.split(':');
      final id = parts.length == 2 ? int.tryParse(parts[1]) : null;
      _queued = null;
      if (id == null || id <= 0) {
        return;
      }
      final isExam = parts.first == 'exam-day';
      if (isExam && (id <= 1500000000 || id >= 1600000000)) {
        return;
      }
      // Navigate first; acknowledgement must not block the user reaching the page.
      nav.pushNamed('/exam-score-entry', arguments: payload);
      try {
        if (isExam) {
          await ExamDayNotifications.acknowledge(id - 1500000000);
        } else {
          await LocalNotificationService.cancel(id);
        }
      } catch (error) {
        debugPrint('Notification acknowledgement failed: $error');
      }
    } catch (error) {
      debugPrint('Notification routing failed: $error');
    } finally {
      _opening = false;
    }
  }
}
