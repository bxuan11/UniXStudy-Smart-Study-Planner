
import 'enrollment_service.dart';

class AcademicService {
  static Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) {
    return EnrollmentService.request(method, path, body: body, query: query);
  }

  static Future<List<Map<String, dynamic>>> universities() async {
    final data = await _request('GET', '/academic/universities');
    return _toList(data);
  }

  static Future<List<Map<String, dynamic>>> programmes(int universityId) async {
    final data = await _request(
      'GET',
      '/academic/programmes',
      query: {'university_id': '$universityId'},
    );
    return _toList(data);
  }

  static Future<List<String>> curriculumVersions(int programmeId) async {
    final data = await _request(
      'GET',
      '/academic/curriculum-versions',
      query: {'programme_id': '$programmeId'},
    );
    return (data as List).map((e) => e.toString()).toList();
  }

  static Future<List<Map<String, dynamic>>> semesterCourses({
    required int programmeId,
    required String curriculumVersion,
    required int year,
    required int semester,
  }) async {
    final data = await _request(
      'GET',
      '/academic/semester-courses',
      query: {
        'programme_id': '$programmeId',
        'curriculum_version': curriculumVersion,
        'year': '$year',
        'semester': '$semester',
      },
    );
    return _toList(data);
  }

  static Future<Map<String, dynamic>?> getProfile() async {
    final data = await _request('GET', '/academic/me');
    if (data == null) return null;
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<Map<String, dynamic>> saveProfile({
    int? programmeId,
    String? customUniversity,
    String? customQualification,
    String? customProgramme,
    String? curriculumVersion,
    required int year,
    required int semester,
  }) async {
    final data = await _request(
      'PUT',
      '/academic/me',
      body: {
        'programme_id': programmeId,
        'custom_university': customUniversity,
        'custom_qualification': customQualification,
        'custom_programme': customProgramme,
        'curriculum_version': curriculumVersion,
        'year_of_study': year,
        'semester': semester,
      },
    );
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<List<Map<String, dynamic>>> myCourses({
    int? year,
    int? semester,
  }) async {
    final query = <String, String>{};
    if (year != null) query['year'] = '$year';
    if (semester != null) query['semester'] = '$semester';

    final data = await _request(
      'GET',
      '/academic/my-courses',
      query: query.isEmpty ? null : query,
    );
    return _toList(data);
  }

  static Future<void> addCourse({
    required String code,
    required String name,
    required int credits,
    required int year,
    required int semester,
    String? courseType,
    String? studyType,
  }) async {
    await _request(
      'POST',
      '/academic/my-courses',
      body: {
        'course_code': code,
        'course_name': name,
        'credit_hours': credits,
        'year_of_study': year,
        'semester': semester,
        'course_type': ?courseType,
        'study_type': ?studyType,
      },
    );
  }

  static Future<void> updateCourse({
    required int courseId,
    required String code,
    required String name,
    required int credits,
    required int year,
    required int semester,
    String? courseType,
    String? studyType,
  }) async {
    await _request(
      'PUT',
      '/academic/my-courses/$courseId',
      body: {
        'course_code': code,
        'course_name': name,
        'credit_hours': credits,
        'year_of_study': year,
        'semester': semester,
        'course_type': ?courseType,
        'study_type': ?studyType,
      },
    );
  }

  static Future<void> deleteCourse(int courseId) async {
    await _request('DELETE', '/academic/my-courses/$courseId');
  }

  static List<Map<String, dynamic>> _toList(dynamic data) {
    return (data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }
}
