// UX_GPA_INLINE_GUIDE_V1
// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import '../planner/study_progress_page.dart';
import '../../widgets/app_popup.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/enrollment_service.dart';
import '../../services/student_local_storage.dart';
import '../../services/auth_service.dart';
import '../../services/study_timetable_service.dart';
import '../../services/fast_api_cache.dart';

class GpaWhatIfPage extends StatefulWidget {
  const GpaWhatIfPage({super.key});

  @override
  State<GpaWhatIfPage> createState() => _GpaWhatIfPageState();
}

class _GradeCourse {
  final TextEditingController name;
  final TextEditingController credits;
  final int? studentCourseId;
  String grade;

  _GradeCourse({
    String courseName = '',
    String creditHours = '3',
    this.studentCourseId,
    this.grade = 'B',
  }) : name = TextEditingController(text: courseName),
       credits = TextEditingController(text: creditHours);

  bool get linkedToEnrollment => studentCourseId != null;

  void dispose() {
    name.dispose();
    credits.dispose();
  }
}

class _GpaWhatIfPageState extends State<GpaWhatIfPage> {
  static const primary = Color(0xFF3157C7);
  static const background = Color(0xFFF5F7FB);
  static const dark = Color(0xFF17233D);

  static const _guideKey = 'gpa_what_if_guide_seen_v1';
  static const _saveKey = 'gpa_what_if_simulation_v1';

  static const Map<String, double> gradePoints = {
    'A': 4.00,
    'A-': 3.67,
    'B+': 3.33,
    'B': 3.00,
    'B-': 2.67,
    'C+': 2.33,
    'C': 2.00,
    'C-': 1.67,
    'D': 1.00,
    'F': 0.00,
  };

  final List<_GradeCourse> courses = [];

  List<Map<String, dynamic>> myEnrolledCourses = [];
  int? selectedEnrollmentId;
  String? enrollmentLoadError;

  final previousCgpaController = TextEditingController();

  final previousCreditsController = TextEditingController();

  final targetCgpaController = TextEditingController();

  bool _loading = true;
  // UX_ACADEMIC_CLOUD_V1
  bool _cloudSimulationReady = false;
  String? _cloudSimulationOwner;
  bool _saveFailed = false;
  Timer? _saveTimer;

  // Serialise writes so an older save cannot overwrite a newer one.
  Future<void> _saveQueue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _initialisePage();
  }

  Future<void> _initialisePage() async {
    await _loadSimulation();
    await _readGoalStatus();

    try {
      final enrollments = await EnrollmentService.myEnrollments();

      if (!mounted) return;

      setState(() {
        myEnrolledCourses = enrollments;
        selectedEnrollmentId = enrollments.isNotEmpty
            ? int.tryParse(enrollments.first['StudentCourseID'].toString())
            : null;
      });
    } catch (e) {
      enrollmentLoadError = e.toString();
    }

    if (!mounted) return;

    setState(() {
      _loading = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _showGuideOnFirstVisit();
      }
    });
  }

  // --------------------------------
  // LOCAL DATA STORAGE
  // --------------------------------

  Future<void> _loadSimulation() async {
    try {
      final owner = await StudentLocalStorage.scopedKey(_saveKey);
      final decoded = await StudentLocalStorage.readSimulation();
      if (owner != await StudentLocalStorage.scopedKey(_saveKey)) {
        throw StateError('Account changed. Reopen GPA calculator.');
      }
      _cloudSimulationOwner = owner;
      _cloudSimulationReady = true;
      if (decoded == null) return;

      if (!mounted) return;
      previousCgpaController.text = decoded['previousCgpa']?.toString() ?? '';
      previousCreditsController.text =
          decoded['previousCredits']?.toString() ?? '';
      targetCgpaController.text = decoded['targetCgpa']?.toString() ?? '';
      final rawCourses = decoded['courses'];
      if (rawCourses is! List || rawCourses.isEmpty) return;

      final restored = <_GradeCourse>[];

      for (final item in rawCourses) {
        if (item is! Map) continue;

        // Ignore historical built-in placeholders, not actual enrollments.
        // This includes locally saved placeholder entries from older builds.
        final courseName = item['name']?.toString().trim() ?? '';
        final enrolledId = int.tryParse(
          item['studentCourseId']?.toString() ?? '',
        );
        if (enrolledId == null &&
            RegExp(r'^Course [123]$').hasMatch(courseName)) {
          continue;
        }

        final grade = item['grade']?.toString() ?? 'B';

        restored.add(
          _GradeCourse(
            studentCourseId: int.tryParse(
              item['studentCourseId']?.toString() ?? '',
            ),
            courseName: item['name']?.toString() ?? '',
            creditHours: item['credits']?.toString() ?? '3',
            grade: gradePoints.containsKey(grade) ? grade : 'B',
          ),
        );
      }

      if (restored.isEmpty) return;

      if (!mounted) {
        for (final course in restored) {
          course.dispose();
        }
        return;
      }

      for (final course in courses) {
        course.dispose();
      }

      courses
        ..clear()
        ..addAll(restored);
    } catch (error) {
      debugPrint('GPA load error: $error');
      if (mounted) {
        setState(() => _saveFailed = true);
      }
    }
  }

  String _createSnapshot() {
    return jsonEncode({
      'courses': courses.map((course) {
        return {
          'name': course.name.text,
          'credits': course.credits.text,
          'grade': course.grade,
          'studentCourseId': course.studentCourseId,
        };
      }).toList(),
      'previousCgpa': previousCgpaController.text,
      'previousCredits': previousCreditsController.text,
      'targetCgpa': targetCgpaController.text,
    });
  }

  void _scheduleSave() {
    if (_loading) return;

    _saveTimer?.cancel();

    _saveTimer = Timer(const Duration(milliseconds: 250), _saveNow);
  }

  void _saveNow() {
    if (_loading || !_cloudSimulationReady) return;

    _saveTimer?.cancel();

    final snapshot = _createSnapshot();
    final scopedKeyFuture = Future<String>.value(_cloudSimulationOwner!);

    _saveQueue = _saveQueue
        .catchError((Object error) {
          debugPrint('Previous GPA save error: $error');
        })
        .then((_) async {
          try {
            final success = await StudentLocalStorage.saveSimulation(
              Map<String, dynamic>.from(jsonDecode(snapshot) as Map),
              expectedOwner: await scopedKeyFuture,
            );

            if (!success) {
              throw Exception('Cloud save failed');
            }

            if (mounted && _saveFailed) {
              setState(() => _saveFailed = false);
            }
          } catch (error) {
            debugPrint('GPA save error: $error');

            if (mounted) {
              setState(() => _saveFailed = true);
            }
          }
        });
  }

  void _onChanged() {
    setState(() {});
    _scheduleSave();
  }

  // =========================================================
  // APPLIED CGPA STUDY GOAL
  // This is separate from calculator-only simulations.
  // =========================================================

  // UX_GOAL_PROCESS_V1
  Map<String, dynamic>? _appliedGoal;
  bool _goalBusy = false;
  bool _goalStatusUnavailable = false;

  Future<void> _readGoalStatus() async {
    try {
      final saved = await StudentLocalStorage.readGoal();
      if (mounted) {
        setState(() {
          _appliedGoal = saved;
          _goalStatusUnavailable = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _appliedGoal = null;
          _goalStatusUnavailable = true;
        });
      }
    }
  }

  Future<bool> _checkGoalSession() async {
    if (await AuthService.hasValidSession()) return true;
    if (!mounted) return false;
    final login = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign in required'),
        content: const Text(
          'Your login session is unavailable. Sign in again to save or change your study goal. No goal has been changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );
    if (login == true && mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
    }
    return false;
  }

  double? _goalHours(dynamic value) {
    final n = double.tryParse(value?.toString() ?? '');
    return n != null && n.isFinite && n >= 0 ? n : null;
  }

  String _goalDuration(double? hours) {
    if (hours == null) return 'Not available';
    final min = (hours * 60).round();
    return '${min ~/ 60}h ${min % 60}m';
  }

  Future<bool> _showGoalPreview(
    Map<String, dynamic> goal, {
    bool review = false,
  }) async {
    final owner = await StudentLocalStorage.scopedKey('goal_preview_owner');
    final before = StudyTimetableService.recommendationRows(
      await StudyTimetableService.recommendationPreview(
        review ? null : _appliedGoal,
      ),
    );
    final response = await StudyTimetableService.recommendationPreview(goal);
    final after = StudyTimetableService.recommendationRows(response);
    final rawAnalysis = response['GoalAnalysis'];
    if (rawAnalysis is! Map || rawAnalysis['TargetAchievable'] != true) {
      throw StateError(
        'The server could not confirm that the goal is achievable.',
      );
    }
    final analysis = Map<String, dynamic>.from(rawAnalysis);
    final adjustments = <String, Map>{};
    if (analysis['CourseAdjustments'] is List) {
      for (final a
          in (analysis['CourseAdjustments'] as List).whereType<Map>()) {
        adjustments[a['StudentCourseID'].toString()] = a;
      }
    }
    final previous = {
      for (final row in before) row['StudentCourseID'].toString(): row,
    };
    final selected = after
        .where((r) => adjustments.containsKey(r['StudentCourseID'].toString()))
        .toList();
    if (selected.isEmpty || !selected.any((r) => r['Status'] == 'Ready')) {
      throw StateError(
        'Complete academic information for at least one selected course before applying a goal.',
      );
    }
    if (owner != await StudentLocalStorage.scopedKey('goal_preview_owner')) {
      throw StateError(
        'The signed-in account changed. Open the calculator again.',
      );
    }
    final ready = selected.where((r) => r['Status'] == 'Ready');
    final totalExtra = ready.fold<double>(
      0,
      (sum, row) => sum + (_goalHours(row['GoalAdditionalHours']) ?? 0),
    );
    final required = double.tryParse(analysis['RequiredGPA'].toString());
    if (!mounted) return false;
    // UX_GOAL_SHEET_V1
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (pageContext) {
        final theme = Theme.of(pageContext);
        final colors = theme.colorScheme;
        String number(dynamic value) =>
            double.tryParse(value.toString())?.toStringAsFixed(2) ?? '--';
        Widget metric(String label, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
        Widget panel(Widget child) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: child,
        );
        // UX_GOAL_NO_CHANGE_UI_V2
        double? currentHours(Map<String, dynamic> row) => _goalHours(
          previous[row['StudentCourseID'].toString()]?['SuggestedStudyHours'],
        );
        double? updatedHours(Map<String, dynamic> row) =>
            _goalHours(row['SuggestedStudyHours']);
        bool sameHours(Map<String, dynamic> row) {
          final a = currentHours(row);
          final b = updatedHours(row);
          return a != null && b != null && (a - b).abs() < 0.000001;
        }

        final unchanged =
            before.isNotEmpty &&
            after.isNotEmpty &&
            before.length == after.length &&
            after.every(
              (row) =>
                  row['Status'] == 'Ready' &&
                  previous[row['StudentCourseID'].toString()]?['Status'] ==
                      'Ready' &&
                  sameHours(row),
            );
        return FractionallySizedBox(
          heightFactor: 0.88,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          review ? 'Applied Study Goal' : 'Review Study Goal',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(pageContext, false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      panel(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: metric(
                                    'Target CGPA',
                                    number(analysis['TargetCGPA']),
                                  ),
                                ),
                                Expanded(
                                  child: metric(
                                    'Projected CGPA',
                                    number(analysis['ProjectedCGPA']),
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 24),
                            Text(
                              'Required semester GPA: ${required == null ? 'Not available' : required.clamp(0.0, 4.0).toStringAsFixed(2)}',
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'Weekly Study Targets',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final row in selected)
                        panel(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      row['CourseName']?.toString() ?? 'Course',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${row['RiskLevel'] ?? 'Unassessed'} Risk',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (row['Status'] == 'Ready') ...[
                                if (sameHours(row)) ...[
                                  metric(
                                    'Weekly study target',
                                    _goalDuration(updatedHours(row)),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle_outline,
                                        size: 18,
                                        color: colors.primary,
                                      ),
                                      const SizedBox(width: 7),
                                      const Expanded(
                                        child: Text(
                                          'No change to weekly study time',
                                        ),
                                      ),
                                    ],
                                  ),
                                ] else ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: metric(
                                          review ? 'Original' : 'Current',
                                          _goalDuration(currentHours(row)),
                                        ),
                                      ),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 18,
                                        color: colors.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: metric(
                                          review ? 'Applied' : 'After applying',
                                          _goalDuration(updatedHours(row)),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Text(
                                  'Goal adjustment: +${_goalDuration(_goalHours(row['GoalAdditionalHours']))}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                ExpansionTile(
                                  tilePadding: EdgeInsets.zero,
                                  childrenPadding: EdgeInsets.zero,
                                  title: const Text(
                                    'Calculation details',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Base study time: ${_goalDuration(_goalHours(row['RecommendedHours']))}',
                                          ),
                                          Text(
                                            'Missed session recovery: ${_goalDuration(_goalHours(row['AdditionalRecoveryHours']))}',
                                          ),
                                          Text(
                                            'CGPA goal adjustment: +${_goalDuration(_goalHours(row['GoalAdditionalHours']))}',
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            adjustments[row['StudentCourseID']
                                                        .toString()]?['Reason']
                                                    ?.toString() ??
                                                'Review your study recommendations.',
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ] else
                                const Text(
                                  'Academic data incomplete. No adjusted weekly target is available.',
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text('Goal-based extra time per week'),
                          ),
                          Text(
                            _goalDuration(totalExtra),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        unchanged
                            ? 'Weekly study times remain unchanged. Your CGPA goal can still be saved for future plans.'
                            : 'Existing sessions remain unchanged. New plans use these targets.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(pageContext, !review),
                        icon: const Icon(Icons.check),
                        label: Text(
                          review
                              ? 'Done'
                              : (unchanged
                                    ? 'Save CGPA Goal'
                                    : 'Confirm & Apply Target'),
                        ),
                      ),
                      if (!review)
                        TextButton(
                          onPressed: () => Navigator.pop(pageContext, false),
                          child: const Text('Cancel'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (confirmed != true || review) return false;
    if (owner != await StudentLocalStorage.scopedKey('goal_preview_owner')) {
      throw StateError('The signed-in account changed. Goal not saved.');
    }
    return true;
  }

  // UX_GOAL_PROGRESS_NAV_V1
  Future<void> _openAppliedStudyProgress() async {
    if (_goalBusy || _appliedGoal == null || !mounted) return;
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const StudyProgressPage()),
    );
    if (!mounted) return;
    await _readGoalStatus();
  }

  Future<void> _reviewAppliedGoal() async {
    final goal = _appliedGoal;
    if (goal == null || _goalBusy) return;
    setState(() => _goalBusy = true);
    try {
      if (!await _checkGoalSession()) return;
      await _showGoalPreview(goal, review: true);
    } catch (e) {
      if (mounted) {
        AppPopup.of(context).showSnackBar(
          SnackBar(content: Text('Unable to load goal details: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _goalBusy = false);
    }
  }

  // UX_GOAL_CLEAN_UI_V1

  // UX_GOAL_DIRTY_STATE_V1

  // UX_GOAL_DISABLE_UNACHIEVABLE_V1
  bool get _canApplyStudyGoal {
    final target = targetCgpa;
    final required = requiredGpa;

    return validCourses &&
        validHistory &&
        target != null &&
        target.isFinite &&
        target >= 0 &&
        target <= 4.0 &&
        required != null &&
        required.isFinite &&
        required <= 4.0 &&
        courses.isNotEmpty &&
        courses.every((c) => c.studentCourseId != null);
  }

  bool get _goalHasChanges {
    final goal = _appliedGoal;
    if (goal == null) return true;

    final savedTarget = double.tryParse(goal['target_cgpa'].toString());

    if (targetCgpa == null || savedTarget == null) {
      return true;
    }

    if ((targetCgpa! - savedTarget).abs() > 0.000001) {
      return true;
    }

    if (previousCgpa != goal['previous_cgpa'] ||
        previousCredits != goal['previous_credits']) {
      return true;
    }

    final savedGrades = goal['predicted_grades'];
    if (savedGrades is! Map || savedGrades.length != courses.length) {
      return true;
    }

    for (final course in courses) {
      if (savedGrades[course.studentCourseId.toString()] !=
          gradePoints[course.grade]) {
        return true;
      }
    }

    return false;
  }

  Widget _appliedGoalCard() {
    final goal = _appliedGoal;
    if (goal == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    final target = double.tryParse(goal['target_cgpa'].toString());

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  color: colors.primary,
                  size: 21,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _goalHasChanges ? 'Unsaved Changes' : 'Study Goal Applied',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Target CGPA',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
            Text(
              target?.toStringAsFixed(2) ?? '--',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _goalHasChanges
                  ? 'Apply your changes to update your study plan.'
                  : 'Your goal will be used in future study plans.',
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> applyTargetToStudyPlan() async {
    if (_goalBusy) return;
    if (!validCourses || !validHistory || targetCgpa == null) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please complete the GPA and CGPA inputs.'),
        ),
      );
      return;
    }

    if (targetCgpa! < 0 || targetCgpa! > 4) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(content: Text('Target CGPA must be between 0 and 4.')),
      );
      return;
    }

    if (courses.any((c) => c.studentCourseId == null)) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Remove manual simulation courses before applying '
            'a target. They can still be used in the calculator.',
          ),
        ),
      );
      return;
    }

    if (courses.isEmpty) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one enrolled course.')),
      );
      return;
    }

    if (requiredGpa == null || requiredGpa! > 4.0) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This target is not achievable with the '
            'current calculation.',
          ),
        ),
      );
      return;
    }

    final predictedGrades = <String, double>{};

    for (final course in courses) {
      predictedGrades[course.studentCourseId!.toString()] =
          gradePoints[course.grade]!;
    }

    final goal = <String, dynamic>{
      'previous_cgpa': previousCgpa,
      'previous_credits': previousCredits,
      'target_cgpa': targetCgpa,
      'predicted_grades': predictedGrades,
    };

    setState(() => _goalBusy = true);
    try {
      if (!await _checkGoalSession()) return;
      await _readGoalStatus();
      if (_goalStatusUnavailable) {
        throw StateError('Unable to read the existing goal. Please try again.');
      }
      final owner = await StudentLocalStorage.scopedKey('goal_preview_owner');
      if (!await _showGoalPreview(goal)) return;
      if (!mounted) return;
      if (!await _checkGoalSession()) return;
      if (owner != await StudentLocalStorage.scopedKey('goal_preview_owner')) {
        throw StateError('The signed-in account changed. Goal not saved.');
      }
      final saved = await StudentLocalStorage.saveGoal(goal);
      if (!saved) throw StateError('Goal could not be saved.');
      final verified = await StudentLocalStorage.readGoal();
      if (verified == null || !StudentLocalStorage.sameValue(verified, goal)) {
        throw StateError('Saved goal could not be verified.');
      }
      FastApiCache.clear();
      if (!mounted) return;
      setState(() {
        _appliedGoal = verified;
        _goalStatusUnavailable = false;
      });
      // UX_GOAL_SUCCESS_ARROW_V1
      AppPopup.show(
        context,
        type: AppPopupType.success,
        message: 'Target applied successfully.',
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: 'View Study Progress →',
          onPressed: _openAppliedStudyProgress,
        ),
      );
    } catch (error) {
      await _readGoalStatus();
      if (mounted) {
        AppPopup.of(context).showSnackBar(
          SnackBar(content: Text('Unable to apply study goal: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _goalBusy = false);
    }
  }

  Future<void> clearAppliedStudyGoal() async {
    if (_goalBusy) return;
    setState(() => _goalBusy = true);
    try {
      if (!await _checkGoalSession()) return;
      await StudentLocalStorage.clearGoal();
      if (await StudentLocalStorage.readGoal() != null) {
        throw StateError('Unable to verify goal removal.');
      }
      FastApiCache.clear();
      if (!mounted) return;
      setState(() {
        _appliedGoal = null;
        _goalStatusUnavailable = false;
      });
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Study goal removed. Original targets restored for future plans.',
          ),
        ),
      );
    } catch (error) {
      await _readGoalStatus();
      if (mounted) {
        AppPopup.of(context).showSnackBar(
          SnackBar(content: Text('Unable to remove study goal: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _goalBusy = false);
    }
  }

  // --------------------------------
  // INSTRUCTION POP-UP
  // --------------------------------

  Future<void> _showGuideOnFirstVisit() async {
    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    if (prefs.getBool(_guideKey) == true) return;

    await _showInstructionDialog();

    if (!mounted) return;

    await prefs.setBool(_guideKey, true);
  }

  Future<void> _showInstructionDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.help_outline, color: primary),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'How to Use GPA & CGPA',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: const SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '1. Add Your Courses',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 5),
                Text('Enter course names and credit hours.'),
                SizedBox(height: 15),
                Text(
                  '2. Select Expected Grades',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 5),
                Text('Choose a predicted grade for each course.'),
                SizedBox(height: 15),
                Text(
                  '3. Calculate GPA & CGPA',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 5),
                Text(
                  'Enter your previous CGPA and completed '
                  'credits to calculate your projected CGPA.',
                ),
                SizedBox(height: 15),
                Text(
                  '4. Set Your Target CGPA',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 5),
                Text(
                  'Enter your target to view the required '
                  'GPA and recommendations.',
                ),
                SizedBox(height: 15),
                Text(
                  '5. Try What-if Simulation',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 5),
                Text(
                  'Change grades or add and remove courses '
                  'to compare academic outcomes.',
                ),
                SizedBox(height: 15),
                Text(
                  'Your simulation is saved automatically '
                  'to your account.',
                  style: TextStyle(color: primary, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }

  // --------------------------------
  // GPA CALCULATIONS
  // --------------------------------

  double? parseNumber(String value) {
    final number = double.tryParse(value.trim());

    if (number == null || !number.isFinite) return null;

    return number;
  }

  bool get validCourses {
    if (courses.isEmpty) return false;

    for (final course in courses) {
      final credit = parseNumber(course.credits.text);

      if (credit == null || credit <= 0) return false;
    }

    return true;
  }

  double get totalCredits {
    double total = 0;

    for (final course in courses) {
      total += parseNumber(course.credits.text) ?? 0;
    }

    return total;
  }

  double get totalQualityPoints {
    double total = 0;

    for (final course in courses) {
      final credit = parseNumber(course.credits.text) ?? 0;
      final point = gradePoints[course.grade] ?? 0;

      total += credit * point;
    }

    return total;
  }

  double? get semesterGpa {
    if (!validCourses || totalCredits <= 0) return null;

    return totalQualityPoints / totalCredits;
  }

  double? get previousCgpa => parseNumber(previousCgpaController.text);

  double? get previousCredits => parseNumber(previousCreditsController.text);

  double? get targetCgpa => parseNumber(targetCgpaController.text);

  // UX_FIRST_SEMESTER_PROGRESS_V1
  bool get _firstSemester => previousCgpa == 0 && previousCredits == 0;

  Widget _firstSemesterChoice() {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      checkboxShape: const CircleBorder(),
      activeColor: Theme.of(context).colorScheme.primary,
      dense: true,
      title: const Text(
        'This is my first semester',
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      value: _firstSemester,
      onChanged: (value) {
        FocusScope.of(context).unfocus();
        previousCgpaController.text = value == true ? '0' : '';
        previousCreditsController.text = value == true ? '0' : '';
        _onChanged();
      },
    );
  }

  // UX_FIRST_SEMESTER_CIRCLE_UI_V1
  Widget _firstSemesterSummary() {
    final colors = Theme.of(context).colorScheme;
    Widget detail(String label, String value) {
      return Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: colors.onPrimaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your first semester GPA will also be your CGPA.',
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onPrimaryContainer,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        detail('Previous CGPA', 'N/A'),
        const SizedBox(height: 12),
        detail('Previously Completed Credits', '0'),
      ],
    );
  }

  bool get validHistory {
    final cgpa = previousCgpa;
    final credits = previousCredits;

    return cgpa != null &&
        cgpa >= 0 &&
        cgpa <= 4 &&
        credits != null &&
        credits >= 0 &&
        (credits > 0 || cgpa == 0);
  }

  double? get projectedCgpa {
    if (!validCourses || !validHistory) return null;

    final combined = previousCredits! + totalCredits;

    if (combined <= 0) return null;

    return ((previousCgpa! * previousCredits!) + totalQualityPoints) / combined;
  }

  double? get maximumCgpa {
    if (!validCourses || !validHistory) return null;

    final combined = previousCredits! + totalCredits;

    if (combined <= 0) return null;

    return ((previousCgpa! * previousCredits!) + (4.0 * totalCredits)) /
        combined;
  }

  double? get requiredGpa {
    final target = targetCgpa;

    if (!validCourses ||
        !validHistory ||
        target == null ||
        target < 0 ||
        target > 4 ||
        totalCredits <= 0) {
      return null;
    }

    return (target * (previousCredits! + totalCredits) -
            previousCgpa! * previousCredits!) /
        totalCredits;
  }

  void addEnrolledCourse() {
    final id = selectedEnrollmentId;
    if (id == null) return;

    if (courses.any((c) => c.studentCourseId == id)) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text('This course is already in the calculator.'),
        ),
      );
      return;
    }

    Map<String, dynamic>? enrollment;

    for (final row in myEnrolledCourses) {
      if (int.tryParse(row['StudentCourseID'].toString()) == id) {
        enrollment = row;
        break;
      }
    }

    if (enrollment == null) return;

    final rawCourse = enrollment['Course'];
    if (rawCourse is! Map) return;

    final course = Map<String, dynamic>.from(rawCourse);

    setState(() {
      courses.add(
        _GradeCourse(
          studentCourseId: id,
          courseName:
              course['CourseName']?.toString() ??
              course['CourseCode']?.toString() ??
              'Course',
          creditHours: course['CreditHours']?.toString() ?? '3',
          grade: 'B',
        ),
      );
    });

    _saveNow();
  }

  Widget myCoursesPicker() {
    return panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add from My Courses',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Select an enrolled course to include it '
            'in your What-If calculation.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          if (enrollmentLoadError != null)
            Text(
              'Unable to load My Courses: $enrollmentLoadError',
              style: const TextStyle(color: Colors.red),
            )
          else if (myEnrolledCourses.isEmpty)
            const Text('No enrolled courses available.')
          else ...[
            DropdownButtonFormField<int>(
              key: ValueKey(selectedEnrollmentId),
              initialValue: selectedEnrollmentId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select My Course',
                border: OutlineInputBorder(),
              ),
              items: myEnrolledCourses.map((enrollment) {
                final raw = enrollment['Course'];
                final course = raw is Map
                    ? Map<String, dynamic>.from(raw)
                    : <String, dynamic>{};

                final id = int.parse(enrollment['StudentCourseID'].toString());

                return DropdownMenuItem<int>(
                  value: id,
                  child: Text(
                    '${course['CourseCode'] ?? ''} - '
                    '${course['CourseName'] ?? 'Course'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  selectedEnrollmentId = value;
                });
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: selectedEnrollmentId == null
                    ? null
                    : addEnrolledCourse,
                icon: const Icon(Icons.add),
                label: const Text('Add to Calculator'),
              ),
            ),
          ],
        ],
      ),
    );
  }
  // --------------------------------
  // COURSE MANAGEMENT
  // --------------------------------

  void addCourse() {
    setState(() {
      courses.add(_GradeCourse(courseName: 'Course ${courses.length + 1}'));
    });

    _saveNow();
  }

  void removeCourse(int index) {
    if (index < 0 || index >= courses.length) return;

    final removed = courses[index];

    setState(() {
      courses.removeAt(index);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.dispose();
    });

    _saveNow();
  }

  // --------------------------------
  // UI COMPONENTS
  // --------------------------------

  Widget sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: dark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget panel({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: child,
    );
  }

  Widget resultCard(String title, String value, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, color: primary, size: 26),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Color(0xFF526078)),
          ),
          const SizedBox(height: 7),
          Text(
            value,
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget courseCard(int index) {
    final course = courses[index];

    return Padding(
      key: ObjectKey(course),
      padding: const EdgeInsets.only(bottom: 12),
      child: panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Course ${index + 1}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: dark,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove Course',
                  onPressed: () => removeCourse(index),
                  icon: const Icon(Icons.delete_outline),
                  color: Colors.red,
                ),
              ],
            ),
            const SizedBox(height: 8),

            TextField(
              controller: course.name,
              readOnly: course.linkedToEnrollment,
              decoration: const InputDecoration(
                labelText: 'Course Name',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _onChanged(),
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: course.credits,
                    readOnly: course.linkedToEnrollment,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Credits',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _onChanged(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(course),
                    initialValue: course.grade,
                    decoration: const InputDecoration(
                      labelText: 'Grade',
                      border: OutlineInputBorder(),
                    ),
                    items: gradePoints.keys.map((grade) {
                      return DropdownMenuItem(value: grade, child: Text(grade));
                    }).toList(),
                    onChanged: (value) {
                      if (value == null) return;

                      setState(() {
                        course.grade = value;
                      });

                      _saveNow();
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Grade Point: '
                '${gradePoints[course.grade]!.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------
  // TARGET CGPA RESULT
  // --------------------------------

  // UX_ACHIEVABLE_TARGET_HINT_V1
  double? get _safeMaximumTarget {
    final maximum = maximumCgpa;
    if (maximum == null || !maximum.isFinite) {
      return null;
    }

    var cents = (maximum * 100).floor();

    while (cents >= 0) {
      final candidate = cents / 100.0;
      final needed =
          (candidate * (previousCredits! + totalCredits) -
              previousCgpa! * previousCredits!) /
          totalCredits;

      if (needed <= 4.0 && candidate <= 4.0) {
        return candidate;
      }

      cents--;
    }

    return null;
  }

  Widget _achievableTargetHint() {
    final maximum = _safeMaximumTarget;
    final needed = requiredGpa;

    if (maximum == null || needed == null || needed <= 4.0) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;
    final value = maximum.toStringAsFixed(2);

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: colors.primary, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Adjust Your Target',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Enter an achievable CGPA target of '
              '$value or below to continue.',
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _goalBusy
                    ? null
                    : () {
                        FocusScope.of(context).unfocus();
                        targetCgpaController.text = value;
                        _onChanged();
                      },
                child: Text('Use Maximum Target ($value)'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // UX_SIMPLE_CGPA_TEXT_V1
  Widget targetResult() {
    final needed = requiredGpa;
    final target = targetCgpa;
    final projected = projectedCgpa;
    final maximum = maximumCgpa;

    Color color;
    IconData icon;
    String heading;
    String advice;

    if (needed == null) {
      color = Colors.orange;
      icon = Icons.info_outline;
      heading = 'Check Your Input';
      advice =
          'Enter a valid CGPA between 0.00 and 4.00. Check your previous CGPA and course credits.';
    } else if (needed > 4.0 + 0.000001) {
      color = Colors.red;
      icon = Icons.warning_amber_rounded;
      heading = 'Target Not Achievable';
      advice =
          'Your target is too high for this semester. Even with all A grades, you cannot reach this target. Choose a lower CGPA target to continue.';
    } else if (needed <= 0) {
      color = Colors.green;
      icon = Icons.check_circle_outline;
      heading = 'Target Already Secured';
      advice =
          'Based on your previous results, your target is already secured. Keep up your study progress.';
    } else if (needed >= 3.5) {
      color = Colors.orange;
      icon = Icons.trending_up;
      heading = 'Required GPA: ${needed.toStringAsFixed(2)}';
      advice =
          'You can reach this target, but you need strong grades. Spend more time on subjects that need improvement.';
    } else {
      color = Colors.green;
      icon = Icons.check_circle_outline;
      heading = 'Required GPA: ${needed.toStringAsFixed(2)}';
      advice =
          'You can reach this target. Try different grades to see how they affect your CGPA.';
    }

    final achieved =
        needed != null &&
        projected != null &&
        target != null &&
        projected + 0.000001 >= target;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 27),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  heading,
                  style: TextStyle(
                    color: color,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(advice, style: const TextStyle(height: 1.5, fontSize: 14)),
          if (maximum != null) ...[
            const SizedBox(height: 14),
            Text(
              'Highest possible CGPA: '
              '${maximum.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
          if (projected != null && needed != null) ...[
            const SizedBox(height: 10),
            Text(
              'Projected CGPA: '
              '${projected.toStringAsFixed(2)}',
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  achieved ? Icons.check_circle : Icons.info_outline,
                  color: achieved ? Colors.green : Colors.orange,
                  size: 19,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    achieved
                        ? 'Your selected grades meet your target.'
                        : 'Your selected grades are below your target.',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: achieved
                          ? Colors.green.shade700
                          : Colors.orange.shade800,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // --------------------------------
  // CLEANUP
  // --------------------------------

  @override
  void dispose() {
    // Capture the latest values before controllers are disposed.
    if (!_loading) {
      _saveNow();
    }

    _saveTimer?.cancel();

    for (final course in courses) {
      course.dispose();
    }

    previousCgpaController.dispose();
    previousCreditsController.dispose();
    targetCgpaController.dispose();

    super.dispose();
  }

  // --------------------------------
  // MAIN PAGE
  // --------------------------------

  @override
  Widget build(BuildContext context) {
    final gpa = semesterGpa;
    final cgpa = projectedCgpa;

    return Scaffold(
      backgroundColor: background,
      body: UniReportPageBody(title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'GPA & CGPA What-if',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: 20),
          ),
        ), allowBack: true, headerActions: [
          IconButton(
            tooltip: 'How to use',
            onPressed: _showInstructionDialog,
            icon: Icon(Icons.help_outline_rounded, size: 22,
                color: Theme.of(context).colorScheme.primary),
          ),
        ], child: _loading
          ? const UniReportSkeleton()
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              children: [
                const Text(
                  'Academic Performance Planner',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                    color: dark,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Calculate GPA, simulate grades and '
                  'plan your target CGPA.',
                  style: TextStyle(color: Color(0xFF65738B)),
                ),

                if (_saveFailed) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Unable to sync academic data. '
                    'Please try again.',
                    style: TextStyle(color: Colors.red),
                  ),
                ],

                sectionTitle(
                  'Current Semester Courses',
                  Icons.menu_book_outlined,
                ),

                myCoursesPicker(),
                const SizedBox(height: 14),

                for (int i = 0; i < courses.length; i++) courseCard(i),

                OutlinedButton.icon(
                  onPressed: addCourse,
                  icon: const Icon(Icons.add),
                  label: const Text('Add Simulation Course'),
                ),

                const SizedBox(height: 8),

                if (!validCourses)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'Please enter valid positive credit '
                      'hours for every course.',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),

                sectionTitle('Semester GPA', Icons.school_outlined),

                Row(
                  children: [
                    Expanded(
                      child: resultCard(
                        'Semester GPA',
                        gpa?.toStringAsFixed(2) ?? '--',
                        Icons.school,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: resultCard(
                        'Total Credits',
                        validCourses ? totalCredits.toStringAsFixed(1) : '--',
                        Icons.menu_book,
                      ),
                    ),
                  ],
                ),

                sectionTitle('CGPA Projection', Icons.trending_up),

                panel(
                  child: Column(
                    children: [
                      _firstSemesterChoice(),
                      if (!_firstSemester) ...[
                        TextField(
                          controller: previousCgpaController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Previous CGPA',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => _onChanged(),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: previousCreditsController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Previously Completed Credits',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => _onChanged(),
                        ),
                      ] else
                        _firstSemesterSummary(),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                resultCard(
                  'Projected CGPA',
                  cgpa?.toStringAsFixed(2) ?? '--',
                  Icons.analytics_outlined,
                ),

                sectionTitle('Target CGPA Planning', Icons.flag_outlined),

                panel(
                  child: TextField(
                    controller: targetCgpaController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Target CGPA',
                      hintText: 'e.g. 3.50',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _onChanged(),
                  ),
                ),

                const SizedBox(height: 12),

                targetResult(),
                if (_appliedGoal != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _goalBusy ? null : _reviewAppliedGoal,
                      icon: const Icon(Icons.calculate_outlined, size: 18),
                      label: const Text('View Goal Calculation'),
                    ),
                  ),
                _achievableTargetHint(),
                if (_appliedGoal != null) ...[
                  const SizedBox(height: 10),
                  _appliedGoalCard(),
                ],

                const SizedBox(height: 12),

                FilledButton.icon(
                  onPressed: (_goalBusy || !_canApplyStudyGoal)
                      ? null
                      : (_goalHasChanges
                            ? applyTargetToStudyPlan
                            : _openAppliedStudyProgress),
                  icon: Icon(
                    _appliedGoal == null
                        ? Icons.flag_outlined
                        : Icons.arrow_forward_rounded,
                  ),
                  label: Text(
                    _goalBusy
                        ? 'Processing...'
                        : (_appliedGoal == null
                              ? 'Preview & Apply Target'
                              : (_goalHasChanges
                                    ? 'Preview & Update Target'
                                    : 'View Study Progress')),
                  ),
                ),
                if (_appliedGoal != null)
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton(
                        onPressed: _goalBusy ? null : clearAppliedStudyGoal,
                        child: const Text('Reset Target'),
                      ),
                    ],
                  ),

                const SizedBox(height: 22),

                const Text(
                  'Note: These are simulations using the '
                  'configured 4.00 grade-point scale. '
                  'Results are not official academic records. '
                  'The scale and credit treatment must be '
                  'verified against the university policy.',
                  style: TextStyle(
                    color: Color(0xFF65738B),
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),

                const SizedBox(height: 35),
              ],
            )),
    );
  }
}
