
import 'enrollment_service.dart';

class ScoresService {
  static Future<List<Map<String, dynamic>>> myScores({
    int? studentCourseId,
  }) async {
    final query = <String, String>{};

    if (studentCourseId != null) {
      query['student_course_id'] = '$studentCourseId';
    }

    final data = await EnrollmentService.request(
      'GET',
      '/scores/my-scores',
      query: query.isEmpty ? null : query,
    );

    return EnrollmentService.toList(data);
  }

  static Future<void> addScore({
    required int studentCourseId,
    required String assessmentType,
    required double score,
    required double maxScore,
    required DateTime recordedDate,
  }) async {
    await EnrollmentService.request(
      'POST',
      '/scores/my-scores',
      body: _payload(
        studentCourseId,
        assessmentType,
        score,
        maxScore,
        recordedDate,
      ),
    );
  }

  static Future<void> updateScore({
    required int scoreId,
    required int studentCourseId,
    required String assessmentType,
    required double score,
    required double maxScore,
    required DateTime recordedDate,
  }) async {
    await EnrollmentService.request(
      'PUT',
      '/scores/my-scores/$scoreId',
      body: _payload(
        studentCourseId,
        assessmentType,
        score,
        maxScore,
        recordedDate,
      ),
    );
  }

  static Future<void> deleteScore(int scoreId) async {
    await EnrollmentService.request(
      'DELETE',
      '/scores/my-scores/$scoreId',
    );
  }

  static Map<String, dynamic> _payload(
    int studentCourseId,
    String assessmentType,
    double score,
    double maxScore,
    DateTime recordedDate,
  ) {
    final type = assessmentType.trim();

    if (studentCourseId <= 0) {
      throw Exception('Invalid enrolled course.');
    }

    if (type.isEmpty || type.length > 100) {
      throw Exception(
        'Assessment name must contain 1–100 characters.',
      );
    }

    if (!score.isFinite ||
        !maxScore.isFinite ||
        score < 0 ||
        maxScore <= 0 ||
        maxScore > 100 ||
        score > maxScore) {
      throw Exception(
        'Score must be between 0 and maximum score, '
        'and maximum score must be 1–100.',
      );
    }

    return {
      'student_course_id': studentCourseId,
      'assessment_type': type,
      'score': score,
      'max_score': maxScore,
      'recorded_date':
          recordedDate.toIso8601String().substring(0, 10),
    };
  }
}
