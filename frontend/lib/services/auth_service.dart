
import 'notification_history_service.dart';
import 'study_reminder_service.dart';
import 'exam_day_notifications.dart';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'fast_api_cache.dart';

class AuthService {
  static const String baseUrl = 'http://127.0.0.1:8000';
  static const _storage = FlutterSecureStorage();

  static Future<Map<String, dynamic>> login(
    String email,
    String password,
  ) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/auth/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 15));

    final data = jsonDecode(response.body);

    if (response.statusCode != 200) {
      throw Exception(
        data is Map
            ? data['detail']?.toString() ?? 'Login failed'
            : 'Login failed',
      );
    }

    final result = Map<String, dynamic>.from(data);
    final accessToken = result['access_token'] as String?;
    final refreshToken = result['refresh_token'] as String?;

    if (accessToken == null || refreshToken == null) {
      throw Exception('Login session missing');
    }
    FastApiCache.clear();

    await _storage.write(key: 'access_token', value: accessToken);
    await _storage.write(key: 'refresh_token', value: refreshToken);

    await _syncRegistrationAcademicProfile(
      accessToken,
      result['academic_registration'],
    );
    FastApiCache.clear();

    return result;
  }

  static Future<void> _syncRegistrationAcademicProfile(
    String token,
    dynamic metadata,
  ) async {
    if (metadata is! Map) return;

    final university = metadata['academic_university']?.toString() ?? '';
    final qualification = metadata['academic_qualification']?.toString() ?? '';
    final programme = metadata['academic_programme']?.toString() ?? '';

    if (university.isEmpty || qualification.isEmpty || programme.isEmpty) {
      return;
    }

    // New: read the ProgrammeID saved during registration.
    final rawProgrammeId = metadata['academic_programme_id'];

    final int? programmeId = rawProgrammeId == null
        ? null
        : int.tryParse(rawProgrammeId.toString());

    // Do not overwrite a profile already managed by the student.
    try {
      final existing = await http
          .get(
            Uri.parse('$baseUrl/academic/me'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));

      if (existing.statusCode != 200) return;

      if (existing.body.trim() != 'null' && existing.body.trim().isNotEmpty) {
        return;
      }

      final year = metadata['academic_year'];
      final semester = metadata['academic_semester'];

      final yearNumber = year is int
          ? year
          : int.tryParse(year?.toString() ?? '');

      final semesterNumber = semester is int
          ? semester
          : int.tryParse(semester?.toString() ?? '');

      if (yearNumber == null || semesterNumber == null) {
        return;
      }

      final version = metadata['academic_curriculum_version']?.toString() ?? '';

      final response = await http
          .put(
            Uri.parse('$baseUrl/academic/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'programme_id': programmeId,
              'custom_university': programmeId == null ? university : null,
              'custom_qualification': programmeId == null
                  ? qualification
                  : null,
              'custom_programme': programmeId == null ? programme : null,
              'curriculum_version': version.isEmpty ? null : version,
              'year_of_study': yearNumber,
              'semester': semesterNumber,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        // Profile saved successfully.
      }
    } catch (_) {
      // Do not block login if the academic service is unavailable.
    }
  }

  static Future<String?> getToken() {
    return _storage.read(key: 'access_token');
  }

  static Future<bool> hasValidSession() async {
    final token = await getToken();
    if (token == null) return false;

    final response = await http
        .get(
          Uri.parse('$baseUrl/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode == 401) {
      await logout();
      return false;
    }

    if (response.statusCode != 200) {
      throw Exception('Unable to verify login session');
    }

    return true;
  }

  static Future<Map<String, dynamic>> getStudentProfile() async {
    final token = await getToken();

    if (token == null) {
      throw Exception('Please login again');
    }

    final response = await http
        .get(
          Uri.parse('$baseUrl/students/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body));
    }

    if (response.statusCode == 401) {
      await logout();
      throw Exception('Session expired. Please login again.');
    }

    final data = jsonDecode(response.body);

    throw Exception(
      data is Map
          ? data['detail']?.toString() ?? 'Unable to load profile'
          : 'Unable to load profile',
    );
  }

  static Future<void> logout() async {
    FastApiCache.clear();

    try {
      await NotificationHistoryService.clearUpcoming();
    } catch (_) {
      // No logged-in history or storage unavailable; continue sign-out.
    }
    await _storage.delete(key: 'access_token');
    
    try {
      await StudyReminderService.clearAll();
    } catch (_) {
      // Account sign-out must still finish when native notification cleanup fails.
    }
    await _storage.delete(key: 'refresh_token');
    // remove only exam notifications on logout.
    await ExamDayNotifications.clearAll();
  }

  static Future<String> register({
    required String fullName,
    required String email,
    required String password,
    required String programme,
    required String yearOfStudy,
    required String university,
    required String qualification,
    required String curriculumVersion,
    required int semester,
    int? programmeId,
  }) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/auth/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'full_name': fullName.trim(),
            'email': email.trim(),
            'password': password,
            'programme': programme.trim(),
            'year_of_study': yearOfStudy.trim(),
            'university': university.trim(),
            'qualification': qualification.trim(),
            'curriculum_version': curriculumVersion.trim(),
            'semester': semester,
            'programme_id': programmeId,
          }),
        )
        .timeout(const Duration(seconds: 20));

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data['message']?.toString() ?? 'Please verify your email.';
    }

    throw Exception(
      data is Map
          ? data['detail']?.toString() ?? 'Registration failed'
          : 'Registration failed',
    );
  }
}
