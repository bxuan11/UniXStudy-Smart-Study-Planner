import 'fast_api_cache.dart';
import 'dart:async';

import 'auth_service.dart';

class EnrollmentService {
  // Reuse the same HTTP client to reduce connection overhead.
  // The client does not store any student's JWT.

  static Future<dynamic> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    
    bool forceRefresh = false,
    void Function(dynamic)? onCached,
  }) async {
    final token = await AuthService.getToken();

    if (token == null || token.isEmpty) {
      throw Exception('Please login again.');
    }

    try {
      return await FastApiCache.request(
        token: token,
        baseUrl: AuthService.baseUrl,
        method: method,
        path: path,
        body: body,
        query: query,
        forceRefresh: forceRefresh,
        onCached: onCached,
      );
    } on FastApiUnauthorizedException {
      await AuthService.logout();
      throw Exception('Session expired. Please login again.');
    }
  }

  static List<Map<String, dynamic>> toList(dynamic data) {
    return (data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  // =========================================================
  // 1. AVAILABLE MASTER COURSES
  // =========================================================

  
  static Future<List<Map<String, dynamic>>> availableCourses({
    bool includeOutline = false,
  }) async {
    final response = await request(
      'GET',
      '/enrollment/available-courses',
      query: includeOutline ? {'include_outline': 'true'} : null,
    );

    return toList(response);
  }

  // =========================================================
  // 2. MY ENROLLED COURSES
  // =========================================================

  static Future<List<Map<String, dynamic>>> myEnrollments() async {
    final response = await request('GET', '/enrollment/my-courses');

    return toList(response);
  }

  // =========================================================
  // 3. ENROLL INTO A COURSE
  // =========================================================

  static Future<void> enroll({
    required int courseId,
    required String semester,
    required String enrollmentType,
    String studyType = 'Normal',
  }) async {
    await request(
      'POST',
      '/enrollment/my-courses',
      body: {
        'course_id': courseId,
        'semester': semester,
        'enrollment_type': enrollmentType,
        if (enrollmentType == 'Core' || enrollmentType == 'Elective')
          'study_type': studyType,
      },
    );
  }

  // =========================================================
  // 4. DELETE COURSE ENROLLMENT
  // =========================================================

  static String enrollmentLabel(Map<String, dynamic> row) {
    final legacy = row['EnrollmentType']?.toString() ?? '';
    final category =
        row['CourseType']?.toString() ??
        (['Core', 'Elective'].contains(legacy) ? legacy : 'Not specified');
    final attempt =
        row['StudyType']?.toString() ??
        (['Resit', 'Repeat'].contains(legacy) ? legacy : 'Normal');
    return '$category · $attempt';
  }

  static Future<void> deleteEnrollment(int studentCourseId) async {
    await request('DELETE', '/enrollment/my-courses/$studentCourseId');
  }
}
