

import '../../widgets/uni_page_guide.dart';


import '../../theme/report_ui.dart';
import '../planner/study_progress_page.dart';
import '../../widgets/app_popup.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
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
  BuildContext get _spotlightContext => context;

  static const background = Color(0xFFF5F7FB);
  static const dark = Color(0xFF17233D);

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
        enrollmentLoadError = null;
        _syncLinkedSimulationCourses();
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
    final analysis = _validatedGoalPreview(
      goal,
      Map<String, dynamic>.from(rawAnalysis),
      review: review,
    );
    final firstGoalSemester =
        _sameGoalNumber(goal['previous_credits'], 0) &&
        _sameGoalNumber(goal['previous_cgpa'], 0);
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
    if (selected.isEmpty) {
      throw StateError('No selected courses were returned for this goal.');
    }
    final pendingStudyData = selected.any((r) => r['Status'] != 'Ready');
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
        final isDark = theme.brightness == Brightness.dark;
        final blue = colors.primary;
        final green = isDark
            ? const Color(0xFF91DDB0)
            : const Color(0xFF187743);
        final amber = isDark
            ? const Color(0xFFFFCA80)
            : const Color(0xFF96580D);
        final red = isDark ? const Color(0xFFFFA6AA) : const Color(0xFFB83232);

        Color riskColour(String risk) {
          switch (risk.trim().toLowerCase()) {
            case 'high':
              return red;
            case 'medium':
              return amber;
            case 'low':
              return green;
            default:
              return colors.onSurfaceVariant;
          }
        }

        Widget metric(
          String label,
          String value, {
          required Color accent,
          bool hero = false,
        }) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: hero ? const Color(0xFFE1E9FF) : colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
                height: 1.15,
              ),
            ),
          ],
        );

        Widget panel(Widget child) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
          child: child,
        );

        Widget timeTile(String label, String value, Color accent) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(12),
          ),
          child: metric(label, value, accent: accent),
        );

        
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
          heightFactor: 0.86,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 6, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          review ? 'Saved Study Goal' : 'Review New Study Goal',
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
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: const Color(0xFF284DB7),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.track_changes_rounded,
                                  color: Color(0xFFE1E9FF),
                                  size: 19,
                                ),
                                SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'YOUR STUDY GOAL',
                                    style: TextStyle(
                                      color: Color(0xFFE1E9FF),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11,
                                      letterSpacing: 0.7,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: metric(
                                    'Target CGPA',
                                    number(analysis['TargetCGPA']),
                                    accent: Colors.white,
                                    hero: true,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: metric(
                                    firstGoalSemester
                                        ? 'Estimated GPA'
                                        : 'Estimated CGPA',
                                    number(analysis['ProjectedCGPA']),
                                    accent: Colors.white,
                                    hero: true,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x22FFFFFF),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.school_outlined,
                                    color: Color(0xFFE1E9FF),
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'GPA you need',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    required == null
                                        ? 'Not available'
                                        : required
                                              .clamp(0.0, 4.0)
                                              .toStringAsFixed(2),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(Icons.schedule_rounded, color: blue, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Weekly Study Targets',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '${selected.length} courses',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (final row in selected)
                        Builder(
                          builder: (context) {
                            final risk =
                                row['RiskLevel']?.toString() ?? 'Unassessed';
                            final riskAccent = riskColour(risk);
                            final oldHours = currentHours(row);
                            final newHours = updatedHours(row);
                            final changeAccent =
                                oldHours == null || newHours == null
                                ? blue
                                : newHours > oldHours
                                ? amber
                                : green;
                            final extra = _goalHours(
                              row['GoalAdditionalHours'],
                            );
                            return panel(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: riskAccent.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.menu_book_outlined,
                                          color: riskAccent,
                                          size: 19,
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              row['CourseName']?.toString() ??
                                                  'Course',
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 4),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: riskAccent.withValues(
                                                  alpha: 0.10,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                '$risk Risk',
                                                style: theme
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: riskAccent,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  if (row['Status'] == 'Ready') ...[
                                    if (sameHours(row)) ...[
                                      timeTile(
                                        'Weekly study target',
                                        _goalDuration(newHours),
                                        green,
                                      ),
                                      const SizedBox(height: 7),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.check_circle_outline,
                                            size: 17,
                                            color: green,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'No change to weekly study time',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(color: green),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ] else
                                      Row(
                                        children: [
                                          Expanded(
                                            child: timeTile(
                                              review ? 'Original' : 'Current',
                                              _goalDuration(oldHours),
                                              blue,
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                            ),
                                            child: Icon(
                                              Icons.arrow_forward_rounded,
                                              size: 18,
                                              color: colors.onSurfaceVariant,
                                            ),
                                          ),
                                          Expanded(
                                            child: timeTile(
                                              review ? 'Applied' : 'New target',
                                              _goalDuration(newHours),
                                              changeAccent,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (oldHours != null &&
                                        newHours != null &&
                                        !sameHours(row))
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          'Change from ${review ? 'original' : 'current'}: ${newHours >= oldHours ? '+' : '-'}${_goalDuration((newHours - oldHours).abs())}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: changeAccent,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.add_circle_outline,
                                          color: blue,
                                          size: 17,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Goal-based extra time',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          extra == null
                                              ? 'Not available'
                                              : '+${_goalDuration(extra)}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: blue,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    ExpansionTile(
                                      tilePadding: EdgeInsets.zero,
                                      childrenPadding: const EdgeInsets.only(
                                        bottom: 5,
                                      ),
                                      shape: const Border(),
                                      collapsedShape: const Border(),
                                      dense: true,
                                      visualDensity: VisualDensity.compact,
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
                                                'CGPA goal adjustment: ${extra == null ? 'Not available' : '+${_goalDuration(extra)}'}',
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
                                    Text(
                                      'Academic data incomplete. No adjusted weekly target is available.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: blue.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.more_time_rounded,
                              color: blue,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Goal-based extra time (total)',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              ready.isEmpty
                                  ? 'Pending'
                                  : _goalDuration(totalExtra),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: blue,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),

                      if (pendingStudyData)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Study hours for some courses are not available yet. Your goal can still be saved.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: amber,
                            ),
                          ),
                        ),
                      Text(
                        unchanged
                            ? 'Weekly study times remain unchanged. Your CGPA goal can still be saved for future plans.'
                            : 'Existing sessions remain unchanged. New plans use these targets.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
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
                          style: TextButton.styleFrom(
                            foregroundColor: colors.error,
                          ),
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
        _linkedInputsCurrent;
  }

  
  double? _goalNumber(dynamic value) => parseNumber(value?.toString() ?? '');

  bool _sameGoalNumber(dynamic a, dynamic b, {double tolerance = 0.000001}) {
    final x = _goalNumber(a);
    final y = _goalNumber(b);
    return x != null && y != null && (x - y).abs() <= tolerance;
  }

  Map<String, dynamic>? _enrolmentFor(int? id) {
    if (id == null) {
      return null;
    }
    for (final row in myEnrolledCourses) {
      if (int.tryParse(row['StudentCourseID'].toString()) == id) {
        return row;
      }
    }
    return null;
  }

  double? _currentEnrolmentCredits(Map<String, dynamic> row) {
    final raw = row['Course'];
    final credit = _goalNumber(
      row['CreditHoursOverride'] ?? (raw is Map ? raw['CreditHours'] : null),
    );
    return credit != null && credit > 0 ? credit : null;
  }

  
  bool _checkingGoalCourses = false;

  String? _cgpaInputError(TextEditingController controller) {
    if (controller.text.trim().isEmpty) {
      return null;
    }
    final value = parseNumber(controller.text);
    if (value == null) {
      return 'Enter a valid number';
    }
    if (value < 0 || value > 4) {
      return 'Use 0.00–4.00';
    }
    return null;
  }

  String? get _previousCreditsError {
    if (previousCreditsController.text.trim().isEmpty) {
      return null;
    }
    final value = previousCredits;
    if (value == null || value < 0) {
      return 'Enter valid credits';
    }
    if (value == 0 && previousCgpa != null && previousCgpa != 0) {
      return 'Credits must be above 0';
    }
    return null;
  }

  String? get _goalCourseIssue {
    if (enrollmentLoadError != null) {
      return 'My Courses could not be loaded. Refresh the course list and try again.';
    }
    final ids = <int>{};
    for (var i = 0; i < courses.length; i++) {
      final course = courses[i];
      final id = course.studentCourseId;
      final name = course.linkedToEnrollment
          ? _gpaDisplayName(course)
          : course.name.text.trim();
      final label = name.isEmpty || name == 'Enrolled course'
          ? 'Course ${i + 1}'
          : name;
      if (id == null) {
        return '$label is a simulation-only course. Link it to My Courses or remove it from this simulation.';
      }
      final row = _enrolmentFor(id);
      if (row == null) {
        return '$label is no longer linked to My Courses. Choose its current enrolment.';
      }
      if (!ids.add(id)) {
        return '$label is included twice. Remove the duplicate simulation entry.';
      }
      final credits = _currentEnrolmentCredits(row);
      if (credits == null) {
        return '$label has missing or invalid credit hours. Update its credits in Course Selection.';
      }
      if (!_sameGoalNumber(course.credits.text, credits)) {
        return '$label has different credit hours in My Courses. Refresh to use the current credits.';
      }
    }
    return null;
  }

  bool get _linkedInputsCurrent => _goalCourseIssue == null;

  String? get _goalInputIssue {
    if (courses.isEmpty) {
      return 'Add at least one course from My Courses.';
    }
    if (!validCourses) {
      return 'Enter positive credit hours for every course.';
    }
    if (!validHistory) {
      return 'Enter valid previous results or select your first semester.';
    }
    if (targetCgpa == null || targetCgpa! < 0 || targetCgpa! > 4) {
      return 'Enter a target CGPA between 0.00 and 4.00.';
    }
    if (requiredGpa == null || !requiredGpa!.isFinite || requiredGpa! > 4.0) {
      return 'This target needs a GPA above 4.00. Choose a lower target.';
    }
    return null;
  }

  Future<bool> _refreshGoalCourseLinks() async {
    if (_checkingGoalCourses || _goalBusy || !mounted) {
      return false;
    }
    setState(() => _checkingGoalCourses = true);
    try {
      if (!await _checkGoalSession()) {
        return false;
      }
      final owner = await StudentLocalStorage.scopedKey(_saveKey);
      if (_cloudSimulationOwner != null && _cloudSimulationOwner != owner) {
        throw StateError('Account changed. Reopen the calculator.');
      }
      // Discard cached enrolment data before explicitly refreshing.
      FastApiCache.clear();
      final rows = await EnrollmentService.myEnrollments();
      if (owner != await StudentLocalStorage.scopedKey(_saveKey)) {
        throw StateError('Account changed. Reopen the calculator.');
      }
      if (!mounted) {
        return false;
      }
      final before = _createSnapshot();
      setState(() {
        myEnrolledCourses = rows;
        enrollmentLoadError = null;
        _syncLinkedSimulationCourses();
      });
      if (before != _createSnapshot()) {
        _saveNow();
      }
      return true;
    } catch (error) {
      if (mounted) {
        setState(() => enrollmentLoadError = error.toString());
        AppPopup.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to refresh My Courses. Please try again.'),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _checkingGoalCourses = false);
      }
    }
  }

  Future<void> _checkAndApplyGoal() async {
    if (_goalBusy || _checkingGoalCourses) {
      return;
    }
    // Refresh only when the course checks fail. Preserve the draft and grades.
    if (!_linkedInputsCurrent && !await _refreshGoalCourseLinks()) {
      return;
    }
    if (!mounted) {
      return;
    }
    final issue = _goalCourseIssue ?? _goalInputIssue;
    if (issue != null) {
      AppPopup.of(context).showSnackBar(SnackBar(content: Text(issue)));
      return;
    }
    if (!_canApplyStudyGoal) {
      return;
    }
    if (_goalHasChanges) {
      await applyTargetToStudyPlan();
    } else {
      await _openAppliedStudyProgress();
    }
  }

  bool _needsCourseLink(_GradeCourse course) =>
      course.studentCourseId == null ||
      _enrolmentFor(course.studentCourseId) == null;

  Widget _goalValidationNotice() {
    final issue = _goalCourseIssue ?? _goalInputIssue;
    if (issue == null) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 19, color: colors.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                issue,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _syncLinkedSimulationCourses() {
    for (final course in courses) {
      final row = _enrolmentFor(course.studentCourseId);
      if (row == null) {
        continue;
      }
      final credit = _currentEnrolmentCredits(row);
      course.name.text = _gpaEnrollmentName(row);
      course.credits.text = credit == null
          ? ''
          : credit == credit.roundToDouble()
          ? credit.toStringAsFixed(0)
          : credit.toString();
    }
  }

  Map<String, dynamic> _validatedGoalPreview(
    Map<String, dynamic> goal,
    Map<String, dynamic> analysis, {
    required bool review,
  }) {
    final grades = goal['predicted_grades'];
    final raw = analysis['CourseAdjustments'];
    if (grades is! Map ||
        raw is! List ||
        raw.length != grades.length ||
        !_sameGoalNumber(analysis['TargetCGPA'], goal['target_cgpa'])) {
      throw StateError(
        'The study goal response does not match the requested goal. Please retry.',
      );
    }
    final seen = <String>{};
    var credits = 0.0;
    var points = 0.0;
    for (final item in raw) {
      if (item is! Map) {
        throw StateError('Invalid course in goal preview.');
      }
      final id = item['StudentCourseID'].toString();
      final credit = _goalNumber(item['CreditHours']);
      final grade = _goalNumber(item['PredictedGradePoint']);
      if (!seen.add(id) ||
          !grades.containsKey(id) ||
          credit == null ||
          credit <= 0 ||
          grade == null ||
          grade < 0 ||
          grade > 4 ||
          !_sameGoalNumber(grade, grades[id])) {
        throw StateError(
          'Course data in the goal preview has changed. Reopen the calculator.',
        );
      }
      if (!review) {
        final row = _enrolmentFor(int.tryParse(id));
        if (row == null ||
            !_sameGoalNumber(credit, _currentEnrolmentCredits(row))) {
          throw StateError(
            'Course credits have changed. Reopen the calculator to refresh them.',
          );
        }
      }
      credits += credit;
      points += credit * grade;
    }
    final previous = _goalNumber(goal['previous_cgpa']);
    final completed = _goalNumber(goal['previous_credits']);
    final target = _goalNumber(goal['target_cgpa']);
    if (credits <= 0 ||
        previous == null ||
        completed == null ||
        target == null ||
        previous < 0 ||
        previous > 4 ||
        completed < 0 ||
        target < 0 ||
        target > 4 ||
        (completed == 0 && previous != 0)) {
      throw StateError('The study goal contains invalid academic inputs.');
    }
    final gpa = points / credits;
    final cgpa = (previous * completed + points) / (completed + credits);
    final required =
        (target * (completed + credits) - previous * completed) / credits;
    // The backend rounds these response fields to three decimal places.
    if (!_sameGoalNumber(analysis['ProjectedGPA'], gpa, tolerance: 0.000501) ||
        !_sameGoalNumber(
          analysis['ProjectedCGPA'],
          cgpa,
          tolerance: 0.000501,
        ) ||
        !_sameGoalNumber(
          analysis['RequiredGPA'],
          required,
          tolerance: 0.000501,
        )) {
      throw StateError(
        'GPA results do not match the server calculation. Goal not applied.',
      );
    }
    return {
      ...analysis,
      'ProjectedGPA': gpa,
      'ProjectedCGPA': cgpa,
      'RequiredGPA': required,
    };
  }

  bool get _goalHasChanges {
    final goal = _appliedGoal;
    if (goal == null ||
        !_linkedInputsCurrent ||
        !_sameGoalNumber(targetCgpa, goal['target_cgpa']) ||
        !_sameGoalNumber(previousCgpa, goal['previous_cgpa']) ||
        !_sameGoalNumber(previousCredits, goal['previous_credits'])) {
      return true;
    }
    final savedGrades = goal['predicted_grades'];
    if (savedGrades is! Map || savedGrades.length != courses.length) {
      return true;
    }
    for (final course in courses) {
      if (!_sameGoalNumber(
        savedGrades[course.studentCourseId.toString()],
        gradePoints[course.grade],
      )) {
        return true;
      }
    }
    return false;
  }

  Widget _appliedGoalCard() {
    final goal = _appliedGoal;
    if (goal == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final saved = _goalNumber(goal['target_cgpa']);
    final dirty = _goalHasChanges;
    final accent = dirty
        ? (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFFFFCA80)
              : const Color(0xFF96580D))
        : colors.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                dirty ? Icons.info_outline : Icons.check_circle_outline,
                color: accent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dirty ? 'Changes not applied' : 'Study goal applied',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Saved goal: ${saved?.toStringAsFixed(2) ?? "--"}',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (dirty)
                Expanded(
                  child: Text(
                    'New goal: ${targetCgpa?.toStringAsFixed(2) ?? "--"}',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            dirty
                ? 'Your study plan still uses the saved goal. Preview and apply the new goal to update it.'
                : 'Future study plans use this goal.',
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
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

    if (!_linkedInputsCurrent) {
      AppPopup.of(context).showSnackBar(
        SnackBar(
          content: Text(_goalCourseIssue ?? 'Check your course details.'),
        ),
      );
      return;
    }
    final draftSnapshot = _createSnapshot();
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
      if (!mounted || draftSnapshot != _createSnapshot()) {
        throw StateError(
          'Your simulation changed. Preview the updated goal before saving.',
        );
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
    if (!mounted) {
      return;
    }
    await UniPageGuide.first(context, UniGuide.gpa);
  }

  Future<void> _showInstructionDialog() async {
    if (!mounted) {
      return;
    }
    await UniPageGuide.show(context, UniGuide.gpa);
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
                  'No previous results yet. Your first semester GPA becomes your CGPA when results are released.',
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
        detail('Completed Credits', '0'),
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

    final effectiveCredits = _currentEnrolmentCredits(enrollment);
    final displayName = _gpaEnrollmentName(enrollment);

    setState(() {
      courses.add(
        _GradeCourse(
          studentCourseId: id,
          courseName: displayName,
          creditHours: effectiveCredits?.toString() ?? '',
          grade: 'B',
        ),
      );
    });

    _saveNow();
  }

  String _gpaEnrollmentName(Map<String, dynamic> enrollment) {
    final raw = enrollment['Course'];
    final name = raw is Map ? raw['CourseName']?.toString().trim() : null;
    return name == null || name.isEmpty ? 'Enrolled course' : name;
  }

  String _gpaDisplayName(_GradeCourse course) {
    if (!course.linkedToEnrollment) {
      return course.name.text;
    }
    for (final row in myEnrolledCourses) {
      if (int.tryParse(row['StudentCourseID'].toString()) ==
          course.studentCourseId) {
        return _gpaEnrollmentName(row);
      }
    }
    // Never fall back to a catalogue code from a historical snapshot.
    return 'Enrolled course';
  }

  Future<void> _pickGpaCourse({_GradeCourse? replace}) async {
    FocusScope.of(context).unfocus();
    final included = courses
        .where((c) => !identical(c, replace))
        .map((c) => c.studentCourseId)
        .whereType<int>()
        .toSet();
    final rows =
        myEnrolledCourses
            .where(
              (row) => int.tryParse(row['StudentCourseID'].toString()) != null,
            )
            .toList()
          ..sort(
            (a, b) => _gpaEnrollmentName(
              a,
            ).toLowerCase().compareTo(_gpaEnrollmentName(b).toLowerCase()),
          );
    var query = '';
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.80,
          child: StatefulBuilder(
            builder: (sheetContext, updateSheet) {
              final colors = Theme.of(sheetContext).colorScheme;
              final visible = rows
                  .where(
                    (row) =>
                        _gpaEnrollmentName(row).toLowerCase().contains(query),
                  )
                  .toList();
              return SafeArea(
                top: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              replace == null
                                  ? 'Select Course'
                                  : 'Link to My Courses',
                              style: Theme.of(sheetContext).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: TextField(
                        decoration: _gpaField(
                          'Search courses',
                        ).copyWith(prefixIcon: const Icon(Icons.search)),
                        onChanged: (value) => updateSheet(
                          () => query = value.trim().toLowerCase(),
                        ),
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? const Center(child: Text('No matching courses'))
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                              itemCount: visible.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 6),
                              itemBuilder: (context, index) {
                                final row = visible[index];
                                final id = int.parse(
                                  row['StudentCourseID'].toString(),
                                );
                                final added = included.contains(id);
                                final credits = _currentEnrolmentCredits(row);
                                return Material(
                                  color: colors.surfaceContainerHighest
                                      .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(14),
                                  child: ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    leading: Icon(
                                      added
                                          ? Icons.check_circle
                                          : Icons.school_outlined,
                                      color: added
                                          ? const Color(0xFF248653)
                                          : colors.primary,
                                    ),
                                    title: Text(_gpaEnrollmentName(row)),
                                    subtitle: Text(
                                      added
                                          ? 'Already added'
                                          : credits == null
                                          ? 'Enrolled course'
                                          : '$credits credits',
                                    ),
                                    trailing: added
                                        ? null
                                        : Icon(
                                            Icons.add_circle_outline,
                                            color: colors.primary,
                                          ),
                                    onTap: added
                                        ? null
                                        : () => Navigator.pop(sheetContext, id),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    if (!mounted || id == null) {
      return;
    }
    if (replace == null) {
      selectedEnrollmentId = id;
      addEnrolledCourse();
      return;
    }
    final index = courses.indexOf(replace);
    final row = _enrolmentFor(id);
    if (index < 0 ||
        row == null ||
        courses.any((c) => !identical(c, replace) && c.studentCourseId == id)) {
      return;
    }
    final credit = _currentEnrolmentCredits(row);
    if (credit == null) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text('Update the course credit hours in My Courses first.'),
        ),
      );
      return;
    }
    setState(() {
      courses[index] = _GradeCourse(
        studentCourseId: id,
        courseName: _gpaEnrollmentName(row),
        creditHours: credit == credit.roundToDouble()
            ? credit.toStringAsFixed(0)
            : credit.toString(),
        grade: replace.grade,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => replace.dispose());
    _saveNow();
  }

  Widget myCoursesPicker() {
    final colors = Theme.of(context).colorScheme;
    final remaining = myEnrolledCourses.where((row) {
      final id = int.tryParse(row['StudentCourseID'].toString());
      return id != null && !courses.any((c) => c.studentCourseId == id);
    }).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (enrollmentLoadError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Unable to load My Courses. Reopen this page to retry.',
              style: TextStyle(color: colors.error, fontSize: 13),
            ),
          ),
        FilledButton.icon(
          onPressed: remaining == 0 ? null : _pickGpaCourse,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add from My Courses'),
        ),
        if (enrollmentLoadError == null && remaining == 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              myEnrolledCourses.isEmpty
                  ? 'No enrolled courses available.'
                  : 'All enrolled courses added.',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
          ),
      ],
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

  
  InputDecoration _gpaField(String label, {String? hint}) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(12));
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.35),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: border,
      enabledBorder: border.copyWith(
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
    );
  }

  Widget sectionTitle(String title, IconData icon) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 9),
      child: Row(
        children: [
          Icon(icon, size: 21, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.brightness == Brightness.dark
                    ? theme.colorScheme.onSurface
                    : dark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget panel({required Widget child}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: child,
    );
  }

  Widget _gpaOverview() {
    final gpa = semesterGpa;
    final cgpa = projectedCgpa;
    final value = validCourses ? totalCredits : null;
    final credits = value == null
        ? '--'
        : value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
    Widget metric(String label, double? n) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFFE2EAFF), fontSize: 12),
        ),
        const SizedBox(height: 5),
        Text(
          n?.toStringAsFixed(2) ?? '--',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
      ],
    );
    final target = targetCgpa;
    final validTarget = target != null && target >= 0 && target <= 4;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF284DB7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'YOUR GRADE SIMULATION',
                  style: TextStyle(
                    color: Color(0xFFE2EAFF),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              Icon(Icons.insights_rounded, color: Colors.white, size: 21),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: metric('Estimated GPA', gpa)),
              const SizedBox(width: 12),
              Expanded(
                child: _firstSemester
                    ? metric('Your goal', validTarget ? target : null)
                    : metric('Estimated CGPA', cgpa),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _firstSemester
                ? 'First semester · No official results yet.'
                : 'Based on the grades you select, not official results.',
            style: const TextStyle(
              color: Color(0xFFE2EAFF),
              fontSize: 12,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '${courses.length} selected ${courses.length == 1 ? 'course' : 'courses'} · $credits credits · Simulation only',
            style: const TextStyle(color: Color(0xFFE2EAFF), fontSize: 11),
          ),
        ],
      ),
    );
  }

  Color _gpaGradeColour(double point) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (point >= 3.0) {
      return isDark ? const Color(0xFF91D9A8) : const Color(0xFF187743);
    }
    if (point >= 2.0) {
      return isDark ? const Color(0xFFFFCF86) : const Color(0xFF9A5A0B);
    }
    return isDark ? const Color(0xFFFFAAAA) : const Color(0xFFB83232);
  }

  Widget courseCard(int index) {
    final course = courses[index];
    final colors = Theme.of(context).colorScheme;
    final point = gradePoints[course.grade]!;
    final accent = _gpaGradeColour(point);
    return Padding(
      key: ObjectKey(course),
      padding: const EdgeInsets.only(bottom: 9),
      child: panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    course.linkedToEnrollment
                        ? Icons.school_outlined
                        : Icons.edit_note_rounded,
                    color: colors.primary,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: course.linkedToEnrollment
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _gpaDisplayName(course),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${course.credits.text} credits',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        )
                      : TextField(
                          controller: course.name,
                          decoration: _gpaField('Course name'),
                          onChanged: (_) => _onChanged(),
                        ),
                ),
                IconButton(
                  tooltip: 'Remove Course',
                  onPressed: () => removeCourse(index),
                  icon: const Icon(Icons.delete_outline),
                  color: colors.error,
                ),
              ],
            ),
            if (_needsCourseLink(course))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed:
                      (_goalBusy ||
                          _checkingGoalCourses ||
                          enrollmentLoadError != null ||
                          myEnrolledCourses.isEmpty)
                      ? null
                      : () => _pickGpaCourse(replace: course),
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('Link to My Courses'),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (!course.linkedToEnrollment) ...[
                  Expanded(
                    child: TextField(
                      controller: course.credits,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _gpaField('Credits'),
                      onChanged: (_) => _onChanged(),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.gpa,
                    'grade',
                    DropdownButtonFormField<String>(
                      key: ValueKey(course),
                      initialValue: course.grade,
                      isExpanded: true,
                      decoration: _gpaField('Predicted grade'),
                      items: gradePoints.keys
                          .map(
                            (grade) => DropdownMenuItem(
                              value: grade,
                              child: Text(grade),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setState(() => course.grade = value);
                        _saveNow();
                      },
                    ),
                    enabled: index == 0,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Grade point',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: accent, fontSize: 11),
                        ),
                        Text(
                          point.toStringAsFixed(2),
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 19,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------
  // TARGET CGPA RESULT
  // --------------------------------

  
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

  
  Widget targetResult() {
    final needed = requiredGpa;
    final target = targetCgpa;
    final projected = projectedCgpa;
    final maximum = maximumCgpa;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final green = isDark ? const Color(0xFF91DDB0) : const Color(0xFF187743);
    final amber = isDark ? const Color(0xFFFFCA80) : const Color(0xFF96580D);
    final red = isDark ? const Color(0xFFFFA6AA) : const Color(0xFFB83232);
    if (target == null && targetCgpaController.text.trim().isEmpty) {
      return Text(
        'Enter a goal to see the GPA you need.',
        style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
      );
    }
    final achievable = needed != null && needed <= 4.0;
    final meets =
        achievable &&
        projected != null &&
        target != null &&
        projected + 0.000001 >= target;
    final accent = needed == null
        ? amber
        : !achievable
        ? red
        : meets
        ? green
        : amber;
    final title = needed == null
        ? 'Check your inputs'
        : !achievable
        ? 'Goal not reachable this semester'
        : meets
        ? 'Your simulated grades meet your goal'
        : 'Your simulated grades need improvement';
    final advice = needed == null
        ? 'Enter valid previous results, positive credits and a goal between 0 and 4.'
        : !achievable
        ? 'Try a lower CGPA goal.'
        : meets
        ? 'If you achieve these grades, you could reach your goal. Actual results may differ.'
        : 'Try changing your predicted grades to see what you need.';
    Widget metric(String label, String value) => Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                meets ? Icons.check_circle_outline : Icons.info_outline,
                color: accent,
                size: 21,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(color: accent, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (needed != null) ...[
            metric(
              'GPA you need',
              (needed < 0 ? 0.0 : needed).toStringAsFixed(2),
            ),
            const SizedBox(height: 6),
          ],
          if (projected != null) ...[
            metric(
              _firstSemester ? 'Estimated GPA' : 'Estimated CGPA',
              projected.toStringAsFixed(2),
            ),
            const SizedBox(height: 6),
          ],
          if (maximum != null && !achievable) ...[
            metric('Highest possible CGPA', maximum.toStringAsFixed(2)),
            const SizedBox(height: 6),
          ],
          Text(
            advice,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------
  // CLEANUP
  // --------------------------------

  @override
  void dispose() {
    UniPageGuide.dispose(context);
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? colors.surface
          : background,
      body: UniReportPageBody(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'GPA & CGPA What-if',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: 20),
          ),
        ),
        allowBack: true,
        headerActions: [
          IconButton(
            tooltip: 'How to use',
            onPressed: _showInstructionDialog,
            icon: Icon(
              Icons.help_outline_rounded,
              size: 22,
              color: colors.primary,
            ),
          ),
        ],
        child: _loading
            ? const UniReportSkeleton()
            : ListView(
                // ignore: deprecated_member_use
                cacheExtent: 5000,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.gpa,
                    'hero',
                    _gpaOverview(),
                  ),
                  if (_saveFailed) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Unable to sync academic data.',
                            style: TextStyle(color: colors.error, fontSize: 13),
                          ),
                        ),
                        if (_cloudSimulationReady)
                          TextButton(
                            onPressed: _saveNow,
                            child: const Text('Retry'),
                          ),
                      ],
                    ),
                  ],
                  sectionTitle(
                    'Semester Courses (${courses.length})',
                    Icons.menu_book_outlined,
                  ),
                  UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.gpa,
                    'add',
                    myCoursesPicker(),
                  ),
                  const SizedBox(height: 9),
                  if (courses.isEmpty)
                    panel(
                      child: Text(
                        'Add a course to start your simulation.',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    )
                  else
                    for (int i = 0; i < courses.length; i++) courseCard(i),
                  OutlinedButton.icon(
                    onPressed: addCourse,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Simulation Course'),
                  ),
                  if (courses.isNotEmpty && !validCourses)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Enter valid positive credit hours for every course.',
                        style: TextStyle(color: colors.error, fontSize: 13),
                      ),
                    ),
                  if (courses.isNotEmpty)
                    Text(
                      'Estimates use only the selected courses. Include all your current semester courses for a full estimate.',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  sectionTitle('Previous Results', Icons.trending_up),
                  panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        UniPageGuide.target(
                          _spotlightContext,
                          UniGuide.gpa,
                          'history',
                          _firstSemesterChoice(),
                        ),
                        if (!_firstSemester) ...[
                          const SizedBox(height: 6),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final cgpa = TextField(
                                controller: previousCgpaController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: _gpaField('Previous CGPA').copyWith(
                                  errorText: _cgpaInputError(
                                    previousCgpaController,
                                  ),
                                  errorMaxLines: 2,
                                ),
                                onChanged: (_) => _onChanged(),
                              );
                              final credits = TextField(
                                controller: previousCreditsController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: _gpaField('Completed credits')
                                    .copyWith(
                                      errorText: _previousCreditsError,
                                      errorMaxLines: 2,
                                    ),
                                onChanged: (_) => _onChanged(),
                              );
                              if (constraints.maxWidth < 255 ||
                                  MediaQuery.textScalerOf(context).scale(1) >
                                      1.3) {
                                return Column(
                                  children: [
                                    cgpa,
                                    const SizedBox(height: 10),
                                    credits,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: cgpa),
                                  const SizedBox(width: 10),
                                  Expanded(child: credits),
                                ],
                              );
                            },
                          ),
                        ] else
                          _firstSemesterSummary(),
                      ],
                    ),
                  ),
                  sectionTitle('Set Your CGPA Goal', Icons.flag_outlined),
                  panel(
                    child: UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.gpa,
                      'goal',
                      TextField(
                        controller: targetCgpaController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _gpaField('Target CGPA', hint: 'e.g. 3.50')
                            .copyWith(
                              errorText: _cgpaInputError(targetCgpaController),
                              errorMaxLines: 2,
                            ),
                        onChanged: (_) => _onChanged(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _goalValidationNotice(),
                  targetResult(),
                  if (_appliedGoal != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: (_goalBusy || _checkingGoalCourses)
                            ? null
                            : _reviewAppliedGoal,
                        icon: const Icon(Icons.calculate_outlined, size: 18),
                        label: Text(
                          _goalHasChanges
                              ? 'View saved goal'
                              : 'View goal calculation',
                        ),
                      ),
                    ),
                  _achievableTargetHint(),
                  if (_appliedGoal != null) ...[
                    const SizedBox(height: 8),
                    _appliedGoalCard(),
                  ],
                  const SizedBox(height: 10),
                  UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.gpa,
                    'apply',
                    FilledButton.icon(
                      onPressed:
                          (_goalBusy ||
                              _checkingGoalCourses ||
                              (_linkedInputsCurrent && !_canApplyStudyGoal))
                          ? null
                          : _checkAndApplyGoal,
                      icon: Icon(
                        _appliedGoal == null
                            ? Icons.flag_outlined
                            : Icons.arrow_forward_rounded,
                      ),
                      label: Text(
                        _checkingGoalCourses
                            ? 'Checking courses...'
                            : !_linkedInputsCurrent
                            ? 'Refresh & Check Courses'
                            : _goalBusy
                            ? 'Processing...'
                            : (_appliedGoal == null
                                  ? 'Preview & Apply Target'
                                  : (_goalHasChanges
                                        ? 'Preview & Apply New Goal'
                                        : 'View Study Progress')),
                      ),
                    ),
                  ),
                  if (_appliedGoal != null)
                    Center(
                      child: TextButton(
                        onPressed: (_goalBusy || _checkingGoalCourses)
                            ? null
                            : clearAppliedStudyGoal,
                        child: Text(
                          'Reset Target',
                          style: TextStyle(color: colors.error),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'Note: These are simulations using the configured 4.00 grade-point scale. Results are not official academic records. The scale and credit treatment must be verified against the university policy.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
