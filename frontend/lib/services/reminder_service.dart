
import 'enrollment_service.dart';

class ReminderService {
  static Future<List<Map<String, dynamic>>> getReminders() async {
    final data = await EnrollmentService.request(
      'GET',
      '/reminders/my-reminders',
    );
    return EnrollmentService.toList(data);
  }

  static Future<Map<String, dynamic>> addReminder({
    required int studentCourseId,
    required String type,
    required String name,
    required DateTime dueAt,
    required int minutesBefore,
    required bool enabled,
  }) async {
    final data = await EnrollmentService.request(
      'POST',
      '/reminders/my-reminders',
      body: _body(
        studentCourseId, type, name,
        dueAt, minutesBefore, enabled,
      ),
    );
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<Map<String, dynamic>> updateReminder({
    required int reminderId,
    required int studentCourseId,
    required String type,
    required String name,
    required DateTime dueAt,
    required int minutesBefore,
    required bool enabled,
  }) async {
    final data = await EnrollmentService.request(
      'PUT',
      '/reminders/my-reminders/$reminderId',
      body: _body(
        studentCourseId, type, name,
        dueAt, minutesBefore, enabled,
      ),
    );
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<void> deleteReminder(int id) async {
    await EnrollmentService.request(
      'DELETE',
      '/reminders/my-reminders/$id',
    );
  }

  static Map<String, dynamic> _body(
    int studentCourseId,
    String type,
    String name,
    DateTime dueAt,
    int minutesBefore,
    bool enabled,
  ) {
    return {
      'student_course_id': studentCourseId,
      'assessment_type': type.trim(),
      'assessment_name': name.trim(),
      'due_at': dueAt.toUtc().toIso8601String(),
      'minutes_before': minutesBefore,
      'reminder_enabled': enabled,
    };
  }
}
