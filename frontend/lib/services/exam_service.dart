import 'exam_day_notifications.dart';
import 'auth_service.dart';
import 'dart:async';

import 'enrollment_service.dart';

class ExamService {
  static Future<List<Map<String, dynamic>>> myExams() async {
    final data = await EnrollmentService.request('GET', '/exams/my-exams');

    return EnrollmentService.toList(data);
  }

  static Future<void> updateExam({
    required int studentCourseId,
    required DateTime? examDate,
    required bool reminderSet,
  }) async {
    final examDayToken = await AuthService.getToken();
    await EnrollmentService.request(
      'PUT',
      '/exams/my-exams/$studentCourseId',
      body: {
        'exam_date': examDate == null
            ? null
            : '${examDate.year}-'
                  '${examDate.month.toString().padLeft(2, '0')}-'
                  '${examDate.day.toString().padLeft(2, '0')}',
        'reminder_set': reminderSet,
      },
    );
    // schedule only after a successful server write.
    unawaited(
      ExamDayNotifications.afterUpdate(
        examDayToken,
        studentCourseId,
        examDate,
        reminderSet,
      ),
    );
  }
}
