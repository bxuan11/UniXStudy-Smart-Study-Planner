import 'student_local_storage.dart';
import 'fast_api_cache.dart';

import 'enrollment_service.dart';

class StudyTimetableService {
  // =========================================================
  // CGPA GOAL - SHARED WITH WHAT-IF
  // =========================================================

  static Future<Map<String, dynamic>?> readAppliedGoal() async {
    return StudentLocalStorage.readGoal();
  }

  // =========================================================
  // 1. GET ALL MY TIMETABLES
  // =========================================================

  static Future<List<Map<String, dynamic>>> myTimetables() async {
    final response = await EnrollmentService.request(
      'GET',
      '/study-timetable/my-timetables',
    );

    return EnrollmentService.toList(response);
  }

  // =========================================================
  // 2. GET WEEKLY TIMETABLE
  // =========================================================

  static Future<Map<String, dynamic>> getWeek(String weekStartDate) async {
    final response = await EnrollmentService.request(
      'GET',
      '/study-timetable/week/$weekStartDate',
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 3. CONFIRM AND SAVE STUDY PLAN
  // =========================================================

  static Future<Map<String, dynamic>> confirmPlan({
    required String weekStartDate,
    required List<Map<String, dynamic>> sessions,
  }) async {
    final response = await EnrollmentService.request(
      'POST',
      '/study-timetable/confirm',
      body: {'week_start_date': weekStartDate, 'sessions': sessions},
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // Append sessions to an existing week; no overwrite.
  static Future<Map<String, dynamic>> appendPlan({
    required String weekStartDate,
    required List<Map<String, dynamic>> sessions,
  }) async {
    final response = await EnrollmentService.request(
      'POST',
      '/study-timetable/append',
      body: {'week_start_date': weekStartDate, 'sessions': sessions},
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 4. MANUAL TIMETABLE PREVIEW
  // Original API and logic unchanged.
  // =========================================================

  static Future<Map<String, dynamic>> generatePreview({
    required List<Map<String, dynamic>> subjects,
    required List<Map<String, dynamic>> freeSlots,
  }) async {
    final response = await EnrollmentService.request(
      'POST',
      '/planner/timetable/preview',
      body: {'subjects': subjects, 'free_slots': freeSlots},
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 5. AUTOMATIC TIMETABLE PREVIEW
  // Pass the applied CGPA goal to the existing planner.
  // =========================================================

  static Future<Map<String, dynamic>> generateAutomaticPreview({
    required List<Map<String, dynamic>> freeSlots,
    Set<int>? selectedCourseIds,
    int preferredDurationMinutes = 90,
    int breakMinutes = 30,
    double? weeklyCapacityHours,
  }) async {
    if (freeSlots.isEmpty) {
      throw ArgumentError('At least one available study slot is required.');
    }

    final first = DateTime.parse(freeSlots.first['start'].toString());

    final date = DateTime(first.year, first.month, first.day);
    final monday = date.subtract(Duration(days: date.weekday - 1));

    await EnrollmentService.request(
      'POST',
      '/study-recovery/availability',
      body: {
        'week_start': monday.toIso8601String().substring(0, 10),
        'slots': freeSlots,
        'break_minutes': breakMinutes,
        'capacity_hours': weeklyCapacityHours,
      },
    );

    final goal = await readAppliedGoal();

    final body = <String, dynamic>{
      'free_slots': freeSlots,
      if (selectedCourseIds != null)
        'selected_course_ids': selectedCourseIds.toList(),
      'preferred_duration_minutes': preferredDurationMinutes,
      'break_minutes': breakMinutes,
      'weekly_capacity_hours': ?weeklyCapacityHours,
    };

    // Use a normal assignment instead of a conditional map element
    // to avoid the use_null_aware_elements analyzer lint.
    if (goal != null) {
      body['goal'] = goal;
    }

    final response = await EnrollmentService.request(
      'POST',
      '/planner/timetable/automatic-preview',
      body: body,
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 6. GET MY PLANNING COURSES
  // =========================================================

  static Future<List<Map<String, dynamic>>> myPlanningCourses() async {
    final response = await EnrollmentService.request(
      'GET',
      '/planner/my-courses',
    );

    return EnrollmentService.toList(response);
  }

  // =========================================================
  // 7. AUTOMATIC ACADEMIC ASSESSMENT
  // =========================================================

  static Future<List<Map<String, dynamic>>> automaticAssessment() async {
    final response = await EnrollmentService.request(
      'GET',
      '/planner/automatic-assessment',
    );

    if (response is List) {
      return response
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    }

    if (response is Map) {
      final data = Map<String, dynamic>.from(response);

      for (final key in [
        'Courses',
        'courses',
        'Assessments',
        'assessments',
        'Results',
        'results',
        'data',
      ]) {
        final value = data[key];

        if (value is List) {
          return value
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
        }
      }
    }

    throw const FormatException(
      'Unsupported automatic assessment response format.',
    );
  }

  // =========================================================
  // 8. MOVE STUDY SESSION
  // =========================================================

  static Future<Map<String, dynamic>> moveSession({
    required int sessionId,
    required String scheduledDate,
    required String startTime,
    required String endTime,
  }) async {
    final response = await EnrollmentService.request(
      'PATCH',
      '/study-timetable/sessions/$sessionId/move',
      body: {
        'scheduled_date': scheduledDate,
        'start_time': startTime,
        'end_time': endTime,
      },
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 9. UPDATE STUDY SESSION STATUS
  // =========================================================

  static Future<Map<String, dynamic>> updateSessionStatus({
    required int sessionId,
    required String status,
  }) async {
    final response = await EnrollmentService.request(
      'PATCH',
      '/session-progress/sessions/$sessionId/status',
      body: {'status': status},
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 10. SINGLE SESSION AUTO-RESCHEDULE
  // Portfolio original inputs unchanged.
  // =========================================================

  static Future<Map<String, dynamic>> manualRescheduleMissed({
    required int sessionId,
    required String scheduledDate,
    required String startTime,
    required String endTime,
  }) async {
    final response = await EnrollmentService.request(
      'POST',
      '/session-progress/sessions/$sessionId/manual-reschedule',
      body: {
        'scheduled_date': scheduledDate,
        'start_time': startTime,
        'end_time': endTime,
      },
    );

    return Map<String, dynamic>.from(response as Map);
  }

  static Future<Map<String, dynamic>> autoReschedule({
    required int sessionId,
    required String riskLevel,
    required int daysToExam,
    required int totalDays,
    required String examDate,
    required List<int> availableDays,
    required int availableStartHour,
    required int availableEndHour,
    bool useExplicitPreferences = false,
  }) async {
    final response = await EnrollmentService.request(
      'POST',
      '/session-progress/sessions/$sessionId/auto-reschedule',
      body: {
        'risk_level': riskLevel,
        'days_to_exam': daysToExam,
        'total_days': totalDays,
        'exam_date': examDate,
        'available_days': availableDays,
        'available_start_hour': availableStartHour,
        'available_end_hour': availableEndHour,
        'use_explicit_preferences': useExplicitPreferences,
      },
    );

    return Map<String, dynamic>.from(response as Map);
  }

  // =========================================================
  // 11. INTELLIGENT STUDY RECOMMENDATIONS
  //
  // Without goal: original behaviour-aware API.
  // With goal: same engine + CGPA goal adjustment.
  // =========================================================

  // UX_GOAL_PROCESS_V1: Explicit goal preview never saves a goal.
  static Future<Map<String, dynamic>> recommendationPreview(
    Map<String, dynamic>? goal,
  ) async {
    FastApiCache.clear();
    final response = goal == null
        ? await EnrollmentService.request('GET', '/planner/recommendations')
        : await EnrollmentService.request(
            'POST',
            '/planner/recommendations/goal-preview',
            body: goal,
          );
    final result = Map<String, dynamic>.from(response as Map);
    if (result['Recommendations'] is! List) {
      throw const FormatException('Invalid recommendations response.');
    }
    if (goal != null && result['GoalApplied'] != true) {
      throw StateError('The server did not accept the study goal.');
    }
    return result;
  }

  static List<Map<String, dynamic>> recommendationRows(
    Map<String, dynamic> result,
  ) {
    return (result['Recommendations'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> studyRecommendations() async {
    final goal = await readAppliedGoal();
    return recommendationRows(await recommendationPreview(goal));
  }
}
