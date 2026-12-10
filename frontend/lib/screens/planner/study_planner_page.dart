


import '../../widgets/uni_page_guide.dart';

import '../../theme/report_ui.dart';

import '../../services/enrollment_service.dart';
import '../../services/fast_api_cache.dart';
import '../../services/scores_service.dart';
import '../../services/exam_service.dart';
import '../../widgets/app_popup.dart';
import '../../services/auth_service.dart';
import 'dart:async';

import '../../theme/app_colors.dart';
import 'package:flutter/material.dart';
import '../../services/study_timetable_service.dart';
import 'smart_plan_options_page.dart';
import '../academic/gpa_what_if_page.dart';
import '../../services/study_reminder_service.dart';
import '../../services/focus_progress_store.dart';
import 'personalised_reschedule_page.dart';
import 'focus_session_page.dart';

enum TimetableView { day, week, month }

class StudyPlannerPage extends StatefulWidget {
  final int? initialSessionId;
  final DateTime? initialSessionDate;

  const StudyPlannerPage({
    super.key,
    this.initialSessionId,
    this.initialSessionDate,
  });

  @override
  State<StudyPlannerPage> createState() => _StudyPlannerPageState();
}

class _StudyPlannerPageState extends State<StudyPlannerPage> {
  BuildContext get _spotlightContext => context;

  static const primary = Color(0xFF3157C7);
  static const firstHour = 8;
  static const lastHour = 22;
  

  
  double get hourHeight {
    if (view == TimetableView.week) {
      return 22.0 + (68.0 * _weekZoom);
    }
    return 90.0;
  }

  static const dayWidth = 116.0;

  static const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  
  
  double _weekZoom = 0.45;

  int get _overviewDay => selectedDate.weekday - 1;
  int _periodLoadVersion = 0;

  TimetableView view = TimetableView.week;
  DateTime selectedDate = DateTime.now();

  bool loading = true;
  bool generating = false;
  
  bool _generateOptionsOpen = false;
  Set<int>? _selectedPlanningCourseIds;
  bool saving = false;
  bool isPreview = false;

  int? draggingIndex;
  String? error;

  List<Map<String, dynamic>> courses = [];
  List<Map<String, dynamic>> sessions = [];
  List<Map<String, dynamic>> monthSessions = [];

  final Map<int, FocusProgress> focusProgress = {};

  
  bool sessionExpired(Map<String, dynamic> session) => focusAfterEnd(session);

  Future<void> syncOverdueMissedSessions() async {
    final now = DateTime.now();
    final all = [...sessions, ...monthSessions];

    bool changed = false;

    for (final session in all) {
      final status = session['Status']?.toString() ?? 'Planned';

      // Completed and already Missed are never changed here.
      if (status != 'Planned' && status != 'Rescheduled') {
        continue;
      }

      final id = int.tryParse(session['SessionID']?.toString() ?? '');

      if (id == null) continue;

      // A partially studied session still expires at its end time.
      // Keep the saved study seconds for historical reporting.

      final deadline = focusEntryDeadline(session);
      if (deadline == null || now.isBefore(deadline)) continue;

      // Do not turn a fully studied session into Missed while its completion
      // confirmation is still being synchronised.
      final target = sessionDuration(session) * 60;
      final remote = int.tryParse('${session['StudiedSeconds']}') ?? 0;
      final saved = focusProgress[id]?.studiedSeconds ?? 0;
      if (target > 0 && (remote >= target || saved >= target)) continue;

      try {
        await StudyTimetableService.updateSessionStatus(
          sessionId: id,
          status: 'Missed',
        );

        session['Status'] = 'Missed';
        changed = true;
      } catch (e) {
        debugPrint('Unable to sync missed session $id: $e');
      }
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  Future<void> refreshFocusProgress() async {
    final all = [...sessions, ...monthSessions];

    final updates = <int, FocusProgress>{};

    for (final session in all) {
      final id = int.tryParse(session['SessionID']?.toString() ?? '');

      if (id == null) continue;

      try {
        final local = await FocusProgressStore.load(id);
        final remote =
            int.tryParse(session['StudiedSeconds']?.toString() ?? '') ?? 0;

        updates[id] = FocusProgress(
          started: local.started || session['FocusStarted'] == true,
          studiedSeconds: remote > local.studiedSeconds
              ? remote
              : local.studiedSeconds,
        );
      } catch (e) {
        debugPrint('Focus progress loading: $e');
      }
    }

    if (!mounted) return;

    setState(() {
      for (final entry in updates.entries) {
        final previous = focusProgress[entry.key];
        final next = entry.value;
        focusProgress[entry.key] = FocusProgress(
          started: previous?.started == true || next.started,
          studiedSeconds: (previous?.studiedSeconds ?? 0) > next.studiedSeconds
              ? previous!.studiedSeconds
              : next.studiedSeconds,
        );
      }
    });

    await syncOverdueMissedSessions();

    // Schedule Android reminders without blocking the timetable UI.
    final currentSessions = [...sessions, ...monthSessions];

    final startedSessionIds = focusProgress.entries
        .where((entry) => entry.value.started)
        .map((entry) => entry.key)
        .toSet();

    unawaited(
      StudyReminderService.syncSessions(
        currentSessions,
        startedIds: startedSessionIds,
      ).catchError((Object error) {
        debugPrint('Study reminders: $error');
      }),
    );
  }

  final Map<int, String> riskInputs = {};
  final Map<int, double> hourInputs = {};

  List<Map<String, dynamic>> automaticAssessments = [];

  List<Map<String, dynamic>> studyRecommendations = [];
  String? recommendationError;

  final Map<int, Map<String, dynamic>> assessmentByCourse = {};

  bool assessmentLoading = false;
  String? assessmentError;

  SmartPlanOptions? smartPlanOptions;

  final Set<int> availableDays = {1, 2, 3, 4, 5, 6, 7};

  int availableStartHour = 9;
  int availableEndHour = 18;

  DateTime get weekStart => mondayOf(selectedDate);

  @override
  void initState() {
    super.initState();
    final target = widget.initialSessionDate;
    if (target != null) {
      selectedDate = DateUtils.dateOnly(target);
      view = TimetableView.day;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      debugPrint('[UX_BUGFIX_20261128_V4] Planner initialized');
      FastApiCache.clear();
      await loadData();
      if (!mounted) return;
      if (widget.initialSessionId == null) {
        await _showTutorialIfFirstTime();
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      for (final row in sessions) {
        if (row['SessionID'].toString() == widget.initialSessionId.toString()) {
          debugPrint(
            '[UX_BUGFIX_20261128_V4] Opening linked session ${row['SessionID']}',
          );
          await showSessionActions(row);
          return;
        }
      }
      AppPopup.show(
        context,
        title: 'Session unavailable',
        message: 'The linked session was not found in the latest timetable.',
        type: AppPopupType.warning,
      );
    });
  }

  // =========================================================
  // FIRST-TIME TUTORIAL
  // =========================================================

  Future<void> _showTutorialIfFirstTime() async {
    if (!mounted) {
      return;
    }
    await UniPageGuide.first(context, UniGuide.timetable);
  }

  Future<void> _showTimetableTutorial() async {
    if (!mounted) {
      return;
    }
    await UniPageGuide.show(context, UniGuide.timetable);
  }

  // =========================================================
  // DATE AND TIME HELPERS
  // =========================================================

  String two(int value) => value.toString().padLeft(2, '0');

  String dateKey(DateTime date) =>
      '${date.year}-${two(date.month)}-${two(date.day)}';

  DateTime mondayOf(DateTime date) {
    final clean = DateTime(date.year, date.month, date.day);
    return clean.subtract(Duration(days: clean.weekday - 1));
  }

  DateTime dateAt(int index) => weekStart.add(Duration(days: index));

  int minutes(Object? value) {
    final parts = (value ?? '00:00').toString().split(':');
    if (parts.length < 2) return 0;

    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  String clock(int value) => '${two(value ~/ 60)}:${two(value % 60)}';

  int courseId(Map<String, dynamic> row) =>
      int.tryParse(row['StudentCourseID'].toString()) ?? 0;

  int sessionDuration(Map<String, dynamic> row) =>
      minutes(row['EndTime']) - minutes(row['StartTime']);

  Map<String, dynamic> courseInfo(int id) {
    for (final course in courses) {
      if (courseId(course) == id) {
        if (course['Course'] is Map) {
          return Map<String, dynamic>.from(course['Course'] as Map);
        }
        return course;
      }
    }
    return {};
  }

  String recoveryCourseName(Map<String, dynamic> session) {
    final info = courseInfo(courseId(session));
    final nested = session['Course'];

    final candidates = [
      info['CourseName'],
      session['CourseName'],
      if (nested is Map) nested['CourseName'],
    ];

    for (final value in candidates) {
      final name = value?.toString().trim() ?? '';
      if (name.isNotEmpty && name.toLowerCase() != 'null') {
        return name;
      }
    }

    return 'Course unavailable';
  }

  String courseTitle(int id) {
    final info = courseInfo(id);
    final name = info['CourseName']?.toString().trim() ?? '';
    if (name.isNotEmpty) return name;
    final code = info['CourseCode']?.toString().trim() ?? '';
    return code.isNotEmpty ? code : 'Course $id';
  }

  String courseName(int id) => courseTitle(id);

  Color courseColor(int id) {
    const colors = [
      Color(0xFF3157C7),
      Color(0xFF009688),
      Color(0xFF9561BD),
      Color(0xFFDF8C48),
      Color(0xFFBF547A),
      Color(0xFF4A7F9B),
    ];

    return colors[id.abs() % colors.length];
  }

  Color sessionStatusColor(Map<String, dynamic> session) {
    final status = session['Status']?.toString() ?? 'Planned';

    switch (status) {
      case 'Completed':
        return const Color(0xFF229B59);

      case 'Missed':
        return const Color(0xFFD84C4C);

      case 'Rescheduled':
        return const Color(0xFFD99028);

      case 'Planned':
      default:
        return const Color(0xFF009688);
    }
  }

  void _showTimeConflictPopup(String details) {
    if (!mounted) return;

    final overlay = Overlay.of(context, rootOverlay: true);
    final topPadding = MediaQuery.paddingOf(context).top;

    late final OverlayEntry entry;

    entry = OverlayEntry(
      builder: (overlayContext) => Positioned(
        top: topPadding + 12,
        left: 14,
        right: 14,
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: -1.0, end: 0.0),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            builder: (context, value, child) => Transform.translate(
              offset: Offset(0, value * 75),
              child: child,
            ),
            child: Material(
              color: const Color(0xFFFFE9EA),
              elevation: 8,
              borderRadius: BorderRadius.circular(17),
              child: Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: const Color(0xFFE6A4A8)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_rounded,
                      size: 30,
                      color: Color(0xFFC62836),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Time conflict detected!',
                            style: TextStyle(
                              color: Color(0xFF9F1E2B),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            details,
                            style: TextStyle(
                              color: Color(0xFFAA3441),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);

    Future<void>.delayed(const Duration(seconds: 5)).then((_) {
      if (entry.mounted) entry.remove();
      entry.dispose();
    });
  }

  String? _savedSessionConflict(
    List<dynamic> savedSessions,
    DateTime newStart,
    DateTime newEnd,
  ) {
    final newDate = dateKey(newStart);
    final startMinutes = newStart.hour * 60 + newStart.minute;
    final endMinutes = newEnd.hour * 60 + newEnd.minute;

    for (final raw in savedSessions) {
      if (raw is! Map) continue;

      final saved = Map<String, dynamic>.from(raw);
      if (saved['Status'] == 'Missed') continue;
      final date = saved['ScheduledDate']?.toString();

      if (date == null || date.length < 10) continue;
      if (date.substring(0, 10) != newDate) continue;

      final oldStart = minutes(saved['StartTime']);
      final oldEnd = minutes(saved['EndTime']);

      if (startMinutes < oldEnd && endMinutes > oldStart) {
        return 'An existing session is scheduled on '
            '$newDate from ${clock(oldStart)} to '
            '${clock(oldEnd)}. Choose another study time.';
      }
    }

    return null;
  }

  void message(String text) {
    if (!mounted) return;

    AppPopup.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  List<Map<String, dynamic>> decodeSessions(dynamic raw) {
    if (raw is! List) return [];

    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  int _uxAssessmentRequestVersion = 0;

  Future<void> loadAutomaticAssessment() async {
    if (!mounted) return;
    final requestVersion = ++_uxAssessmentRequestVersion;

    setState(() {
      assessmentLoading = true;
      assessmentError = null;
    });

    try {
      final results = await StudyTimetableService.automaticAssessment().timeout(
        const Duration(seconds: 20),
      );

      if (!mounted || requestVersion != _uxAssessmentRequestVersion) return;

      final mapped = <int, Map<String, dynamic>>{};

      for (final row in results) {
        final id = int.tryParse(row['StudentCourseID']?.toString() ?? '');

        if (id != null) {
          mapped[id] = row;
        }
      }

      setState(() {
        automaticAssessments = results;
        assessmentByCourse
          ..clear()
          ..addAll(mapped);
        assessmentLoading = false;
      });
    } catch (e) {
      if (!mounted || requestVersion != _uxAssessmentRequestVersion) return;

      setState(() {
        assessmentError = e.toString();
        assessmentLoading = false;
      });
    }
  }

  Map<String, dynamic>? assessmentFor(int id) {
    return assessmentByCourse[id];
  }

  dynamic assessmentValue(
    Map<String, dynamic> assessment,
    String pascalKey,
    String snakeKey,
  ) {
    return assessment[pascalKey] ?? assessment[snakeKey];
  }

  bool hasUsableAssessment(int id) {
    final assessment = assessmentFor(id);
    if (assessment == null) return false;

    final status = assessmentValue(
      assessment,
      'AssessmentStatus',
      'assessment_status',
    )?.toString().toLowerCase();

    if (status != null &&
        status != 'ready' &&
        status != 'completed' &&
        status != 'success') {
      return false;
    }

    final risk = assessmentValue(
      assessment,
      'RiskLevel',
      'risk_level',
    )?.toString();

    final hours = assessmentValue(
      assessment,
      'RecommendedHours',
      'recommended_hours',
    );

    final parsedHours = double.tryParse(hours?.toString() ?? '');

    return ['Low', 'Medium', 'High'].contains(risk) &&
        parsedHours != null &&
        parsedHours.isFinite &&
        parsedHours > 0;
  }

  String effectiveRisk(int id) {
    final assessment = assessmentFor(id);

    if (assessment != null && hasUsableAssessment(id)) {
      return assessmentValue(assessment, 'RiskLevel', 'risk_level').toString();
    }

    return riskInputs[id] ?? 'Medium';
  }

  double effectiveHours(int id) {
    final assessment = assessmentFor(id);

    if (assessment != null && hasUsableAssessment(id)) {
      final raw = assessmentValue(
        assessment,
        'RecommendedHours',
        'recommended_hours',
      );

      return double.parse(raw.toString());
    }

    return hourInputs[id] ?? 3;
  }

  String automaticPriority(int id) {
    final assessment = assessmentFor(id);

    if (assessment == null || !hasUsableAssessment(id)) {
      return 'N/A';
    }

    final value = assessmentValue(
      assessment,
      'PriorityScore',
      'priority_score',
    );

    return value?.toString() ?? 'N/A';
  }

  
  Map<String, dynamic>? _plannerAppliedGoal;

  
  
  String _weeklyTargetTime(int mins) {
    final h = mins ~/ 60;
    final m = mins % 60;
    return h == 0
        ? '$m min'
        : m == 0
        ? '$h hr'
        : '$h hr $m min';
  }

  
  Widget _weeklyTargetsAction() {
    return IconButton(
      tooltip: isPreview
          ? 'Weekly Study Targets (saved timetable only)'
          : 'Weekly Study Targets',
      icon: Icon(
        Icons.track_changes_outlined,
        size: 22,
        color: isPreview
            ? Theme.of(context).disabledColor
            : Theme.of(context).colorScheme.primary,
      ),
      onPressed: isPreview || loading ? null : _openWeeklyTargets,
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    );
  }

  Future<
    List<({String name, int? target, int covered, int studied, bool unknown})>
  >
  _weeklyTargetRows(DateTime week) async {
    FastApiCache.clear();
    final goal = await StudyTimetableService.readAppliedGoal();
    final values = await Future.wait<dynamic>([
      StudyTimetableService.myPlanningCourses(),
      StudyTimetableService.automaticAssessment(),
      StudyTimetableService.recommendationPreview(goal),
      EnrollmentService.request(
        'GET',
        '/session-progress/history',
        query: {
          'start_date': dateKey(week),
          'end_date': dateKey(week.add(const Duration(days: 6))),
        },
      ),
    ]).timeout(const Duration(seconds: 25));
    final enrolments = values[0] as List<Map<String, dynamic>>;
    final assessments = values[1] as List<Map<String, dynamic>>;
    final recommendations = StudyTimetableService.recommendationRows(
      values[2] as Map<String, dynamic>,
    );
    final history = values[3];
    if (history is! Map || history['Sessions'] is! List) {
      throw const FormatException('Invalid study history');
    }
    final byId = {for (final row in assessments) courseId(row): row};
    final recById = {
      for (final row in recommendations)
        if (row['Status'] == 'Ready') courseId(row): row,
    };
    final covered = <int, int>{};
    final studied = <int, int>{};
    final unknown = <int>{};
    final seen = <String>{};
    for (final row in decodeSessions(history['Sessions'])) {
      final sid = row['SessionID']?.toString();
      if (sid == null || !seen.add(sid)) {
        continue;
      }
      final day = DateTime.tryParse(row['ScheduledDate']?.toString() ?? '');
      if (day == null || dateKey(mondayOf(day)) != dateKey(week)) {
        continue;
      }
      final id = courseId(row);
      final duration = sessionDuration(row);
      if (id <= 0 || duration <= 0) {
        continue;
      }
      final status = row['Status'];
      final seconds = double.tryParse(row['StudiedSeconds']?.toString() ?? '');
      final valid = seconds != null && seconds.isFinite;
      final actual = seconds == null || !seconds.isFinite
          ? 0
          : seconds.clamp(0, duration * 60).toInt();
      studied[id] = (studied[id] ?? 0) + actual;
      if (!valid && (status == 'Completed' || status == 'Missed')) {
        unknown.add(id);
      }
      int count = 0;
      // Match the saved-hours accounting in generate_timetable_preview.
      if (status == 'Planned' || status == 'Rescheduled') {
        count = duration;
      } else if (status == 'Completed' || status == 'Missed') {
        count = valid
            ? (actual / 60).ceil()
            : status == 'Completed'
            ? duration
            : 0;
      }
      covered[id] = (covered[id] ?? 0) + count;
    }
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    final today = dateKey(now);
    final result =
        <
          ({String name, int? target, int covered, int studied, bool unknown})
        >[];
    for (final row in enrolments) {
      final id = courseId(row);
      if (id <= 0) {
        continue;
      }
      final a = byId[id] ?? <String, dynamic>{};
      final recommendation = recById[id] ?? <String, dynamic>{};
      final nested = row['Course'];
      final rawName =
          (nested is Map ? nested['CourseName'] : row['CourseName']) ??
          a['CourseName'];
      final name = rawName?.toString().trim() ?? '';
      final code =
          (nested is Map ? nested['CourseCode'] : row['CourseCode'])
              ?.toString()
              .trim() ??
          '';
      final safeName =
          name.isEmpty ||
              name.toLowerCase() == 'null' ||
              name.toLowerCase() == code.toLowerCase()
          ? 'Course name unavailable'
          : name;
      final initial = a['PlanningMode'] == 'Initial';
      final ready = a['AssessmentStatus'] == 'Ready';
      final exam = a['ExamDate']?.toString() ?? '';
      final examDate = DateTime.tryParse(exam);
      final eligible =
          (initial && exam.isEmpty) ||
          ((initial || ready) &&
              examDate != null &&
              dateKey(examDate).compareTo(today) > 0);
      final rawHours = initial
          ? a['PlanningHours']
          : (recommendation['SuggestedStudyHours'] ?? a['RecommendedHours']);
      final hours = double.tryParse(rawHours?.toString() ?? '');
      final target = eligible && hours != null && hours.isFinite && hours >= 0
          ? (hours * 60).round()
          : null;
      result.add((
        name: safeName,
        target: target,
        covered: covered[id] ?? 0,
        studied: (studied[id] ?? 0) ~/ 60,
        unknown: unknown.contains(id),
      ));
    }
    result.sort((a, b) {
      int rank(int? t, int c) => t == null
          ? 2
          : c < t
          ? 0
          : 1;
      final order = rank(
        a.target,
        a.covered,
      ).compareTo(rank(b.target, b.covered));
      return order != 0
          ? order
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return result;
  }

  void _openWeeklyTargets() {
    final week = weekStart;
    final future = _weeklyTargetRows(week);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        final dark = Theme.of(ctx).brightness == Brightness.dark;
        final green = dark ? const Color(0xFF8BDBAE) : const Color(0xFF187743);
        final orange = dark ? const Color(0xFFFFCB82) : const Color(0xFF945B0F);
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .72,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Weekly Study Targets',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  '${dateKey(week)} – ${dateKey(week.add(const Duration(days: 6)))}',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Current targets compared with saved sessions for this week. Covered time includes scheduled study and recorded time from ended sessions. It is not the same as time studied.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: FutureBuilder(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError || !snapshot.hasData) {
                        return const Center(
                          child: Text(
                            'Unable to verify targets. Close and reopen to retry.',
                            textAlign: TextAlign.center,
                          ),
                        );
                      }
                      final rows = snapshot.data!;
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text('No enrolled courses found.'),
                        );
                      }
                      final needs = rows
                          .where(
                            (r) => r.target != null && r.covered < r.target!,
                          )
                          .length;
                      final met = rows
                          .where(
                            (r) => r.target != null && r.covered >= r.target!,
                          )
                          .length;
                      return ListView(
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 5,
                            children: [
                              Text(
                                '$needs need more time',
                                style: TextStyle(
                                  color: orange,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '$met covered',
                                style: TextStyle(
                                  color: green,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (rows.length > needs + met)
                                Text(
                                  '${rows.length - needs - met} unavailable',
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          for (final r in rows) ...[
                            Builder(
                              builder: (_) {
                                final target = r.target;
                                final left = target == null
                                    ? null
                                    : (target - r.covered)
                                          .clamp(0, target)
                                          .toInt();
                                final accent = left == null
                                    ? scheme.onSurfaceVariant
                                    : left > 0
                                    ? orange
                                    : green;
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 9),
                                  child: Padding(
                                    padding: const EdgeInsets.all(13),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          left == null
                                              ? 'Target unavailable'
                                              : left == 0
                                              ? 'Target covered'
                                              : '${_weeklyTargetTime(left)} more to schedule',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: accent,
                                          ),
                                        ),
                                        if (target != null) ...[
                                          const SizedBox(height: 8),
                                          LinearProgressIndicator(
                                            value: target == 0
                                                ? 1.0
                                                : (r.covered / target)
                                                      .clamp(0.0, 1.0)
                                                      .toDouble(),
                                            color: accent,
                                            backgroundColor:
                                                scheme.surfaceContainerHighest,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          const SizedBox(height: 7),
                                          Text(
                                            'Covered: ${_weeklyTargetTime(r.covered)} / ${_weeklyTargetTime(target)}',
                                            style: TextStyle(
                                              color: scheme.onSurfaceVariant,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                        Text(
                                          'Recorded study: ${_weeklyTargetTime(r.studied)}${r.unknown ? ' · some history unavailable' : ''}',
                                          style: TextStyle(
                                            color: scheme.onSurfaceVariant,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _plannerGoalAction() {
    final goal = _plannerAppliedGoal;
    return IconButton(
      tooltip: goal == null
          ? 'CGPA Study Goal'
          : 'CGPA Study Goal: ${goal['target_cgpa']}',
      icon: Icon(
        Icons.flag_outlined,
        size: 22,
        color: Theme.of(context).colorScheme.primary,
      ),
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      onPressed: loading
          ? null
          : () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const GpaWhatIfPage()),
              );
              if (!mounted) return;
              await loadStudyRecommendations();
            },
    );
  }

  int _uxRecommendationRequestVersion = 0;

  Future<void> loadStudyRecommendations() async {
    if (!mounted) return;
    final requestVersion = ++_uxRecommendationRequestVersion;
    try {
      final goal = await StudyTimetableService.readAppliedGoal();
      if (!mounted || requestVersion != _uxRecommendationRequestVersion) return;
      final response = await StudyTimetableService.recommendationPreview(
        goal,
      ).timeout(const Duration(seconds: 20));
      final result = StudyTimetableService.recommendationRows(response);

      if (!mounted || requestVersion != _uxRecommendationRequestVersion) return;

      setState(() {
        studyRecommendations = result;
        _plannerAppliedGoal = goal;
        recommendationError = null;
      });
    } catch (e) {
      if (!mounted || requestVersion != _uxRecommendationRequestVersion) return;

      setState(() {
        recommendationError = e.toString();
        _plannerAppliedGoal = null;
      });
    }
  }

  Future<void> openPersonalisedRescheduling(
    Map<String, dynamic> session,
  ) async {
    if (isPreview || saving) {
      message('Please confirm your timetable first.');
      return;
    }

    DateTime? examDate;
    for (final course in courses) {
      if (courseId(course) == courseId(session)) {
        examDate = DateTime.tryParse(course['ExamDate']?.toString() ?? '');
        break;
      }
    }
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PersonalisedReschedulePage(
          session: {...session, 'CourseName': recoveryCourseName(session)},
          examDate: examDate,
          existingSessions: sessions
              .map((s) => Map<String, dynamic>.from(s))
              .toList(),
        ),
      ),
    );

    if (!mounted) return;

    if (changed == true) {
      FastApiCache.clear();
      await loadSavedPeriod();
      if (!mounted) return;
      message('Study session rescheduled successfully.');
    }
  }

  
  DateTime? focusScheduleTime(Map<String, dynamic> session, String field) {
    final date = session['ScheduledDate']?.toString();
    final clock = session[field]?.toString();

    if (date == null || clock == null) return null;

    return DateTime.tryParse('${date}T$clock');
  }

  bool focusBeforeStart(Map<String, dynamic> session) {
    final start = focusScheduleTime(session, 'StartTime');
    return start == null || DateTime.now().isBefore(start);
  }

  // The displayed end minute is inclusive for entry, not extra study credit.
  DateTime? focusEntryDeadline(Map<String, dynamic> session) {
    final end = focusScheduleTime(session, 'EndTime');
    if (end == null) return null;
    final minute = end.subtract(
      Duration(
        seconds: end.second,
        milliseconds: end.millisecond,
        microseconds: end.microsecond,
      ),
    );
    return minute.add(const Duration(minutes: 1));
  }

  bool focusAfterEnd(Map<String, dynamic> session) {
    final deadline = focusEntryDeadline(session);
    return deadline == null || !DateTime.now().isBefore(deadline);
  }

  Future<void> openFocusSession(Map<String, dynamic> session) async {
    final status = session['Status']?.toString() ?? 'Planned';

    if (status == 'Missed' || status == 'Completed') {
      message(
        'This session cannot start Focus. '
        'Please reschedule the Missed session.',
      );
      return;
    }

    if (focusBeforeStart(session)) {
      message(
        'Focus is locked until the scheduled start time. '
        'Use Edit Date / Time to study earlier.',
      );
      return;
    }

    if (focusAfterEnd(session)) {
      message(
        'This study time has ended. '
        'Refresh the timetable and reschedule the Missed session.',
      );
      return;
    }

    if (isPreview || saving) {
      message('Please confirm your timetable first.');
      return;
    }

    final sessionId = int.tryParse('${session['SessionID'] ?? ''}');

    if (sessionId == null) {
      message('Session ID missing.');
      return;
    }

    final duration = sessionDuration(session);

    if (duration <= 0) {
      message('Invalid session duration.');
      return;
    }

    final completed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => FocusSessionPage(
          sessionId: sessionId,
          courseName: recoveryCourseName(session),
          durationMinutes: duration,
          entryDeadline: focusEntryDeadline(session),
        ),
      ),
    );

    if (!mounted) return;

    await refreshFocusProgress();

    if (!mounted) return;

    if (completed == true) {
      await loadSavedPeriod();
      if (!mounted) return;
      await loadStudyRecommendations();
      if (!mounted) return;
      message('Study session completed successfully.');
    }
  }

  // =========================================================
  // LOAD DATA
  // =========================================================

  // Load the essential timetable and course metadata concurrently.
  // Academic assessments and recommendations are optional page enhancements:
  // they must not keep the entire timetable behind a spinner.
  Future<void> loadData() async {
    if (!mounted) return;

    setState(() {
      loading = true;
      error = null;
    });

    // These methods already catch errors and maintain their own UI state.
    // Run them in the background without delaying the calendar display.
    unawaited(loadAutomaticAssessment());
    unawaited(loadStudyRecommendations());

    try {
      await Future.wait<void>([
        () async {
          final result = await StudyTimetableService.myPlanningCourses()
              .timeout(const Duration(seconds: 20));
          if (!mounted) return;

          for (final course in result) {
            final id = courseId(course);
            riskInputs.putIfAbsent(id, () => 'Medium');
            hourInputs.putIfAbsent(id, () => 3);
          }

          setState(() => courses = result);
        }(),
        loadSavedPeriod(showLoading: false),
      ]);
    } catch (e) {
      if (!mounted) return;
      setState(() => error = 'Unable to load timetable data: $e');
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  // The calendar can also be loaded in the background while course metadata
  // is fetched. Other callers retain their original full-screen loader.
  Future<Set<String>> _loadRecoveredIds() async {
    try {
      final response = await EnrollmentService.request(
        'GET',
        '/study-recovery/calendar-links',
      );
      final raw = response['RecoveredIds'];
      return raw is List ? raw.map((id) => id.toString()).toSet() : <String>{};
    } catch (e) {
      debugPrint('Recovery link lookup: $e');
      return <String>{};
    }
  }

  List<Map<String, dynamic>> _calendarRows(
    List<Map<String, dynamic>> rows,
    Set<String> recovered,
  ) {
    return rows
        .where(
          (row) =>
              row['Status'] != 'Missed' ||
              !recovered.contains(row['SessionID'].toString()),
        )
        .map((row) {
          if (row['Status'] == 'Planned' && row['RescheduledFromID'] != null) {
            return {...row, 'Status': 'Rescheduled'};
          }
          return row;
        })
        .toList();
  }

  Future<void> loadSavedPeriod({bool showLoading = true}) async {
    if (!mounted) return;
    final loadVersion = ++_periodLoadVersion;
    final linksFuture = _loadRecoveredIds();

    if (showLoading) {
      setState(() {
        loading = true;
        error = null;
      });
    }

    try {
      if (view == TimetableView.month) {
        final first = DateTime(selectedDate.year, selectedDate.month, 1);
        final last = DateTime(selectedDate.year, selectedDate.month + 1, 0);
        final weeks = <DateTime>[];
        DateTime cursor = mondayOf(first);
        final endMonday = mondayOf(last);

        while (!cursor.isAfter(endMonday)) {
          weeks.add(cursor);
          cursor = cursor.add(const Duration(days: 7));
        }

        final results = await Future.wait(
          weeks.map((week) => StudyTimetableService.getWeek(dateKey(week))),
        ).timeout(const Duration(seconds: 20));

        final all = <Map<String, dynamic>>[];
        for (final result in results) {
          all.addAll(decodeSessions(result['Sessions']));
        }

        final links = await linksFuture;
        if (!mounted || loadVersion != _periodLoadVersion) return;
        setState(() {
          monthSessions = _calendarRows(all, links);
          sessions = [];
          isPreview = false;
          if (showLoading) loading = false;
        });
        unawaited(refreshFocusProgress());
      } else {
        final result = await StudyTimetableService.getWeek(
          dateKey(weekStart),
        ).timeout(const Duration(seconds: 20));

        final links = await linksFuture;
        if (!mounted || loadVersion != _periodLoadVersion) return;
        setState(() {
          sessions = _calendarRows(decodeSessions(result['Sessions']), links);
          monthSessions = [];
          isPreview = false;
          if (showLoading) loading = false;
        });
        unawaited(refreshFocusProgress());
      }
    } catch (e) {
      if (!mounted || loadVersion != _periodLoadVersion) return;
      setState(() {
        if (showLoading) loading = false;
        error = 'Unable to load saved timetable: $e';
      });
    }
  }

  // =========================================================
  // NAVIGATION
  // =========================================================

  Future<bool> discardPreviewIfNeeded() async {
    if (!isPreview) return true;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Discard preview?'),
        content: Text('Your unconfirmed timetable changes will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Discard'),
          ),
        ],
      ),
    );

    return result == true;
  }

  Future<void> changeDate(DateTime date) async {
    if (saving || generating) return;
    if (isPreview && mondayOf(date) == weekStart) {
      if (!mounted) return;
      setState(() {
        selectedDate = DateUtils.dateOnly(date);
        draggingIndex = null;
      });
      return;
    }
    if (!await discardPreviewIfNeeded()) return;
    if (!mounted) return;

    setState(() {
      selectedDate = date;

      draggingIndex = null;
    });

    await loadSavedPeriod();
  }

  Future<void> changeView(TimetableView next) async {
    if (saving || generating || next == view) return;

    if (isPreview && next == TimetableView.month) {
      message('Confirm or cancel the preview first.');
      return;
    }

    setState(() {
      view = next;

      draggingIndex = null;
    });

    if (!isPreview) {
      await loadSavedPeriod();
    }
  }

  Future<void> movePeriod(int direction) async {
    DateTime next;

    switch (view) {
      case TimetableView.day:
        next = selectedDate.add(Duration(days: direction));
        break;
      case TimetableView.week:
        next = selectedDate.add(Duration(days: direction * 7));
        break;
      case TimetableView.month:
        next = DateTime(selectedDate.year, selectedDate.month + direction, 1);
        break;
    }

    await changeDate(next);
  }

  // =========================================================
  // GENERATE TIMETABLE
  // =========================================================

  List<Map<String, dynamic>> freeSlots() {
    return smartPlanOptions?.freeSlots ?? [];
  }

  

  Future<Set<int>?> selectPlanningCourses() async {
    final eligible = courses.where((course) {
      final id = courseId(course);

      return hasUsableAssessment(id) ||
          assessmentFor(id)?['PlanningMode'] == 'Initial';
    }).toList();

    if (eligible.isEmpty) {
      AppPopup.show(
        context,
        title: 'No eligible courses',
        message:
            'Enrol in a course with valid credit hours to generate a study plan.',
        type: AppPopupType.warning,
      );

      return null;
    }

    final selected = eligible.map(courseId).toSet();

    return showDialog<Set<int>>(
      context: context,

      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, update) {
            return AlertDialog(
              title: Row(
                children: [
                  const Expanded(child: Text('Select Courses')),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),

              content: SizedBox(
                width: 340,

                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Choose the courses to include '
                        'in your study timetable.',
                      ),

                      const SizedBox(height: 12),

                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,

                        title: const Text(
                          'Select All Courses',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),

                        value: selected.length == eligible.length,

                        onChanged: (value) {
                          update(() {
                            selected.clear();

                            if (value == true) {
                              selected.addAll(eligible.map(courseId));
                            }
                          });
                        },
                      ),

                      const Divider(),

                      for (final course in eligible)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,

                          title: Text(
                            course['CourseName']?.toString() ??
                                recoveryCourseName({
                                  'StudentCourseID': courseId(course),
                                }),
                          ),

                          subtitle: Text(
                            hasUsableAssessment(courseId(course))
                                ? '${effectiveRisk(courseId(course))} Risk'
                                : 'Risk pending',
                          ),

                          value: selected.contains(courseId(course)),

                          onChanged: (value) {
                            update(() {
                              if (value == true) {
                                selected.add(courseId(course));
                              } else {
                                selected.remove(courseId(course));
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),

                FilledButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, selected),

                  child: Text('Continue (${selected.length})'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ========================================
  // ADD STUDY SESSION
  // ========================================

  Future<void> addStudySession() async {
    if (saving || generating || isPreview) return;

    if (courses.isEmpty) {
      message('Please enrol in a course first.');
      return;
    }

    int selectedCourse = courseId(courses.first);

    final now = DateTime.now();

    DateTime day = DateUtils.dateOnly(now);

    int start = ((now.hour * 60 + now.minute) ~/ 30 + 1) * 30;

    if (start >= 1320) {
      day = day.add(const Duration(days: 1));
      start = 540;
    }

    int duration = 60;

    final result = await showDialog<bool>(
      context: context,

      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, update) {
            final colors = Theme.of(context).colorScheme;

            return AlertDialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 20,
              ),
              contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Add Study Session',
                      style: TextStyle(fontSize: 20),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),

              content: SizedBox(
                width: 360,

                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      DropdownButtonFormField<int>(
                        initialValue: selectedCourse,
                        isExpanded: true,

                        decoration: const InputDecoration(
                          labelText: 'Course',
                          border: OutlineInputBorder(),
                        ),

                        items: courses
                            .map(
                              (course) => DropdownMenuItem<int>(
                                value: courseId(course),
                                child: Text(
                                  recoveryCourseName({
                                    'StudentCourseID': courseId(course),
                                  }),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),

                        onChanged: (value) {
                          if (value != null) {
                            update(() => selectedCourse = value);
                          }
                        },
                      ),

                      const SizedBox(height: 10),

                      const Text('Study Date'),

                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.calendar_month_outlined),

                        label: Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatMediumDate(day),
                        ),

                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: day,
                            firstDate: DateUtils.dateOnly(DateTime.now()),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );

                          if (picked != null && context.mounted) {
                            update(() => day = picked);
                          }
                        },
                      ),

                      const SizedBox(height: 10),

                      const Text('Start Time'),

                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.schedule),

                        label: Text(
                          TimeOfDay(
                            hour: start ~/ 60,
                            minute: start % 60,
                          ).format(context),
                        ),

                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(
                              hour: start ~/ 60,
                              minute: start % 60,
                            ),
                            initialEntryMode: TimePickerEntryMode.input,
                          );

                          if (picked != null && context.mounted) {
                            update(() {
                              start = picked.hour * 60 + picked.minute;
                            });
                          }
                        },
                      ),

                      const SizedBox(height: 10),

                      const Text('Study Duration'),

                      Wrap(
                        spacing: 7,
                        runSpacing: 7,

                        children: [
                          for (final value in [30, 45, 60, 90, 120])
                            ChoiceChip(
                              label: Text('$value min'),
                              selected: duration == value,
                              onSelected: (_) {
                                update(() => duration = value);
                              },
                            ),
                        ],
                      ),

                      const SizedBox(height: 10),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),

                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),

                        child: Text(
                          start + duration < 1440
                              ? '${clock(start)} - '
                                    '${clock(start + duration)}'
                              : 'Choose an earlier start time',

                          style: TextStyle(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),

                FilledButton(
                  onPressed: start + duration >= 1440
                      ? null
                      : () => Navigator.pop(dialogContext, true),

                  child: const Text('Add Session'),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || result != true) return;

    final startDate = DateTime(
      day.year,
      day.month,
      day.day,
      start ~/ 60,
      start % 60,
    );

    final endDate = startDate.add(Duration(minutes: duration));

    if (!startDate.isAfter(DateTime.now())) {
      AppPopup.show(
        context,
        title: 'Time unavailable',
        message: 'Choose a future study time.',
        type: AppPopupType.warning,
      );

      return;
    }

    for (final course in courses) {
      if (courseId(course) != selectedCourse) continue;

      final exam = DateTime.tryParse(course['ExamDate']?.toString() ?? '');

      if (exam != null && !day.isBefore(DateUtils.dateOnly(exam))) {
        AppPopup.show(
          context,
          title: 'Exam deadline',
          message: 'Choose a study date before the examination.',
          type: AppPopupType.warning,
        );

        return;
      }
    }

    setState(() => saving = true);

    try {
      FastApiCache.clear();

      final week = await StudyTimetableService.getWeek(dateKey(mondayOf(day)));

      if (!mounted) return;

      final rows = week['Sessions'] is List
          ? week['Sessions'] as List
          : <dynamic>[];

      final conflict = _savedSessionConflict(rows, startDate, endDate);

      if (conflict != null) {
        _showTimeConflictPopup(conflict);
        return;
      }

      await StudyTimetableService.appendPlan(
        weekStartDate: dateKey(mondayOf(day)),

        sessions: [
          <String, dynamic>{
            'student_course_id': selectedCourse,
            'scheduled_date': dateKey(day),
            'start_time': clock(start),
            'end_time': clock(start + duration),
          },
        ],
      );

      if (!mounted) return;

      FastApiCache.clear();

      setState(() {
        selectedDate = day;
        view = TimetableView.day;
      });

      await loadSavedPeriod();

      if (!mounted) return;

      AppPopup.show(
        context,
        title: 'Study session added',
        message:
            '${recoveryCourseName({'StudentCourseID': selectedCourse})}\n'
            '${dateKey(day)} '
            '${clock(start)} - ${clock(start + duration)}',
        type: AppPopupType.success,
      );
    } catch (e) {
      debugPrint('Add Session API error: $e');
      if (mounted) {
        AppPopup.show(
          context,
          title: 'Unable to add session',
          message:
              'Unable to add this session. '
              'Please check your study time and try again.',
          type: AppPopupType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  // ========================================
  // AUTO ADJUST ALL - CURRENT PERIOD
  // ========================================

  
  Future<List<Map<String, dynamic>>?> _previewAndConfirmRecovery(
    List<Map<String, dynamic>> originals,
  ) async {
    if (!mounted || saving || isPreview) return null;
    List<Map<String, dynamic>> proposals;
    setState(() => saving = true);
    try {
      final response = await EnrollmentService.request(
        'POST',
        '/study-recovery/preview',
        body: {
          'session_ids': originals
              .map((row) => int.parse('${row['SessionID']}'))
              .toList(),
        },
      );
      proposals = decodeSessions(response['Proposals']);
    } catch (e) {
      if (mounted) message('Unable to preview recovery: $e');
      return null;
    } finally {
      if (mounted) setState(() => saving = false);
    }
    if (!mounted) return null;
    final selectable = proposals.where((p) => p['suggestion'] is Map).toList();
    final selected = selectable
        .map((p) => '${p['original']['SessionID']}')
        .toSet();
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) {
          final colors = Theme.of(context).colorScheme;
          return FractionallySizedBox(
            heightFactor: .88,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Confirm Auto Adjust',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(sheetContext, false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Text(
                    'Review the suggested times. Only selected sessions will be rescheduled.',
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Select All (${selected.length}/${selectable.length})',
                    ),
                    value:
                        selectable.isNotEmpty &&
                        selected.length == selectable.length,
                    onChanged: selectable.isEmpty
                        ? null
                        : (value) => update(() {
                            selected.clear();
                            if (value == true) {
                              selected.addAll(
                                selectable.map(
                                  (p) => '${p['original']['SessionID']}',
                                ),
                              );
                            }
                          }),
                  ),
                  Expanded(
                    child: ListView.separated(
                      itemCount: proposals.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final p = proposals[index];
                        final original = Map<String, dynamic>.from(
                          p['original'] as Map,
                        );
                        final raw = p['suggestion'];
                        final next = raw is Map
                            ? Map<String, dynamic>.from(raw)
                            : null;
                        final id = '${original['SessionID']}';
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Checkbox(
                                      value: selected.contains(id),
                                      onChanged: next == null
                                          ? null
                                          : (value) => update(() {
                                              if (value == true) {
                                                selected.add(id);
                                              } else {
                                                selected.remove(id);
                                              }
                                            }),
                                    ),
                                    Expanded(
                                      child: Text(
                                        recoveryCourseName(original),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  'Original session',
                                  style: TextStyle(color: colors.error),
                                ),
                                Text(recoverySlotText(original)),
                                if (next != null) ...[
                                  const SizedBox(height: 8),
                                  Icon(
                                    Icons.arrow_downward_rounded,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: colors.primaryContainer,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Suggested new session',
                                          style: TextStyle(
                                            color: colors.onPrimaryContainer,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          recoverySlotText(next),
                                          style: TextStyle(
                                            color: colors.onPrimaryContainer,
                                          ),
                                        ),
                                        Text(
                                          '${next['RemainingMinutes']} min remaining · ${next['RiskLevel']} risk',
                                          style: TextStyle(
                                            color: colors.onPrimaryContainer,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    '${p['message'] ?? 'No suitable time found.'}',
                                    style: TextStyle(color: colors.error),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Exam deadlines, breaks and weekly study limits are checked.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.pop(sheetContext, true),
                          child: Text('Confirm (${selected.length})'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || confirmed != true || selected.isEmpty) return null;
    setState(() => saving = true);
    try {
      final response = await EnrollmentService.request(
        'POST',
        '/study-recovery/confirm',
        body: {
          'selections': selectable
              .where((p) => selected.contains('${p['original']['SessionID']}'))
              .map((p) {
                final original = p['original'] as Map;
                final next = p['suggestion'] as Map;
                return {
                  'session_id': original['SessionID'],
                  'scheduled_date': next['ScheduledDate'],
                  'start_time': next['StartTime'],
                  'end_time': next['EndTime'],
                  'studied_seconds': original['StudiedSeconds'],
                };
              })
              .toList(),
        },
      );
      return decodeSessions(response['Results']);
    } catch (e) {
      if (mounted) message('Unable to confirm recovery. Refresh and retry: $e');
      return null;
    } finally {
      FastApiCache.clear();
      if (mounted) {
        await loadSavedPeriod();
      }
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> autoAdjustAllMissed() async {
    if (saving || generating || isPreview) return;

    final scope = DateUtils.dateOnly(selectedDate);
    final scopeStart = view == TimetableView.month
        ? DateTime(scope.year, scope.month, 1)
        : view == TimetableView.week
        ? mondayOf(scope)
        : scope;
    final scopeEnd = view == TimetableView.month
        ? DateTime(scope.year, scope.month + 1, 0)
        : scopeStart.add(Duration(days: view == TimetableView.week ? 6 : 0));
    final missed = <Map<String, dynamic>>[];
    int alreadyRecovered = 0;
    setState(() => saving = true);
    try {
      FastApiCache.clear();
      final response = await EnrollmentService.request(
        'GET',
        '/study-recovery/period',
        query: {
          'start_date': dateKey(scopeStart),
          'end_date': dateKey(scopeEnd),
        },
      );
      missed.addAll(decodeSessions(response['Sessions']));
      alreadyRecovered =
          int.tryParse(response['AlreadyRecoveredCount'].toString()) ?? 0;
    } catch (e) {
      if (mounted) {
        AppPopup.show(
          context,
          title: 'Unable to load missed sessions',
          message: 'Please refresh and retry.',
          type: AppPopupType.error,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => saving = false);
    }
    if (!mounted) return;
    if (missed.isEmpty) {
      AppPopup.show(
        context,
        title: 'No pending missed sessions',
        message:
            'No pending missed sessions in this period. $alreadyRecovered already rescheduled.',
        type: AppPopupType.info,
      );
      return;
    }
    final results = await _previewAndConfirmRecovery(missed);
    if (!mounted || results == null || results.isEmpty) return;

    final successes = results.where((row) => row['success'] == true).length;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,

      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;

        return FractionallySizedBox(
          heightFactor: 0.80,

          child: SafeArea(
            top: false,

            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Recovery Results',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),

                      IconButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),

                          decoration: BoxDecoration(
                            color: Colors.green.withAlpha(22),
                            borderRadius: BorderRadius.circular(12),
                          ),

                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$successes',
                                style: const TextStyle(
                                  color: Colors.green,
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Text('Rescheduled'),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(width: 10),

                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),

                          decoration: BoxDecoration(
                            color: Colors.orange.withAlpha(22),
                            borderRadius: BorderRadius.circular(12),
                          ),

                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${results.length - successes}',
                                style: const TextStyle(
                                  color: Colors.orange,
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Text('Need attention'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 12),

                      itemCount: results.length,

                      separatorBuilder: (_, _) => const Divider(height: 12),

                      itemBuilder: (_, index) {
                        final item = results[index];

                        final original =
                            item['original'] as Map<String, dynamic>;

                        final success = item['success'] == true;

                        return ListTile(
                          contentPadding: EdgeInsets.zero,

                          leading: Icon(
                            success
                                ? Icons.check_circle_outline
                                : Icons.info_outline,

                            color: success ? Colors.green : Colors.orange,
                          ),

                          title: Text(recoveryCourseName(original)),

                          subtitle: Text(
                            success
                                ? recoverySlotText(
                                    Map<String, dynamic>.from(
                                      item['replacement'] as Map,
                                    ),
                                  )
                                : '${original['ScheduledDate']}\n'
                                      '${item['message'] ?? 'No suitable slot'}',
                          ),

                          trailing: success
                              ? const Icon(Icons.chevron_right)
                              : null,

                          onTap: success
                              ? () async {
                                  if (!mounted) return;
                                  await showRecoveryResult(
                                    original,
                                    Map<String, dynamic>.from(
                                      item['replacement'] as Map,
                                    ),
                                    onExitResults: () {
                                      if (sheetContext.mounted &&
                                          ModalRoute.of(
                                                sheetContext,
                                              )?.isCurrent ==
                                              true) {
                                        Navigator.pop(sheetContext);
                                      }
                                    },
                                  );
                                }
                              : null,
                        );
                      },
                    ),
                  ),

                  const Divider(),

                  SizedBox(
                    width: double.infinity,

                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        minimumSize: const Size(0, 48),
                      ),

                      onPressed: () => Navigator.pop(sheetContext),

                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> showPlannerActions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,

      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: [
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: const Text('Add Study Session'),
                subtitle: const Text('Choose your own course and study time'),
                onTap: () => Navigator.pop(sheetContext, 'add'),
              ),

              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: const Text('Auto Adjust All'),
                subtitle: const Text('Recover eligible missed sessions'),
                onTap: () => Navigator.pop(sheetContext, 'recover'),
              ),

              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );

    if (!mounted) return;

    if (action == 'add') {
      await addStudySession();
    }

    if (action == 'recover') {
      await autoAdjustAllMissed();
    }
  }

  Future<void> generateTimetable() async {
    if (generating || saving || loading) return;

    if (courses.isEmpty) {
      message('Please enroll in courses first.');
      return;
    }

    if (smartPlanOptions == null) {
      message('Please configure your study availability first.');
      return;
    }

    final selectedPlanningCourses =
        _selectedPlanningCourseIds ?? courses.map(courseId).toSet();

    final generatedWeek = smartPlanOptions!.weekStart;

    final slots = freeSlots();

    if (slots.isEmpty) {
      message('No available study slots selected.');
      return;
    }

    setState(() {
      generating = true;
      error = null;
    });

    try {
      // Reject overlapping availability before generating.
      final savedWeek = await StudyTimetableService.getWeek(
        dateKey(smartPlanOptions!.weekStart),
      );

      if (!mounted) return;

      final existingSessions = savedWeek['Sessions'] is List
          ? savedWeek['Sessions'] as List
          : <dynamic>[];

      for (final slot in slots) {
        final start = DateTime.tryParse(slot['start']?.toString() ?? '');
        final end = DateTime.tryParse(slot['end']?.toString() ?? '');

        if (start == null || end == null) {
          throw const FormatException('Invalid study availability time.');
        }

        final conflict = _savedSessionConflict(existingSessions, start, end);

        if (conflict != null) {
          _showTimeConflictPopup(conflict);
          return;
        }
      }

      // Portfolio Section 4.7.5:
      // Backend automatically calculates academic priority,
      // recommended study hours and timetable allocation.
      final result = await StudyTimetableService.generateAutomaticPreview(
        freeSlots: slots,
        selectedCourseIds: selectedPlanningCourses,
        preferredDurationMinutes: smartPlanOptions!.durationMinutes,
        breakMinutes: smartPlanOptions!.breakMinutes,
        weeklyCapacityHours: smartPlanOptions!.capacityHours,
      );

      if (!mounted) return;

      final rawSessions = result['Sessions'];

      if (rawSessions is! List) {
        throw const FormatException(
          'Automatic preview response is missing Sessions.',
        );
      }

      final generatedSessions = decodeSessions(rawSessions);
      final unallocated = result['UnallocatedHours'];
      final remainingHours = unallocated is Map
          ? unallocated.values.fold<double>(
              0,
              (sum, value) => sum + (double.tryParse(value.toString()) ?? 0),
            )
          : 0.0;

      if (generatedSessions.any(
        (row) => !selectedPlanningCourses.contains(courseId(row)),
      )) {
        throw const FormatException(
          'The generated plan contains unselected courses.',
        );
      }

      for (final generated in generatedSessions) {
        final start = DateTime.tryParse(
          '${generated['ScheduledDate']}T'
          '${generated['StartTime']}',
        );
        final end = DateTime.tryParse(
          '${generated['ScheduledDate']}T'
          '${generated['EndTime']}',
        );

        if (start == null || end == null) {
          throw const FormatException('Invalid generated session.');
        }

        final withinAvailability = slots.any((slot) {
          final availableStart = DateTime.tryParse(slot['start'].toString());

          final availableEnd = DateTime.tryParse(slot['end'].toString());

          return availableStart != null &&
              availableEnd != null &&
              !start.isBefore(availableStart) &&
              !end.isAfter(availableEnd);
        });

        if (!withinAvailability) {
          throw const FormatException(
            'A generated session is outside your selected availability.',
          );
        }

        final conflict = _savedSessionConflict(existingSessions, start, end);

        if (conflict != null) {
          _showTimeConflictPopup(conflict);
          return;
        }
      }

      if (generatedSessions.isEmpty) {
        // Zero new sessions is a valid outcome, not a reason to reopen the wizard.
        // Always display the saved timetable for the requested week.
        final targetsCovered =
            unallocated is Map &&
            unallocated.isEmpty &&
            result['message']?.toString().contains(
                  "already meet this week's suggested study hours",
                ) ==
                true;
        setState(() {
          selectedDate = generatedWeek;
          view = TimetableView.week;
          isPreview = false;
          draggingIndex = null;
        });
        FastApiCache.clear();
        await loadSavedPeriod(showLoading: false);
        if (!mounted) {
          return;
        }
        if (error != null) {
          message(
            'Unable to refresh the saved timetable. Please pull down to retry.',
          );
          return;
        }
        if (targetsCovered) {
          AppPopup.show(
            context,
            title: 'Weekly study target covered',
            message:
                'Your selected courses already have enough study time for this week. Your saved timetable is unchanged. Choose another week or add a session if you want more study time.',
            type: AppPopupType.success,
          );
        } else {
          message(
            result['message']?.toString() ??
                'No new sessions fit your selected availability. Your saved timetable is unchanged. Try different free time slots.',
          );
        }
        return;
      }

      setState(() {
        sessions = generatedSessions;
        selectedDate = generatedWeek;
        isPreview = true;
        view = TimetableView.day;

        final firstDate = DateTime.tryParse(
          generatedSessions.first['ScheduledDate'].toString(),
        );

        if (firstDate != null) {
          selectedDate = firstDate;
        }

        draggingIndex = null;
      });

      

      if (remainingHours >= 0.5) {
        AppPopup.show(
          context,
          title: 'Study plan partially allocated',
          message:
              '${remainingHours.toStringAsFixed(1)}h of '
              'recommended study time remains unscheduled. '
              'You can confirm this plan or add more '
              'available study time.',
          type: AppPopupType.warning,
        );
      } else {
        AppPopup.show(
          context,
          title: 'Study plan generated successfully',
          message:
              'Your study plan is ready. Review your '
              'sessions and confirm your timetable.',
          type: AppPopupType.success,
        );
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
      });

      message('Unable to generate timetable: $e');
    } finally {
      if (mounted) {
        setState(() {
          generating = false;
        });
      }
    }
  }

  // =========================================================
  // MOVE AND EDIT STUDY SESSIONS
  // =========================================================

  int editableSessionDuration(Map<String, dynamic> session) {
    final original = sessionDuration(session);

    if (session['Status'] != 'Missed') {
      return original;
    }

    final raw = session['StudiedSeconds'];

    if (raw == null) return 0;

    final studied = int.tryParse(raw.toString());

    if (studied == null || studied < 0) return 0;

    final remaining = original * 60 - studied;

    return remaining <= 0 ? 0 : (remaining / 60).ceil();
  }

  bool canMove(int index, DateTime targetDate, int targetMinutes) {
    if (saving || index < 0 || index >= sessions.length) {
      return false;
    }

    final session = sessions[index];
    final duration = editableSessionDuration(session);
    final end = targetMinutes + duration;

    

    final targetStart = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
      targetMinutes ~/ 60,
      targetMinutes % 60,
    );

    if (!targetStart.isAfter(DateTime.now())) {
      return false;
    }

    for (final course in courses) {
      if (courseId(course) != courseId(session)) continue;

      final exam = DateTime.tryParse(course['ExamDate']?.toString() ?? '');

      if (exam != null &&
          !DateUtils.dateOnly(targetDate).isBefore(DateUtils.dateOnly(exam))) {
        return false;
      }

      break;
    }

    if (duration <= 0 ||
        targetMinutes < firstHour * 60 ||
        end > lastHour * 60) {
      return false;
    }

    if (mondayOf(targetDate) != weekStart) return false;

    final status = session['Status']?.toString() ?? 'Planned';

    if (!isPreview &&
        status != 'Planned' &&
        status != 'Rescheduled' &&
        status != 'Missed') {
      return false;
    }

    for (int i = 0; i < sessions.length; i++) {
      if (i == index) continue;

      final other = sessions[i];

      if (other['Status'] == 'Missed') continue;

      if (other['ScheduledDate'].toString() != dateKey(targetDate)) {
        continue;
      }

      final otherStart = minutes(other['StartTime']);
      final otherEnd = minutes(other['EndTime']);

      if (targetMinutes < otherEnd && end > otherStart) {
        return false;
      }
    }

    return true;
  }

  Future<void> moveSession(int index, DateTime date, int start) async {
    if (!canMove(index, date, start)) {
      message('Time unavailable or another session overlaps.');
      return;
    }

    final original = sessions[index];
    final duration = editableSessionDuration(original);

    final newDate = dateKey(date);
    final newStart = clock(start);
    final newEnd = clock(start + duration);

    if (original['ScheduledDate'].toString() == newDate &&
        minutes(original['StartTime']) == start) {
      return;
    }

    if (isPreview) {
      setState(() {
        sessions[index] = {
          ...original,
          'ScheduledDate': newDate,
          'StartTime': newStart,
          'EndTime': newEnd,
        };
      });

      message('Preview updated. Confirm Plan to save.');
      return;
    }

    final sessionId = int.tryParse(original['SessionID'].toString());

    if (sessionId == null) {
      message('Session ID missing.');
      return;
    }

    setState(() => saving = true);

    try {
      if (original['Status'] == 'Missed') {
        await StudyTimetableService.manualRescheduleMissed(
          sessionId: sessionId,
          scheduledDate: newDate,
          startTime: newStart,
          endTime: newEnd,
        );
      } else {
        await StudyTimetableService.moveSession(
          sessionId: sessionId,
          scheduledDate: newDate,
          startTime: newStart,
          endTime: newEnd,
        );
      }

      if (!mounted) return;

      await loadSavedPeriod();

      if (!mounted) return;
      message('Session saved successfully.');
    } catch (e) {
      if (!mounted) return;
      message('Unable to save session: $e');
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  

  Future<void> _editMissedFutureV5(Map<String, dynamic> session) async {
    final duration = editableSessionDuration(session);
    final id = int.tryParse(session['SessionID'].toString());
    if (id == null || duration <= 0) return;
    DateTime? exam;
    for (final course in courses) {
      if (courseId(course) == courseId(session)) {
        exam = DateTime.tryParse(course['ExamDate']?.toString() ?? '');
        break;
      }
    }
    final today = DateUtils.dateOnly(DateTime.now());

    if (exam != null && !DateUtils.dateOnly(exam).isAfter(today)) {
      AppPopup.show(
        context,
        title: 'Examination date passed',
        message: 'This examination is today or has already passed.',
        type: AppPopupType.warning,
      );
      return;
    }

    final last = exam == null
        ? today.add(const Duration(days: 13))
        : DateUtils.dateOnly(exam).subtract(const Duration(days: 1));

    var day = today;
    var start = 9 * 60;
    final now = DateTime.now();
    if (now.hour * 60 + now.minute >= start) {
      start = ((now.hour * 60 + now.minute) ~/ 30 + 1) * 30;
    }
    if (start + duration > 1320 && last.isAfter(today)) {
      day = today.add(const Duration(days: 1));
      start = 480;
    }
    if (start >= 1440) {
      start = 1439;
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) {
          final colors = Theme.of(context).colorScheme;
          final begin = DateTime(
            day.year,
            day.month,
            day.day,
            start ~/ 60,
            start % 60,
          );
          final valid =
              begin.isAfter(DateTime.now()) &&
              start >= 480 &&
              start + duration <= 1320;
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 24,
            ),
            title: const Text(
              'Edit Study Session',
              style: TextStyle(fontSize: 21),
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    recoveryCourseName(session),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text('Duration: $duration minutes'),
                  const SizedBox(height: 16),
                  const Text('Move to date'),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      MaterialLocalizations.of(context).formatMediumDate(day),
                    ),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: today,
                        lastDate: last,
                      );
                      if (picked != null && context.mounted) {
                        update(() {
                          day = picked;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Start time'),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      TimeOfDay(
                        hour: start ~/ 60,
                        minute: start % 60,
                      ).format(context),
                    ),
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: start ~/ 60,
                          minute: start % 60,
                        ),
                        initialEntryMode: TimePickerEntryMode.input,
                      );
                      if (picked != null && context.mounted) {
                        update(() {
                          start = picked.hour * 60 + picked.minute;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    valid
                        ? '${clock(start)} – ${clock(start + duration)}'
                        : 'Choose a future study time between 08:00 and 22:00.',
                    style: TextStyle(
                      color: valid ? colors.primary : colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(ctx, true) : null,
                child: const Text('Save Changes'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || result != true) return;
    setState(() => saving = true);
    Map<String, dynamic>? replacement;
    try {
      final begin = DateTime(
        day.year,
        day.month,
        day.day,
        start ~/ 60,
        start % 60,
      );
      final end = begin.add(Duration(minutes: duration));
      if (!begin.isAfter(DateTime.now())) {
        throw StateError('This study time has passed.');
      }
      FastApiCache.clear();
      final history = await EnrollmentService.request(
        'GET',
        '/session-progress/history',
        query: {'start_date': dateKey(day), 'end_date': dateKey(day)},
      );
      final rows = history['Sessions'];
      if (rows is! List) {
        throw const FormatException(
          'Unable to verify the destination timetable.',
        );
      }
      final conflict = _savedSessionConflict(rows, begin, end);
      if (conflict != null) {
        if (mounted) _showTimeConflictPopup(conflict);
        return;
      }
      final saved = await StudyTimetableService.manualRescheduleMissed(
        sessionId: id,
        scheduledDate: dateKey(day),
        startTime: clock(start),
        endTime: clock(start + duration),
      );
      if (saved['NewSession'] is! Map || saved['rescheduled'] != true) {
        throw StateError(
          saved['message']?.toString() ?? 'The replacement was not saved.',
        );
      }
      replacement = Map<String, dynamic>.from(saved['NewSession'] as Map);
      FastApiCache.clear();
      if (mounted) await loadSavedPeriod();
    } catch (e) {
      if (mounted) {
        AppPopup.show(
          context,
          title: 'Unable to save session',
          message: e.toString(),
          type: AppPopupType.warning,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
    if (mounted && replacement != null) {
      await showRecoveryResult(session, replacement);
    }
  }

  Future<void> editSession(Map<String, dynamic> session) async {
    if (saving) return;
    if (session['Status'] == 'Missed' && session['StudiedSeconds'] == null) {
      final updated = await confirmHistoricalProgress(session);
      if (!mounted || updated == null) return;
      for (final row in sessions) {
        if (row['SessionID'].toString() == updated['SessionID'].toString()) {
          await editSession(row);
          return;
        }
      }
      return;
    }

    if (session['Status'] == 'Missed') {
      await _editMissedFutureV5(session);
      return;
    }
    final index = sessions.indexOf(session);

    if (index < 0) return;

    final duration = editableSessionDuration(session);

    if (duration <= 0) {
      AppPopup.show(
        context,
        title: 'Unable to edit session',
        message:
            'The remaining study duration cannot be determined from this historical record.',
        type: AppPopupType.warning,
      );

      return;
    }

    if (session['Status'] == 'Completed') {
      AppPopup.show(
        context,
        message: 'Completed sessions cannot be edited.',
        type: AppPopupType.warning,
      );

      return;
    }

    final today = DateUtils.dateOnly(DateTime.now());

    DateTime lastDate = weekStart.add(const Duration(days: 6));

    for (final course in courses) {
      if (courseId(course) != courseId(session)) {
        continue;
      }

      final exam = DateTime.tryParse(course['ExamDate']?.toString() ?? '');

      if (exam != null) {
        final deadline = DateUtils.dateOnly(
          exam,
        ).subtract(const Duration(days: 1));

        if (deadline.isBefore(lastDate)) {
          lastDate = deadline;
        }
      }

      break;
    }

    List<int> availableTimes(DateTime date) {
      final options = <int>[];

      for (
        int minute = firstHour * 60;
        minute + duration <= lastHour * 60;
        minute += 30
      ) {
        final start = DateTime(
          date.year,
          date.month,
          date.day,
          minute ~/ 60,
          minute % 60,
        );

        if (!start.isAfter(DateTime.now())) continue;

        if (canMove(index, date, minute)) {
          options.add(minute);
        }
      }

      return options;
    }

    final availableDates = <DateTime>[];

    for (
      DateTime day = today;
      !day.isAfter(lastDate);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      if (availableTimes(day).isNotEmpty) {
        availableDates.add(day);
      }
    }

    if (availableDates.isEmpty) {
      AppPopup.show(
        context,
        title: 'No available time',
        message:
            'There is no suitable future study time '
            'in this timetable week.',
        type: AppPopupType.warning,
      );

      return;
    }

    DateTime chosenDate = availableDates.first;

    int chosenStart = availableTimes(chosenDate).first;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,

      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, updateDialog) {
            final times = availableTimes(chosenDate);

            if (canMove(index, chosenDate, chosenStart) &&
                !times.contains(chosenStart)) {
              times.add(chosenStart);
              times.sort();
            }

            final colors = Theme.of(context).colorScheme;

            return AlertDialog(
              title: Row(
                children: [
                  const Expanded(child: Text('Edit Study Session')),

                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),

              content: SingleChildScrollView(
                child: SizedBox(
                  width: 320,

                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      Text(
                        recoveryCourseName(session),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text('Duration: $duration minutes'),

                      const SizedBox(height: 20),

                      DropdownButtonFormField<DateTime>(
                        initialValue: chosenDate,
                        isExpanded: true,

                        decoration: const InputDecoration(
                          labelText: 'Move to date',
                          border: OutlineInputBorder(),
                        ),

                        items: availableDates
                            .map(
                              (date) => DropdownMenuItem(
                                value: date,
                                child: Text(
                                  MaterialLocalizations.of(
                                    context,
                                  ).formatMediumDate(date),
                                ),
                              ),
                            )
                            .toList(),

                        onChanged: (date) {
                          if (date == null) return;

                          updateDialog(() {
                            chosenDate = date;
                            chosenStart = availableTimes(date).first;
                          });
                        },
                      ),

                      const SizedBox(height: 16),

                      OutlinedButton.icon(
                        icon: const Icon(Icons.schedule_rounded),
                        label: const Text('Choose Custom Time'),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(
                              hour: chosenStart ~/ 60,
                              minute: chosenStart % 60,
                            ),
                            initialEntryMode: TimePickerEntryMode.input,
                            helpText: 'Choose Study Time',
                          );

                          if (!context.mounted || picked == null) return;

                          final minute = picked.hour * 60 + picked.minute;

                          if (!canMove(index, chosenDate, minute)) {
                            AppPopup.show(
                              context,
                              title: 'Time unavailable',
                              message:
                                  'Choose a future time without '
                                  'overlapping another session.',
                              type: AppPopupType.warning,
                            );
                            return;
                          }

                          updateDialog(() {
                            chosenStart = minute;
                          });
                        },
                      ),

                      const SizedBox(height: 12),

                      DropdownButtonFormField<int>(
                        key: ValueKey(chosenDate),

                        initialValue: times.contains(chosenStart)
                            ? chosenStart
                            : null,

                        isExpanded: true,
                        menuMaxHeight: 300,

                        decoration: const InputDecoration(
                          labelText: 'Suggested start times',
                          border: OutlineInputBorder(),
                        ),

                        items: times
                            .map(
                              (minute) => DropdownMenuItem(
                                value: minute,
                                child: Text(
                                  TimeOfDay(
                                    hour: minute ~/ 60,
                                    minute: minute % 60,
                                  ).format(context),
                                ),
                              ),
                            )
                            .toList(),

                        onChanged: (minute) {
                          if (minute == null) return;
                          updateDialog(() => chosenStart = minute);
                        },
                      ),

                      const SizedBox(height: 16),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),

                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),

                        child: Text(
                          'New time: '
                          '${clock(chosenStart)} - '
                          '${clock(chosenStart + duration)}',

                          style: TextStyle(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),

                      Text(
                        'Only available future study times '
                        'are shown.',

                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),

                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                  ),

                  onPressed: times.contains(chosenStart)
                      ? () {
                          if (!canMove(index, chosenDate, chosenStart)) {
                            updateDialog(() {});
                            return;
                          }

                          Navigator.pop(dialogContext, <String, dynamic>{
                            'date': chosenDate,
                            'start': chosenStart,
                          });
                        }
                      : null,

                  child: const Text('Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || result == null) return;

    await moveSession(
      index,
      result['date'] as DateTime,
      result['start'] as int,
    );
  }

  Future<void> confirmPlan() async {
    if (!isPreview || sessions.isEmpty || saving) return;

    setState(() => saving = true);

    try {
      final confirmedWeek = smartPlanOptions!.weekStart;

      final firstDay = DateUtils.dateOnly(confirmedWeek);
      final lastDay = firstDay.add(const Duration(days: 7));

      for (final session in sessions) {
        final scheduled = DateTime.tryParse(
          session['ScheduledDate']?.toString() ?? '',
        );

        if (scheduled == null ||
            scheduled.isBefore(firstDay) ||
            !scheduled.isBefore(lastDay)) {
          throw const FormatException(
            'The preview contains sessions outside '
            'the selected planning week. Generate it again.',
          );
        }
      }

      final payload = sessions.map((session) {
        return <String, dynamic>{
          'student_course_id': courseId(session),
          'scheduled_date': session['ScheduledDate'].toString(),
          'start_time': session['StartTime'].toString(),
          'end_time': session['EndTime'].toString(),
        };
      }).toList();

      final existing = await StudyTimetableService.getWeek(
        dateKey(confirmedWeek),
      );

      if (existing['Timetable'] != null) {
        await StudyTimetableService.appendPlan(
          weekStartDate: dateKey(confirmedWeek),
          sessions: payload,
        );
      } else {
        await StudyTimetableService.confirmPlan(
          weekStartDate: dateKey(confirmedWeek),
          sessions: payload,
        );
      }

      if (!mounted) return;

      FastApiCache.clear();

      setState(() {
        selectedDate = confirmedWeek;
      });

      await loadSavedPeriod();

      if (!mounted) return;
      message('Timetable saved successfully.');
    } catch (e) {
      if (!mounted) return;
      message('Unable to confirm timetable: $e');
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  List<Map<String, dynamic>> sessionsFor(
    DateTime date, {
    bool monthly = false,
  }) {
    final source = monthly ? monthSessions : sessions;
    final key = dateKey(date);

    final replacedIds = source
        .map((row) => row['RescheduledFromID'])
        .where((value) => value != null)
        .map((value) => value.toString())
        .toSet();

    final result = source.where((session) {
      if (session['ScheduledDate'].toString() != key) return false;

      final id = session['SessionID']?.toString() ?? '';
      // include replacements in other weeks.
      if (session['Status'] == 'Missed' &&
          (session['HasRecoveryReplacement'] == true ||
              replacedIds.contains(id))) {
        return false;
      }
      return true;
    }).toList();

    result.sort(
      (a, b) => minutes(a['StartTime']).compareTo(minutes(b['StartTime'])),
    );

    return result;
  }

  // =========================================================
  // STUDY SESSION CARDS
  // =========================================================

  Widget sessionCard(Map<String, dynamic> session, {bool compact = true}) {
    final id = courseId(session);
    final status = session['Status']?.toString() ?? 'Planned';

    final sessionId = int.tryParse(session['SessionID']?.toString() ?? '');

    final saved = sessionId == null ? null : focusProgress[sessionId];

    final targetSeconds = sessionDuration(session) * 60;

    final rowSeconds = int.tryParse('${session['StudiedSeconds']}') ?? 0;
    final cachedSeconds = saved?.studiedSeconds ?? 0;
    final studiedSeconds =
        (rowSeconds > cachedSeconds ? rowSeconds : cachedSeconds).clamp(
          0,
          targetSeconds > 0 ? targetSeconds : 0,
        );

    final remainingSeconds = (targetSeconds - studiedSeconds).clamp(
      0,
      targetSeconds > 0 ? targetSeconds : 0,
    );

    final inProgress =
        (saved?.started == true ||
            session['FocusStarted'] == true ||
            studiedSeconds > 0) &&
        (status == 'Planned' || status == 'Rescheduled') &&
        !sessionExpired(session);

    String timeLabel(int seconds) {
      final h = seconds ~/ 3600;
      final m = (seconds % 3600) ~/ 60;
      final s = seconds % 60;

      return '${two(h)}:${two(m)}:${two(s)}';
    }

    late final Color color;
    late final Color backgroundColor;
    late final IconData statusIcon;

    if (inProgress) {
      color = (Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFBE9BF5)
          : const Color(0xFF8554CB));
      backgroundColor = (Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF30243F)
          : const Color(0xFFF1EAFF));
      statusIcon = Icons.timelapse;
    } else {
      switch (status) {
        case 'Completed':
          color = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF63D394)
              : const Color(0xFF229B59));
          backgroundColor = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF18352A)
              : const Color(0xFFE7F5EC));
          statusIcon = Icons.check_circle_outline;
          break;
        case 'Missed':
          color = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFFFF8585)
              : const Color(0xFFD84C4C));
          backgroundColor = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF3C2228)
              : const Color(0xFFFDE9E9));
          statusIcon = Icons.cancel_outlined;
          break;
        case 'Rescheduled':
          color = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFFF4BE65)
              : const Color(0xFFD99028));
          backgroundColor = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF3B3020)
              : const Color(0xFFFFF2DC));
          statusIcon = Icons.drag_indicator;
          break;
        default:
          color = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF48CBBB)
              : const Color(0xFF009688));
          backgroundColor = (Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF123130)
              : const Color(0xFFE5F3F2));
          statusIcon = Icons.drag_indicator;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final isShort = height.isFinite && height < 65;
        final isVeryShort = height.isFinite && height < 38;

        final titleSize = compact ? 11.0 : 14.0;
        final timeSize = compact ? 9.0 : 11.0;
        final statusSize = compact ? 8.0 : 10.0;

        return Container(
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(9),
            border: Border(left: BorderSide(color: color, width: 4)),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 5 : 10,
                    3,
                    compact ? 20 : 30,
                    3,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: Text(
                          courseTitle(id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: color,
                            fontSize: titleSize,
                            height: 1.0,
                          ),
                        ),
                      ),

                      if (!compact && !isShort)
                        Flexible(
                          child: Text(
                            courseName(id),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, height: 1.0),
                          ),
                        ),

                      if (inProgress && !compact)
                        Flexible(
                          child: Text(
                            'Studied ${timeLabel(studiedSeconds)}  '
                            'Left ${timeLabel(remainingSeconds)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),

                      if (!isVeryShort)
                        Flexible(
                          child: Text(
                            '${clock(minutes(session['StartTime']))}'
                            ' - ${clock(minutes(session['EndTime']))}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: timeSize,
                              height: 1.0,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),

                      if (!isVeryShort)
                        Flexible(
                          child: Text(
                            inProgress
                                ? 'PROCESSING\n'
                                      '${(remainingSeconds + 59) ~/ 60} min left'
                                : status.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: statusSize,
                              height: 1.0,
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              Positioned(
                top: 4,
                right: 4,
                child: Icon(statusIcon, size: compact ? 15 : 18, color: color),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget draggableSession(
    Map<String, dynamic> session,
    int index, {
    bool compact = true,
  }) {
    final card = sessionCard(session, compact: compact);

    final status = session['Status']?.toString() ?? 'Planned';

    final editable =
        isPreview || status == 'Planned' || status == 'Rescheduled';
    // Completed and Missed sessions cannot be dragged,
    // but their action menu must still be accessible.
    if (!editable || saving) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: saving
            ? null
            : () {
                if (isPreview) {
                  editSession(session);
                } else {
                  showSessionActions(session);
                }
              },
        child: card,
      );
    }

    return LongPressDraggable<int>(
      key: ValueKey('drag-${session['SessionID'] ?? index}'),
      data: index,
      maxSimultaneousDrags: 1,
      rootOverlay: true,
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: 130,
          height: 76,
          child: sessionCard(session, compact: false),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.15, child: card),
      onDragStarted: () {
        setState(() => draggingIndex = index);
      },
      onDragEnd: (_) {
        if (mounted) {
          setState(() => draggingIndex = null);
        }
      },
      onDraggableCanceled: (_, _) {
        if (mounted) {
          setState(() => draggingIndex = null);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (isPreview) {
            editSession(session);
          } else {
            showSessionActions(session);
          }
        },
        child: card,
      ),
    );
  }

  Widget dropTarget(DateTime date, int hour, double width) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) =>
          canMove(details.data, date, hour * 60),
      onAcceptWithDetails: (details) {
        moveSession(details.data, date, hour * 60);
      },
      builder: (context, candidates, rejected) {
        final valid = candidates.isNotEmpty;

        return Container(
          width: width,
          height: hourHeight,
          decoration: BoxDecoration(
            color: valid
                ? AppColors.success.withValues(alpha: 0.25)
                : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              right: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: valid
              ? Center(
                  child: Icon(
                    Icons.add_circle_outline,
                    color: AppColors.success,
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget dayColumn(DateTime date, {double width = dayWidth}) {
    final daily = sessionsFor(date);

    final gridHeight = (lastHour - firstHour) * hourHeight;

    return SizedBox(
      width: width,
      height: gridHeight,
      child: Stack(
        children: [
          // Background timetable grid
          Column(
            children: [
              for (int hour = firstHour; hour < lastHour; hour++)
                Container(
                  width: width,
                  height: hourHeight,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF62697A)
                            : Colors.grey.shade200,
                      ),
                      right: BorderSide(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF62697A)
                            : Colors.grey.shade200,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          // Study sessions
          for (final session in daily)
            Positioned(
              top:
                  (minutes(session['StartTime']) - firstHour * 60) /
                  60 *
                  hourHeight,
              left: 3,
              right: 3,
              height: (sessionDuration(session) / 60 * hourHeight).clamp(
                20.0,
                gridHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child:
                    view == TimetableView.week &&
                        (_weekZoom < 0.75 || width < 75)
                    ? compactWeekMarker(session)
                    : draggableSession(
                        session,
                        sessions.indexOf(session),
                        compact: width < 160,
                      ),
              ),
            ),

          // Drag targets shown during dragging
          if (draggingIndex != null &&
              !(view == TimetableView.week && _weekZoom < 0.75))
            Positioned.fill(
              child: Column(
                children: [
                  for (int hour = firstHour; hour < lastHour; hour++)
                    dropTarget(date, hour, width),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget timeLabels() {
    return SizedBox(
      width: 54,
      child: Column(
        children: [
          for (int hour = firstHour; hour < lastHour; hour++)
            SizedBox(
              height: hourHeight,
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${two(hour)}:00',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // =========================================================
  // WEEK VIEW
  // =========================================================

  Color overviewStatusColor(String status) {
    switch (status) {
      case 'Completed':
        return const Color(0xFF229B59);
      case 'Missed':
        return const Color(0xFFD84C4C);
      case 'Processing':
        return const Color(0xFF8554CB);
      case 'Rescheduled':
        return const Color(0xFFD99028);
      default:
        return const Color(0xFF009688);
    }
  }

  Widget weekOverview() {
    final date = dateAt(_overviewDay);
    final daily = sessionsFor(date);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (int i = 0; i < 7; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      final day = dateAt(i);
                      setState(() {
                        selectedDate = day;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 1,
                      ),
                      decoration: BoxDecoration(
                        color: _overviewDay == i
                            ? Theme.of(context).colorScheme.primaryContainer
                            : (Theme.of(context).brightness == Brightness.dark
                                  ? const Color(0xFF242832)
                                  : const Color(0xFFF2F4F8)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _overviewDay == i
                              ? primary
                              : Colors.transparent,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            weekdays[i].substring(0, 1),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            two(dateAt(i).day),
                            style: TextStyle(fontSize: 11),
                          ),
                          SizedBox(height: 7),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: sessionsFor(dateAt(i)).isEmpty
                                  ? Colors.grey.shade300
                                  : primary,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            '${sessionsFor(dateAt(i)).length}',
                            style: TextStyle(fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text(
                '${weekdays[_overviewDay]} · ${dateKey(date)}',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            Text(
              '${daily.length} sessions',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        SizedBox(height: 12),
        if (daily.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: (Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF242832)
                  : const Color(0xFFF2F4F8)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'No study sessions scheduled for this day.',
              textAlign: TextAlign.center,
            ),
          )
        else
          for (final session in daily)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                margin: EdgeInsets.zero,
                color: overviewStatusColor(
                  session['Status']?.toString() ?? 'Planned',
                ).withValues(alpha: 0.09),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => isPreview
                      ? editSession(session)
                      : showSessionActions(session),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 48,
                          decoration: BoxDecoration(
                            color: overviewStatusColor(
                              session['Status']?.toString() ?? 'Planned',
                            ),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                recoveryCourseName(session),
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '${session['StartTime']} – '
                                '${session['EndTime']}',
                                style: TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          (session['Status'] ?? 'Planned')
                              .toString()
                              .toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: overviewStatusColor(
                              session['Status']?.toString() ?? 'Planned',
                            ),
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(Icons.chevron_right, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget weekView() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const labelWidth = 54.0;

        final availableWidth = (constraints.maxWidth - labelWidth).clamp(
          1.0,
          2000.0,
        );

        // At minimum zoom, fit seven columns on screen.
        final fittedWidth = availableWidth / 7;

        // At maximum zoom, preserve readable detailed cards.
        final expandedWidth = fittedWidth > 116.0 ? fittedWidth : 116.0;

        final columnWidth =
            fittedWidth + (expandedWidth - fittedWidth) * _weekZoom;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: labelWidth + columnWidth * 7,
            child: Column(
              children: [
                Row(
                  children: [
                    SizedBox(width: labelWidth),
                    for (int i = 0; i < 7; i++)
                      SizedBox(
                        width: columnWidth,
                        child: Column(
                          children: [
                            Text(
                              weekdays[i],
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            Text(
                              dateKey(dateAt(i)).substring(5),
                              style: TextStyle(
                                fontSize: 10,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    timeLabels(),
                    for (int i = 0; i < 7; i++)
                      dayColumn(dateAt(i), width: columnWidth),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Mini cards are used only when seven columns are fitted.
  // They remain tappable, without unreadable overlapping text.
  Widget compactWeekMarker(Map<String, dynamic> session) {
    final id = int.tryParse(session['SessionID']?.toString() ?? '');

    final status = session['Status']?.toString() ?? 'Planned';

    final isProcessing =
        (id != null && focusProgress[id]?.started == true) &&
        status != 'Completed' &&
        status != 'Missed';

    final effectiveStatus = isProcessing ? 'Processing' : status;
    final color = overviewStatusColor(effectiveStatus);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (isPreview) {
          editSession(session);
        } else {
          showSessionActions(session);
        }
      },
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark
                ? 0.52
                : 0.20,
          ),
          border: Border(left: BorderSide(color: color, width: 3)),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Icon(
          Icons.circle,
          size: 11,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }

  // =========================================================
  // DAY VIEW
  // =========================================================

  Widget dayView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dateKey(selectedDate),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            timeLabels(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return dayColumn(selectedDate, width: constraints.maxWidth);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  // =========================================================
  // MONTH VIEW
  // =========================================================

  Widget monthView() {
    final first = DateTime(selectedDate.year, selectedDate.month, 1);

    final offset = first.weekday - 1;

    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;

    final count = ((offset + daysInMonth + 6) ~/ 7) * 7;

    return Column(
      children: [
        Row(
          children: [
            for (final day in weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    day,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: count,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 0.60,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemBuilder: (context, index) {
            final dayNumber = index - offset + 1;

            if (dayNumber < 1 || dayNumber > daysInMonth) {
              return const SizedBox.shrink();
            }

            final date = DateTime(first.year, first.month, dayNumber);

            final daily = sessionsFor(date, monthly: true);

            return InkWell(
              onTap: () async {
                setState(() {
                  view = TimetableView.day;
                  selectedDate = date;
                });

                await loadSavedPeriod();
              },
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: daily.isEmpty
                      ? Theme.of(context).colorScheme.surfaceContainerLow
                      : primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    

                    final colors = Theme.of(context).colorScheme;

                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topCenter,

                      child: SizedBox(
                        width: constraints.maxWidth,

                        child: Column(
                          mainAxisSize: MainAxisSize.min,

                          children: [
                            Text(
                              '$dayNumber',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurface,
                              ),
                            ),

                            if (daily.isNotEmpty) ...[
                              Text(
                                '${daily.length}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),

                              const SizedBox(height: 3),

                              for (final session in daily.take(3))
                                Container(
                                  height: 3,
                                  margin: const EdgeInsets.only(bottom: 2),
                                  decoration: BoxDecoration(
                                    color: sessionStatusColor(session),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),

                              if (daily.length > 3)
                                Text(
                                  '+${daily.length - 3}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
        SizedBox(height: 12),
        Text(
          'Tap a date to view and edit its sessions.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // =========================================================
  // PREVIEW SUMMARY
  // =========================================================

  Widget previewSummary() {
    final minutes = sessions.fold<int>(
      0,
      (sum, session) => sum + sessionDuration(session),
    );
    final subjects = sessions.map((s) => courseId(s)).toSet().length;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Generated Timetable Preview',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 3),
          Text(
            '${sessions.length} sessions  |  '
            '${(minutes / 60).toStringAsFixed(1)} hours  |  '
            '$subjects subjects',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // EXPLAINABLE RULE-BASED STUDY INSIGHTS
  // =========================================================

  Widget buildStudyInsights() {
    final ready = studyRecommendations
        .where((r) => r['Status'] == 'Ready')
        .toList();

    final incomplete = studyRecommendations
        .where((r) => r['Status'] != 'Ready')
        .toList();

    ready.sort((a, b) {
      final aScore = double.tryParse(a['PriorityScore']?.toString() ?? '') ?? 0;
      final bScore = double.tryParse(b['PriorityScore']?.toString() ?? '') ?? 0;
      return bScore.compareTo(aScore);
    });

    Widget recommendationCard(
      Map<String, dynamic> item, {
      bool featured = false,
    }) {
      final name = item['CourseName']?.toString() ?? 'Course';

      final risk = item['RiskLevel']?.toString() ?? 'Unknown';

      final hours =
          double.tryParse(
            item['SuggestedStudyHours']?.toString() ??
                item['RecommendedHours']?.toString() ??
                '',
          ) ??
          0.0;

      final extraHours =
          double.tryParse(item['AdditionalRecoveryHours']?.toString() ?? '') ??
          0;

      final missedCount =
          int.tryParse(item['MissedSessionCount']?.toString() ?? '') ?? 0;

      final behaviourAvailable = item['BehaviourDataAvailable'] == true;

      final score =
          double.tryParse(item['PriorityScore']?.toString() ?? '') ?? 0;

      final action =
          item['FocusAction']?.toString() ?? 'Review your academic progress.';

      final reasons = item['Reasons'] is List
          ? item['Reasons'] as List
          : <dynamic>[];

      final rules = item['TriggeredRules'] is List
          ? item['TriggeredRules'] as List
          : <dynamic>[];

      final riskColor = switch (risk) {
        'High' => const Color(0xFFD84C4C),
        'Medium' => const Color(0xFFD99028),
        _ => const Color(0xFF229B59),
      };

      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: featured
              ? const Color(0xFF263F83)
              : Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: featured ? const Color(0xFF263F83) : const Color(0xFFE1E7F2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (featured)
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'YOUR NEXT STUDY PRIORITY',
                  style: TextStyle(
                    color: Color(0xFFC9D8FF),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

            Text(
              name,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: featured ? 18 : 15,
                color: featured
                    ? Colors.white
                    : (Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFFE1E8FC)
                          : const Color(0xFF1D315D)),
              ),
            ),

            SizedBox(height: 8),

            if (!featured)
              Text(
                '$risk Risk',
                style: TextStyle(
                  color: riskColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),

            SizedBox(height: 8),

            Text(
              action,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: featured
                    ? const Color(0xFFE4EAFF)
                    : (Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFFBFC9DB)
                          : const Color(0xFF40516D)),
              ),
            ),

            SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${hours.toStringAsFixed(1)}h',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: featured ? Colors.white : primary,
                      ),
                    ),
                    Text(
                      'Weekly study target',
                      style: TextStyle(
                        fontSize: 11,
                        color: featured ? const Color(0xFFCEDBFF) : Colors.grey,
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      score.toStringAsFixed(1),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: featured ? Colors.white : primary,
                      ),
                    ),
                    Text(
                      'Priority score',
                      style: TextStyle(
                        fontSize: 11,
                        color: featured ? const Color(0xFFCEDBFF) : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            if (_plannerAppliedGoal != null &&
                item['GoalAdditionalHours'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'CGPA goal adjustment: +${((double.tryParse(item['GoalAdditionalHours'].toString()) ?? 0) * 60).round()} min',
                  style: TextStyle(
                    fontSize: 12,
                    color: featured
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            if (behaviourAvailable && missedCount > 0)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: featured
                      ? Colors.white.withValues(alpha: 0.08)
                      : (Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF382C20)
                            : const Color(0xFFFFF6E8)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: featured
                            ? const Color(0xFFFFE2A1)
                            : (Theme.of(context).brightness == Brightness.dark
                                  ? const Color(0xFFF0C579)
                                  : const Color(0xFFA46A13)),
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$missedCount missed session${missedCount > 1 ? 's' : ''}',
                            style: TextStyle(
                              color: featured
                                  ? const Color(0xFFFFE2A1)
                                  : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xFFF0C579)
                                        : const Color(0xFFA46A13)),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '+${extraHours.toStringAsFixed(1)}h suggested recovery time',
                            style: TextStyle(
                              color: featured
                                  ? const Color(0xFFFFE2A1)
                                  : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xFFF0C579)
                                        : const Color(0xFFA46A13)),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                iconColor: featured ? Colors.white : primary,
                collapsedIconColor: featured ? Colors.white : primary,
                title: Text(
                  'Why this recommendation?',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: featured ? Colors.white : primary,
                  ),
                ),
                children: [
                  for (final reason in reasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Text(
                              '•',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: featured
                                    ? Colors.white
                                    : (Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFFBFC9DB)
                                          : const Color(0xFF40516D)),
                              ),
                            ),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              reason.toString(),
                              textAlign: TextAlign.left,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: featured
                                    ? Colors.white
                                    : (Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFFBFC9DB)
                                          : const Color(0xFF40516D)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (rules.isNotEmpty)
                    Text(
                      'Rules: ${rules.join(', ')}',
                      style: TextStyle(
                        fontSize: 10,
                        color: featured ? const Color(0xFFCEDBFF) : Colors.grey,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 16),

        Row(
          children: [
            Icon(
              Icons.auto_awesome,
              color: Theme.of(context).colorScheme.primary,
            ),
            SizedBox(width: 9),
            Expanded(
              child: Text(
                'Your Study Insights',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ],
        ),

        SizedBox(height: 5),

        Text(
          'Personalised recommendations for this week',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),

        SizedBox(height: 14),

        if (recommendationError != null)
          Text(
            'Unable to load study recommendations.',
            style: TextStyle(color: AppColors.warning),
          ),

        if (ready.isNotEmpty) ...[
          recommendationCard(ready.first, featured: true),

          for (final item in ready.skip(1)) recommendationCard(item),
        ],

        if (ready.isEmpty && recommendationError == null)
          Text(
            'Complete your academic information '
            'to receive personalised recommendations.',
            style: TextStyle(fontSize: 13),
          ),

        for (final item in incomplete)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF382C20)
                  : const Color(0xFFFFF8EB)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['CourseName']?.toString() ?? 'Course',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                SizedBox(height: 4),
                Text(
                  'Risk assessment pending',
                  style: TextStyle(color: AppColors.warning, fontSize: 12),
                ),
                if (item['MissingData'] is List &&
                    (item['MissingData'] as List).isNotEmpty)
                  Text(
                    'Missing: '
                    '${(item['MissingData'] as List).join(', ')}',
                    style: TextStyle(fontSize: 12),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  // =========================================================
  // AUTOMATIC ACADEMIC ASSESSMENT & RULE-BASED AI UI
  // Project I Portfolio - Sections 4.7.1 and 4.7.2
  // =========================================================

  Widget buildAutomaticPlanningDetails() {
    final readyCount = courses
        .where((course) => hasUsableAssessment(courseId(course)))
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 28),

        Text(
          'Automatic Academic Assessment',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),

        SizedBox(height: 8),

        Text(
          'Academic risk, recommended study hours and '
          'priority are calculated automatically from '
          'your academic information.',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),

        SizedBox(height: 12),

        if (assessmentLoading) LinearProgressIndicator(),

        if (assessmentError != null)
          Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Unable to load academic assessment. '
              'Please refresh your academic information.',
              style: TextStyle(color: AppColors.warning, fontSize: 13),
            ),
          ),

        if (!assessmentLoading)
          for (final course in courses)
            Builder(
              builder: (context) {
                final id = courseId(course);
                final isReady = hasUsableAssessment(id);

                final assessment = assessmentFor(id);

                if (!isReady) {
                  return Card(
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF382C20)
                        : const Color(0xFFFFF8EC)),
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            courseName(id),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),

                          SizedBox(height: 8),

                          Text(
                            'Risk assessment pending',
                            style: TextStyle(
                              color: AppColors.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),

                          SizedBox(height: 5),

                          Text(
                            'You can generate an initial study plan now. '
                            'Add real results and exam dates when available to personalise it.',
                            style: TextStyle(fontSize: 12),
                          ),

                          if (assessment != null &&
                              assessment['MissingData'] is List &&
                              (assessment['MissingData'] as List).isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                'Missing: '
                                '${(assessment['MissingData'] as List).join(', ')}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.warning,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }

                final risk = assessmentValue(
                  assessment!,
                  'RiskLevel',
                  'risk_level',
                ).toString();

                final hoursRaw = assessmentValue(
                  assessment,
                  'RecommendedHours',
                  'recommended_hours',
                );

                final hours = double.tryParse(hoursRaw.toString()) ?? 0.0;

                final priority = automaticPriority(id);

                final riskColor = switch (risk) {
                  'High' => const Color(0xFFD84C4C),
                  'Medium' => const Color(0xFFD99028),
                  _ => const Color(0xFF229B59),
                };

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF202838)
                      : const Color(0xFFF2F6FF)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          courseName(id),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        SizedBox(height: 10),

                        Row(
                          children: [
                            Text(
                              'Risk Level: ',
                              style: TextStyle(fontSize: 13),
                            ),
                            Text(
                              risk,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: riskColor,
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 5),

                        Text(
                          'Recommended Study Hours: '
                          '${hours.toStringAsFixed(1)} h/week',
                          style: TextStyle(fontSize: 13),
                        ),

                        SizedBox(height: 5),

                        Text(
                          'Priority Score: $priority',
                          style: TextStyle(fontSize: 13),
                        ),

                        SizedBox(height: 8),

                        Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              color: AppColors.success,
                              size: 16,
                            ),
                            SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Automatically calculated',
                                style: TextStyle(
                                  color: AppColors.success,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

        if (!assessmentLoading && readyCount == 0)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No courses are ready for automatic '
              'study planning. Please complete the '
              'missing academic information first.',
              style: TextStyle(color: AppColors.warning, fontSize: 13),
            ),
          ),

        SizedBox(height: 14),

        // ===================================================
        // RULE-BASED INTELLIGENT RECOMMENDATIONS
        // ===================================================
        buildStudyInsights(),
      ],
    );
  }

  // =========================================================
  // GENERATE STUDY PLAN
  // Portfolio Section 4.6.1.13 and Section 4.7.5
  // =========================================================

  Future<void> showGenerateOptions() async {
    if (!mounted ||
        _generateOptionsOpen ||
        generating ||
        saving ||
        loading ||
        isPreview) {
      return;
    }
    // Lock before the first asynchronous request, not after opening the wizard.
    setState(() => _generateOptionsOpen = true);
    try {
      await _openGenerateOptionsOnce();
    } finally {
      if (mounted) {
        setState(() => _generateOptionsOpen = false);
      }
    }
  }

  Future<void> _openGenerateOptionsOnce() async {
    if (courses.isEmpty) {
      message('Please enrol in courses first.');
      return;
    }

    if (view == TimetableView.month) {
      message('Select a week before generating.');
      return;
    }

    if (generating || saving || loading) return;

    await loadAutomaticAssessment();
    if (!mounted) return;

    await loadStudyRecommendations();
    if (!mounted) return;
    if (recommendationError != null) {
      message(
        'Unable to verify current study targets. Please refresh and try again.',
      );
      return;
    }
    final goalRecommendations = {
      for (final row in studyRecommendations)
        row['StudentCourseID'].toString(): row,
    };
    // Initial planning uses server-provided provisional hours, not invented risk.
    if (assessmentError != null) {
      message(
        'Unable to load study planning data. Please refresh and try again.',
      );
      return;
    }
    final summaries = <Map<String, dynamic>>[];
    for (final course in courses) {
      final id = courseId(course);
      final assessment = assessmentFor(id);
      if (assessment == null) continue;
      final ready = hasUsableAssessment(id);
      final initial = assessment['PlanningMode'] == 'Initial';
      if (!ready && !initial) continue;
      final recommendation = goalRecommendations[id.toString()];
      summaries.add({
        'id': id,
        'name': courseName(id),
        'risk': ready ? assessment['RiskLevel'] : 'Pending',
        'hours': ready
            ? (recommendation?['SuggestedStudyHours'] ??
                  assessment['RecommendedHours'])
            : assessment['PlanningHours'],
        'priority': ready
            ? automaticPriority(id)
            : assessment['PlanningPriority'],
      });
    }
    if (summaries.isEmpty) {
      AppPopup.show(
        context,
        title: 'No eligible courses',
        message:
            'No eligible courses. Check your enrolments, credit hours and exam dates.',
        type: AppPopupType.info,
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: 'Manage Assessments  ?',
          onPressed: () async {
            if (!mounted) return;
            await Navigator.of(context).pushNamed('/exam-score-entry');
            if (!mounted) return;
            await loadData();
          },
        ),
      );
      return;
    }

    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    final options = await Navigator.push<SmartPlanOptions>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            SmartPlanOptionsPage(weekStart: weekStart, summaries: summaries),
      ),
    );

    if (!mounted || options == null) return;

    setState(() {
      selectedDate = options.weekStart;

      smartPlanOptions = options;
      _selectedPlanningCourseIds = options.selectedCourseIds;
    });

    await generateTimetable();
  }

  // =========================================================
  // VIEW SELECTOR
  // =========================================================

  
  Widget viewSelector() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final activeColor = dark
        ? const Color(0xFF526FB4)
        : const Color(0xFF4863A9);
    Widget tab(TimetableView option, String label) {
      final active = view == option;
      final ink = active
          ? Colors.white
          : (dark ? theme.colorScheme.onSurface : const Color(0xFF405C96));
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            height: 44,
            decoration: BoxDecoration(
              color: active ? activeColor : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.22),
                        blurRadius: 9,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : const [],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () {
                  if (view != option) changeView(option);
                },
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: ink,
                        fontSize: 14,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: dark
            ? theme.colorScheme.surfaceContainerHighest
            : const Color(0xFFE5EAF5),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Row(
        children: [
          tab(TimetableView.day, 'Day'),
          const SizedBox(width: 5),
          tab(TimetableView.week, 'Week'),
          const SizedBox(width: 5),
          tab(TimetableView.month, 'Month'),
        ],
      ),
    );
  }

  String periodTitle() {
    switch (view) {
      case TimetableView.day:
        return dateKey(selectedDate);
      case TimetableView.week:
        return 'Week of ${dateKey(weekStart)}';
      case TimetableView.month:
        return '${selectedDate.year}-'
            '${two(selectedDate.month)}';
    }
  }

  // =========================================================
  // MAIN PAGE
  // =========================================================

  Future<void> showSessionActions(Map<String, dynamic> session) async {
    if (session['Status'] == 'Completed') {
      message('This study session is completed and locked.');
      return;
    }

    if (saving || isPreview) {
      message('Please confirm the timetable first.');
      return;
    }

    final sessionId = int.tryParse(session['SessionID'].toString());

    if (sessionId == null) {
      message('Session ID not found.');
      return;
    }

    if (session['Status'] == 'Missed') {
      try {
        final replacement = await lookupRecoveryReplacement(session);

        if (!mounted) return;

        if (replacement != null) {
          await showRecoveryResult(session, replacement);

          return;
        }
      } catch (e) {
        if (!mounted) return;

        
        final recoveryErrorText = e.toString().toLowerCase();
        final requiresLogin = RegExp(
          r'please (?:log\s*in|sign\s*in) again|session (?:has )?expired|'
          r'\bunauthori[sz]ed\b|\b401\b|jwt (?:has )?expired|'
          r'expired jwt|(?:access |refresh )?token (?:has )?expired|'
          r'invalid (?:access |refresh )?token|invalid jwt',
        ).hasMatch(recoveryErrorText);
        AppPopup.show(
          context,
          title: 'Unable to check recovery',
          message: requiresLogin
              ? 'Your login session is no longer valid. Please log in again to continue.'
              : '$e',
          type: AppPopupType.error,
          duration: requiresLogin
              ? const Duration(seconds: 20)
              : const Duration(seconds: 4),
          action: requiresLogin
              ? SnackBarAction(
                  label: 'Back to Login  →',
                  onPressed: () async {
                    if (!mounted) return;
                    final navigator = Navigator.of(
                      context,
                      rootNavigator: true,
                    );
                    try {
                      await AuthService.logout();
                    } catch (_) {
                      if (!mounted) return;
                      AppPopup.show(
                        context,
                        title: 'Unable to log out',
                        message:
                            'Please try opening the recovery session again.',
                        type: AppPopupType.error,
                      );
                      return;
                    }
                    if (!mounted || !navigator.mounted) return;
                    navigator.pushNamedAndRemoveUntil(
                      '/login',
                      (route) => false,
                    );
                  },
                )
              : null,
        );

        return;
      }
    }

    FocusProgress? progressForMenu = focusProgress[sessionId];
    // Local save is the immediate source after End Early. Merge it with
    // the server, rather than relying on the previous timetable snapshot.
    try {
      final local = await FocusProgressStore.load(sessionId);
      if (!mounted) return;
      final cachedSeconds = progressForMenu?.studiedSeconds ?? 0;
      progressForMenu = FocusProgress(
        started: local.started || progressForMenu?.started == true,
        studiedSeconds: local.studiedSeconds > cachedSeconds
            ? local.studiedSeconds
            : cachedSeconds,
      );
    } catch (e) {
      debugPrint('Focus local progress: $e');
    }
    if (!mounted) return;
    final rowSeconds = int.tryParse('${session['StudiedSeconds']}') ?? 0;
    final knownSeconds = progressForMenu?.studiedSeconds ?? 0;
    final mergedSeconds = rowSeconds > knownSeconds ? rowSeconds : knownSeconds;
    final hasStartedForMenu =
        progressForMenu?.started == true ||
        session['FocusStarted'] == true ||
        mergedSeconds > 0;
    setState(() {
      focusProgress[sessionId] = FocusProgress(
        started: hasStartedForMenu,
        studiedSeconds: mergedSeconds,
      );
    });

    final targetForMenu = sessionDuration(session) * 60;
    final studiedForMenu = mergedSeconds.clamp(
      0,
      targetForMenu > 0 ? targetForMenu : 0,
    );
    final remainingForMenu = (targetForMenu - studiedForMenu).clamp(
      0,
      targetForMenu > 0 ? targetForMenu : 0,
    );
    final hasSavedProgressForMenu = hasStartedForMenu || studiedForMenu > 0;
    // Refresh the action availability while the sheet is still open.
    final menuClock = Stream<int>.periodic(
      const Duration(seconds: 1),
      (i) => i,
    );

    String formatMenuTime(int seconds) {
      final h = (seconds ~/ 3600).toString().padLeft(2, '0');
      final m = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
      final s = (seconds % 60).toString().padLeft(2, '0');
      return '$h:$m:$s';
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StreamBuilder<int>(
          stream: menuClock,
          builder: (context, snapshot) {
            final expired = focusAfterEnd(session);
            final missed = session['Status'] == 'Missed';
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recoveryCourseName(session),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        '${session['ScheduledDate']}  '
                        '${session['StartTime']} - ${session['EndTime']}',
                      ),

                      if (session['Status'] == 'Missed')
                        _RecoveryCountdown(session: session),
                      if (hasSavedProgressForMenu &&
                          !expired &&
                          !missed &&
                          (session['Status'] == 'Planned' ||
                              session['Status'] == 'Rescheduled')) ...[
                        SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF30243F)
                                : const Color(0xFFF1EAFF)),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'PROCESSING',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color:
                                      (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? const Color(0xFFBE9BF5)
                                      : const Color(0xFF8554CB)),
                                ),
                              ),
                              SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Studied\n${formatMenuTime(studiedForMenu)}',
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      'Remaining\n${formatMenuTime(remainingForMenu)}',
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 12),
                              LinearProgressIndicator(
                                value: targetForMenu <= 0
                                    ? 0
                                    : studiedForMenu / targetForMenu,
                                minHeight: 7,
                                borderRadius: BorderRadius.circular(8),
                                color:
                                    (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFFBE9BF5)
                                    : const Color(0xFF8554CB)),
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                              ),
                            ],
                          ),
                        ),
                      ],

                      SizedBox(height: 16),
                      if (focusBeforeStart(session) &&
                          session['Status'] != 'Missed' &&
                          session['Status'] != 'Completed')
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF242832)
                                : const Color(0xFFF2F4F8)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.lock_outline,
                                color:
                                    (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFFB4BFD2)
                                    : const Color(0xFF68758A)),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Focus Session Locked\n'
                                  'Available at ${session['StartTime']}. '
                                  'To study earlier, adjust the scheduled time.',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (expired && !missed)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.lock_outline),
                          title: Text('Study time ended'),
                          subtitle: Text('Your saved progress is retained.'),
                        ),
                      if (!missed &&
                          session['Status'] != 'Completed' &&
                          !focusBeforeStart(session) &&
                          !expired)
                        ListTile(
                          leading: Icon(
                            Icons.play_circle_fill,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFFAABEFF)
                                : const Color(0xFF3157C7)),
                          ),
                          title: Text(
                            hasStartedForMenu
                                ? 'Continue Focus Session'
                                : 'Start Focus Session',
                          ),
                          subtitle: Text(
                            hasStartedForMenu
                                ? 'Resume your remaining study time'
                                : 'Countdown, Pause, Resume and progress tracking',
                          ),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            openFocusSession(session);
                          },
                        ),
                      if (session['Status'] != 'Completed')
                        ListTile(
                          leading: Icon(
                            Icons.tune,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFFAABEFF)
                                : const Color(0xFF3157C7)),
                          ),
                          title: Text('Find a Better Study Time'),
                          subtitle: Text(
                            'Personalised study time recommendations',
                          ),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            openPersonalisedRescheduling(session);
                          },
                        ),
                      const Divider(),
                      if (session['Status'] == 'Missed')
                        ListTile(
                          leading: Icon(
                            Icons.auto_fix_high,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFFAABEFF)
                                : const Color(0xFF3157C7)),
                          ),
                          title: Text('Auto Adjust Missed Session'),
                          subtitle: Text('Find another available study slot'),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            autoAdjustSession(session);
                          },
                        ),
                      ListTile(
                        leading: Icon(Icons.edit_calendar),
                        title: Text('Edit Date / Time'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          editSession(session);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> changeSessionStatus(int sessionId, String status) async {
    if (saving) return;

    setState(() => saving = true);

    try {
      await StudyTimetableService.updateSessionStatus(
        sessionId: sessionId,
        status: status,
      );

      if (!mounted) return;

      await loadSavedPeriod();

      if (!mounted) return;

      await loadAutomaticAssessment();

      if (!mounted) return;

      await loadStudyRecommendations();

      if (!mounted) return;

      message('Session marked as $status.');
    } catch (e) {
      message('Unable to update session: $e');
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  Future<Map<String, dynamic>?> showRescheduleQuiz() async {
    final selectedDays = <int>{...availableDays};
    int startHour = availableStartHour;
    int endHour = availableEndHour;

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, updateDialog) {
            final valid = selectedDays.isNotEmpty && startHour < endHour;

            return AlertDialog(
              title: Text('Adjust Your Study Availability'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No suitable slot was found. '
                      'Please select when you can study.',
                    ),
                    SizedBox(height: 16),

                    Text(
                      'Which days are available?',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),

                    Wrap(
                      spacing: 6,
                      children: [
                        for (int day = 1; day <= 7; day++)
                          FilterChip(
                            label: Text(weekdays[day - 1]),
                            selected: selectedDays.contains(day),
                            onSelected: (selected) {
                              updateDialog(() {
                                if (selected) {
                                  selectedDays.add(day);
                                } else {
                                  selectedDays.remove(day);
                                }
                              });
                            },
                          ),
                      ],
                    ),

                    SizedBox(height: 16),

                    Text(
                      'When can you study?',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),

                    Row(
                      children: [
                        Expanded(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: startHour,
                            items: [
                              for (int h = 8; h <= 21; h++)
                                DropdownMenuItem(
                                  value: h,
                                  child: Text('${two(h)}:00'),
                                ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              updateDialog(() {
                                startHour = value;
                                if (endHour <= startHour) {
                                  endHour = startHour + 1;
                                }
                              });
                            },
                          ),
                        ),
                        Text(' to '),
                        Expanded(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: endHour,
                            items: [
                              for (int h = startHour + 1; h <= 22; h++)
                                DropdownMenuItem(
                                  value: h,
                                  child: Text('${two(h)}:00'),
                                ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              updateDialog(() {
                                endHour = value;
                              });
                            },
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: 12),

                    Text(
                      'UniXStudy will retry using your '
                      'selected availability. The exam '
                      'deadline and conflict rules '
                      'will still apply.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text('Cancel'),
                ),
                FilledButton(
                  onPressed: valid
                      ? () {
                          Navigator.pop(dialogContext, <String, dynamic>{
                            'available_days': selectedDays.toList(),
                            'available_start_hour': startHour,
                            'available_end_hour': endHour,
                          });
                        }
                      : null,
                  child: Text('Try Again'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  

  

  void showRescheduleWarning({
    required Map<String, dynamic> session,
    required String title,
    required String description,
    String? actionLabel,
  }) {
    if (!mounted) return;

    AppPopup.show(
      context,
      title: title,
      message: '${recoveryCourseName(session)}\n\n$description',
      type: AppPopupType.warning,
      duration: Duration(seconds: actionLabel == null ? 5 : 10),
      action: actionLabel == null
          ? null
          : SnackBarAction(
              label: '$actionLabel \u2192',
              onPressed: () async {
                if (!mounted || saving) return;

                final changed = title == 'Assessment required'
                    ? await addRecoveryAssessment(session)
                    : await setRecoveryExamDate(session);

                if (!mounted || !changed) return;

                await resumeRecoverySession(session);
              },
            ),
    );
  }

  // ========================================
  // DIRECT EXAM DATE EDITING
  // ========================================

  Future<bool> setRecoveryExamDate(Map<String, dynamic> session) async {
    final id = courseId(session);

    final today = DateUtils.dateOnly(DateTime.now());
    final firstDate = today.add(const Duration(days: 1));
    final lastDate = DateTime(today.year + 10, 12, 31);

    final exams = await ExamService.myExams().catchError((Object error) {
      if (mounted) {
        AppPopup.show(
          context,
          type: AppPopupType.error,
          message: 'Unable to load the exam details.',
        );
      }
      return <Map<String, dynamic>>[];
    });

    if (!mounted) return false;

    Map<String, dynamic>? exam;

    for (final row in exams) {
      if (courseId(row) == id) {
        exam = row;
        break;
      }
    }

    if (exam == null) {
      AppPopup.show(
        context,
        type: AppPopupType.error,
        message: 'Exam details for this course are unavailable.',
      );
      return false;
    }

    final previousDate = DateTime.tryParse(exam['ExamDate']?.toString() ?? '');

    final initialDate =
        previousDate != null &&
            !previousDate.isBefore(firstDate) &&
            !previousDate.isAfter(lastDate)
        ? previousDate
        : firstDate;

    final picked = await showDatePicker(
      context: context,
      helpText: 'Set Exam Date',
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );

    if (!mounted || picked == null) return false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Exam Date'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              recoveryCourseName(session),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              MaterialLocalizations.of(dialogContext).formatFullDate(picked),
            ),
            const SizedBox(height: 12),
            const Text(
              'Save this exam date to continue '
              'rescheduling your study session.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return false;

    setState(() => saving = true);

    try {
      await ExamService.updateExam(
        studentCourseId: id,
        examDate: picked,
        reminderSet: exam['ReminderSet'] == true,
      );

      if (!mounted) return false;

      AppPopup.show(
        context,
        title: 'Exam date updated',
        message: recoveryCourseName(session),
        type: AppPopupType.success,
      );

      return true;
    } catch (e) {
      if (mounted) {
        AppPopup.show(
          context,
          type: AppPopupType.error,
          message: 'Unable to save exam date: $e',
        );
      }

      return false;
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  // ========================================
  // ADD ONE ASSESSMENT SCORE
  // ========================================

  Future<bool> addRecoveryAssessment(Map<String, dynamic> session) async {
    const types = [
      'Quiz',
      'Midterm',
      'Test',
      'Coursework',
      'Assignment',
      'Presentation',
      'Custom',
    ];

    String selectedType = 'Quiz';

    String customValue = '';
    String scoreValue = '';
    String maxValue = '100';

    DateTime recordedDate = DateTime.now();

    final formKey = GlobalKey<FormState>();

    Map<String, dynamic>? result;

    result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, updateDialog) {
            return AlertDialog(
              title: const Text('Add Assessment Score'),

              content: SizedBox(
                width: 320,
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          recoveryCourseName(session),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),

                        const SizedBox(height: 8),

                        const Text(
                          'Add at least one available '
                          'assessment result. You do not '
                          'need to enter every assessment type.',
                        ),

                        const SizedBox(height: 20),

                        DropdownButtonFormField<String>(
                          initialValue: selectedType,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Assessment Type',
                            border: OutlineInputBorder(),
                          ),
                          items: types
                              .map(
                                (type) => DropdownMenuItem(
                                  value: type,
                                  child: Text(type),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              updateDialog(() => selectedType = value);
                            }
                          },
                        ),

                        if (selectedType == 'Custom') ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            initialValue: customValue,
                            onChanged: (v) => customValue = v,
                            maxLength: 100,
                            decoration: const InputDecoration(
                              labelText: 'Assessment Name',
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter assessment name';
                              }
                              return null;
                            },
                          ),
                        ],

                        const SizedBox(height: 14),

                        TextFormField(
                          initialValue: scoreValue,
                          onChanged: (v) => scoreValue = v,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Obtained Score',
                            hintText: 'e.g. 18',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            final score = double.tryParse(value?.trim() ?? '');
                            final maxScore = double.tryParse(maxValue.trim());

                            if (score == null || !score.isFinite || score < 0) {
                              return 'Enter a valid score';
                            }

                            if (maxScore != null && score > maxScore) {
                              return 'Score exceeds maximum';
                            }

                            return null;
                          },
                        ),

                        const SizedBox(height: 12),

                        TextFormField(
                          initialValue: maxValue,
                          onChanged: (v) => maxValue = v,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Maximum Score',
                            hintText: 'e.g. 20',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            final maxScore = double.tryParse(
                              value?.trim() ?? '',
                            );

                            if (maxScore == null ||
                                !maxScore.isFinite ||
                                maxScore <= 0 ||
                                maxScore > 100) {
                              return 'Maximum must be 1-100';
                            }

                            return null;
                          },
                        ),

                        const SizedBox(height: 14),

                        OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text('Recorded: ${dateKey(recordedDate)}'),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: recordedDate,
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now(),
                              helpText: 'Assessment Result Date',
                            );

                            if (picked != null && context.mounted) {
                              updateDialog(() => recordedDate = picked);
                            }
                          },
                        ),

                        const SizedBox(height: 8),

                        Text(
                          'Only enter results you have '
                          'actually received.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),

                FilledButton(
                  onPressed: () {
                    if (formKey.currentState?.validate() != true) return;

                    Navigator.pop(dialogContext, <String, dynamic>{
                      'type': selectedType == 'Custom'
                          ? customValue.trim()
                          : selectedType,
                      'score': double.parse(scoreValue.trim()),
                      'maxScore': double.parse(maxValue.trim()),
                      'recordedDate': recordedDate,
                    });
                  },
                  child: const Text('Save Score'),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || result == null) return false;

    setState(() => saving = true);

    try {
      await ScoresService.addScore(
        studentCourseId: courseId(session),
        assessmentType: result['type'] as String,
        score: result['score'] as double,
        maxScore: result['maxScore'] as double,
        recordedDate: result['recordedDate'] as DateTime,
      );

      if (!mounted) return false;

      AppPopup.show(
        context,
        title: 'Assessment saved',
        message: recoveryCourseName(session),
        type: AppPopupType.success,
      );

      return true;
    } catch (e) {
      if (mounted) {
        AppPopup.show(
          context,
          type: AppPopupType.error,
          message: 'Unable to save assessment: $e',
        );
      }

      return false;
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  // ========================================
  // REFRESH AND RETURN TO SAME SESSION
  // ========================================

  Future<void> resumeRecoverySession(
    Map<String, dynamic> originalSession,
  ) async {
    if (!mounted) return;

    FastApiCache.clear();

    try {
      final latestCourses = await StudyTimetableService.myPlanningCourses();

      if (!mounted) return;

      setState(() => courses = latestCourses);

      await loadAutomaticAssessment();
      await loadStudyRecommendations();
      await loadSavedPeriod();
    } catch (e) {
      if (!mounted) return;

      AppPopup.show(
        context,
        type: AppPopupType.error,
        message: 'Unable to refresh academic data: $e',
      );

      return;
    }

    if (!mounted) return;

    if (error != null || assessmentError != null) {
      AppPopup.show(
        context,
        type: AppPopupType.error,
        message:
            'Unable to refresh academic information. '
            'Please try again.',
      );
      return;
    }

    final originalId = originalSession['SessionID']?.toString();

    Map<String, dynamic>? updatedSession;

    for (final row in [...sessions, ...monthSessions]) {
      if (row['SessionID']?.toString() == originalId) {
        updatedSession = row;
        break;
      }
    }

    if (updatedSession == null || updatedSession['Status'] != 'Missed') {
      AppPopup.show(
        context,
        title: 'Session updated',
        message:
            'This session is no longer available '
            'for missed-session recovery.',
        type: AppPopupType.info,
      );

      return;
    }

    // Keep the user in control. Reopen the same session
    // instead of automatically changing the timetable.
    await autoAdjustSession(updatedSession);
  }

  String recoverySlotText(Map<String, dynamic> row) {
    final date = DateTime.tryParse(row['ScheduledDate']?.toString() ?? '');

    final dateText = date == null
        ? 'Date unavailable'
        : MaterialLocalizations.of(context).formatFullDate(date);

    String formatTime(dynamic value) {
      final parts = value.toString().split(':');

      if (parts.length < 2) {
        return value?.toString() ?? '-';
      }

      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);

      if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
        return value.toString();
      }

      return TimeOfDay(hour: h, minute: m).format(context);
    }

    return '$dateText\n'
        '${formatTime(row['StartTime'])} - '
        '${formatTime(row['EndTime'])}';
  }

  Future<void> showRecoveryResult(
    Map<String, dynamic> original,
    Map<String, dynamic> replacement, {
    VoidCallback? onExitResults,
  }) async {
    
    if (!mounted) return;

    final targetDate = DateTime.tryParse(
      replacement['ScheduledDate']?.toString() ?? '',
    );

    final duration = sessionDuration(replacement);
    final originalDuration = sessionDuration(original);

    final originalText = recoverySlotText(original);
    final replacementText = recoverySlotText(replacement);

    final colors = Theme.of(context).colorScheme;

    final dark = Theme.of(context).brightness == Brightness.dark;

    final green = dark ? const Color(0xFF83D6A2) : const Color(0xFF218653);

    final red = dark ? const Color(0xFFFFA4A4) : const Color(0xFFC43B46);

    final course = recoveryCourseName(original);

    final viewNew = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,

      builder: (sheetContext) {
        Widget slotCard(
          String title,
          String content,
          Color color,
          IconData icon,
        ) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),

            decoration: BoxDecoration(
              color: color.withAlpha(20),
              borderRadius: BorderRadius.circular(14),
            ),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Row(
                  children: [
                    Icon(icon, color: color, size: 19),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                Text(
                  content,
                  style: TextStyle(height: 1.5, color: colors.onSurface),
                ),
              ],
            ),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),

            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Icon(Icons.check_circle_rounded, color: green, size: 58),

                const SizedBox(height: 12),

                Text(
                  'Successfully Rescheduled',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: green,
                    fontWeight: FontWeight.bold,
                    fontSize: 21,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  course,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),

                const SizedBox(height: 20),

                slotCard(
                  'Original Session',
                  '$originalText\nDuration: $originalDuration minutes',
                  red,
                  Icons.event_busy_outlined,
                ),

                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    color: colors.primary,
                  ),
                ),

                slotCard(
                  'New Study Session',
                  '$replacementText\n'
                      'Duration: $duration minutes',
                  green,
                  Icons.event_available_outlined,
                ),

                const SizedBox(height: 14),

                const Text(
                  'Your original session is preserved '
                  'in Study Progress as a historical record.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),

                const SizedBox(height: 20),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: targetDate == null
                        ? null
                        : () => Navigator.pop(sheetContext, true),

                    icon: const Icon(Icons.arrow_forward_rounded),

                    label: const Text('View New Session'),
                  ),
                ),

                if (onExitResults != null)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: const Text('Back'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(sheetContext, false),
                        child: const Text('Done'),
                      ),
                    ],
                  )
                else
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext, false),
                    child: const Text('Done'),
                  ),
              ],
            ),
          ),
        );
      },
    );

    // Back or a system dismissal returns to the existing results sheet.
    // Done and View New Session close it before continuing.
    if (!mounted) return;
    if (viewNew != null) onExitResults?.call();
    if (!mounted || viewNew != true || targetDate == null) {
      return;
    }

    setState(() {
      selectedDate = targetDate;
      view = TimetableView.day;
    });

    FastApiCache.clear();

    await loadSavedPeriod();

    if (!mounted) return;

    final replacementId = replacement['SessionID']?.toString();

    for (final row in sessions) {
      if (row['SessionID']?.toString() == replacementId) {
        await showSessionActions(row);
        return;
      }
    }

    AppPopup.show(
      context,
      type: AppPopupType.warning,
      title: 'Session not visible',
      message:
          'The new session was returned by the server, '
          'but could not be found in this timetable.',
    );
  }

  Future<Map<String, dynamic>?> lookupRecoveryReplacement(
    Map<String, dynamic> session,
  ) async {
    FastApiCache.clear();

    final id = session['SessionID'];

    final response = await EnrollmentService.request(
      'GET',
      '/study-recovery/sessions/$id/replacement',
    );

    final raw = response['NewSession'];

    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }

    return null;
  }

  Future<Map<String, dynamic>?> confirmHistoricalProgress(
    Map<String, dynamic> session,
  ) async {
    
    // Existing recorded progress is never overwritten.

    if (session['StudiedSeconds'] != null) {
      return session;
    }

    const picked = 0;

    try {
      final id = session['SessionID'];

      final response = await EnrollmentService.request(
        'POST',
        '/study-recovery/sessions/$id/confirm-history',
        body: {'studied_minutes': picked},
      );

      if (!mounted) return null;

      final updated = Map<String, dynamic>.from(response['Session'] as Map);

      FastApiCache.clear();

      await loadSavedPeriod();

      if (!mounted) return null;

      if (response['RemainingMinutes'] == 0) {
        AppPopup.show(
          context,
          title: 'Progress confirmed',
          message: 'No remaining study time to reschedule.',
          type: AppPopupType.success,
        );

        return null;
      }

      return updated;
    } catch (e) {
      if (mounted) {
        AppPopup.show(
          context,
          type: AppPopupType.error,
          message: 'Unable to confirm study progress: $e',
        );
      }

      return null;
    }
  }

  Future<void> autoAdjustSession(Map<String, dynamic> session) async {
    if (saving || isPreview) return;

    final id = courseId(session);

    final sessionId = int.tryParse(session['SessionID']?.toString() ?? '');

    if (sessionId == null) {
      message('Session ID not found.');
      return;
    }

    if (session['Status'] != 'Missed') {
      message('Mark this session as Missed first.');
      return;
    }

    Map<String, dynamic>? enrolledCourse;

    for (final course in courses) {
      if (courseId(course) == id) {
        enrolledCourse = course;
        break;
      }
    }

    if (enrolledCourse == null) {
      message('Enrolled course not found.');
      return;
    }

    final rawExamDate = enrolledCourse['ExamDate'];

    
    final hasExamDate =
        rawExamDate != null && rawExamDate.toString().trim().isNotEmpty;
    final examDate = hasExamDate
        ? DateTime.tryParse(rawExamDate.toString())
        : null;
    if (hasExamDate && examDate == null) {
      showRescheduleWarning(
        session: session,
        title: 'Invalid exam date',
        description:
            'Check and update the exam date '
            'before rescheduling this session.',
        actionLabel: 'Update Exam Date',
      );

      return;
    }

    final now = DateTime.now();

    final today = DateTime(now.year, now.month, now.day);

    final examDay = examDate == null
        ? null
        : DateTime(examDate.year, examDate.month, examDate.day);
    final daysToExam = examDay?.difference(today).inDays;
    if (daysToExam != null && daysToExam <= 0) {
      showRescheduleWarning(
        session: session,
        title: daysToExam == 0 ? 'Exam is today' : 'Exam date has passed',
        description: daysToExam == 0
            ? 'This session cannot be automatically '
                  'rescheduled on the exam date.'
            : 'This session cannot be automatically '
                  'rescheduled because the exam date has passed.',
      );

      return;
    }

    

    
    // Risk assessment is independent of manual recovery.

    final results = await _previewAndConfirmRecovery([session]);
    if (!mounted || results == null || results.isEmpty) return;
    final item = results.first;
    if (item['success'] == true && item['replacement'] is Map) {
      await loadStudyRecommendations();
      if (!mounted) return;
      await showRecoveryResult(
        session,
        Map<String, dynamic>.from(item['replacement'] as Map),
      );
    } else {
      AppPopup.show(
        context,
        title: 'Unable to reschedule',
        message: '${item['message'] ?? 'No replacement session was created.'}',
        type: AppPopupType.warning,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: UniReportPageBody(
        title: Text('Timetable'),
        allowBack: true,
        headerActions: [
          UniPageGuide.target(
            _spotlightContext,
            UniGuide.timetable,
            'goal',
            _plannerGoalAction(),
            enabled: !loading && !isPreview,
          ),
          UniPageGuide.target(
            _spotlightContext,
            UniGuide.timetable,
            'weeklyTargets',
            _weeklyTargetsAction(),
            enabled: !loading && !isPreview,
          ),
          IconButton(
            tooltip: 'Timetable guide',
            onPressed: () {
              _showTimetableTutorial();
            },
            icon: Icon(
              Icons.help_outline_rounded,
              size: 22,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
        child: loading
            ? const _PlannerLoadingSkeleton()
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: Column(
                      children: [
                        UniPageGuide.target(
                          _spotlightContext,
                          UniGuide.timetable,
                          'tabs',
                          viewSelector(),
                        ),
                        SizedBox(height: 12),
                        UniPageGuide.target(
                          _spotlightContext,
                          UniGuide.timetable,
                          'dates',
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(Icons.chevron_left),
                                onPressed: () => movePeriod(-1),
                              ),
                              Expanded(
                                child: Text(
                                  periodTitle(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.chevron_right),
                                onPressed: () => movePeriod(1),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (view == TimetableView.week)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 2,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.zoom_out,
                            size: 19,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          Expanded(
                            child: Slider(
                              min: 0,
                              max: 1,
                              divisions: 4,
                              value: _weekZoom,
                              activeColor: Theme.of(
                                context,
                              ).colorScheme.primary,
                              onChanged: (value) {
                                setState(() {
                                  _weekZoom = value;
                                });
                              },
                            ),
                          ),
                          Icon(
                            Icons.zoom_in,
                            size: 19,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Go to Today',
                            icon: Icon(
                              Icons.today_outlined,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            onPressed: saving || generating
                                ? null
                                : () async {
                                    if (!await discardPreviewIfNeeded()) return;
                                    if (!mounted) return;

                                    final today = DateTime.now();

                                    setState(() {
                                      selectedDate = today;
                                      view = TimetableView.day;

                                      draggingIndex = null;
                                    });

                                    await loadSavedPeriod();
                                  },
                          ),
                        ],
                      ),
                    ),

                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        error!,
                        style: TextStyle(color: AppColors.error),
                      ),
                    ),

                  if (saving) LinearProgressIndicator(),

                  if (draggingIndex != null)
                    Padding(
                      padding: EdgeInsets.all(6),
                      child: Text(
                        'Drop the course onto an available time slot',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 12,
                        ),
                      ),
                    ),

                  Expanded(
                    child: UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.timetable,
                      'calendar',
                      UniPullRefresh(
                        onRefresh: loadData,
                        color: Theme.of(context).colorScheme.primary,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isPreview) previewSummary(),
                              if (view == TimetableView.day)
                                weekOverview()
                              else if (view == TimetableView.week)
                                weekView()
                              else
                                monthView(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      children: [
                        if (!isPreview) ...[
                          UniPageGuide.target(
                            _spotlightContext,
                            UniGuide.timetable,
                            'actions',
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: saving || generating
                                        ? null
                                        : addStudySession,
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text(
                                      'Add Session',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: saving || generating
                                        ? null
                                        : autoAdjustAllMissed,
                                    icon: const Icon(
                                      Icons.auto_awesome,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Auto Adjust All',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        if (!isPreview)
                          SizedBox(
                            width: double.infinity,
                            child: UniPageGuide.target(
                              _spotlightContext,
                              UniGuide.timetable,
                              'generate',
                              FilledButton.icon(
                                onPressed:
                                    generating || saving || _generateOptionsOpen
                                    ? null
                                    : showGenerateOptions,
                                icon: Icon(Icons.auto_awesome),
                                label: Text(
                                  generating
                                      ? 'Generating...'
                                      : 'Generate Timetable',
                                ),
                              ),
                            ),
                          ),

                        if (isPreview) ...[
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: saving ? null : confirmPlan,
                              icon: Icon(Icons.check_circle_outline),
                              label: Text(
                                saving ? 'Saving...' : 'Confirm Plan',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: saving ? null : loadSavedPeriod,
                            child: Text('Cancel Preview'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  void dispose() {
    UniPageGuide.dispose(context);
    super.dispose();
  }
}

// ===========================================================
// TUTORIAL STEP WIDGET
// ===========================================================

// Planner loading skeleton ? no network requests or database changes.
class _PlannerLoadingSkeleton extends StatefulWidget {
  const _PlannerLoadingSkeleton();

  @override
  State<_PlannerLoadingSkeleton> createState() =>
      _PlannerLoadingSkeletonState();
}

class _PlannerLoadingSkeletonState extends State<_PlannerLoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
      lowerBound: 0.45,
      upperBound: 1.0,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _block({required double height, double? width, double radius = 12}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF404258)
            : const Color(0xFFE3E8F1),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FadeTransition(
        opacity: _pulse,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Center(child: _block(height: 42, width: 250, radius: 24)),
              SizedBox(height: 24),
              _block(height: 22, width: 210),
              SizedBox(height: 22),
              Row(
                children: [
                  _block(height: 32, width: 34),
                  SizedBox(width: 12),
                  Expanded(child: _block(height: 12)),
                  SizedBox(width: 12),
                  _block(height: 32, width: 34),
                ],
              ),
              SizedBox(height: 18),
              Row(
                children: [
                  for (int i = 0; i < 7; i++) ...[
                    Expanded(child: _block(height: 27, radius: 5)),
                    if (i < 6) SizedBox(width: 5),
                  ],
                ],
              ),
              SizedBox(height: 12),
              Expanded(child: _block(height: double.infinity, radius: 14)),
              SizedBox(height: 18),
              _block(height: 46, radius: 13),
            ],
          ),
        ),
      ),
    );
  }
}



class _RecoveryCountdown extends StatefulWidget {
  final Map<String, dynamic> session;

  const _RecoveryCountdown({required this.session});

  @override
  State<_RecoveryCountdown> createState() => _RecoveryCountdownState();
}

class _RecoveryCountdownState extends State<_RecoveryCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  int _minutes(dynamic value) {
    final parts = value.toString().split(':');

    if (parts.length < 2) return 0;

    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final scheme = Theme.of(context).colorScheme;

    final planned =
        (_minutes(session['EndTime']) - _minutes(session['StartTime'])) * 60;

    final stored = int.tryParse(session['StudiedSeconds']?.toString() ?? '');

    final remaining = stored == null
        ? null
        : (planned - stored).clamp(0, planned);

    final deadline = DateTime.tryParse(
      session['AutoRescheduleDueAt']?.toString() ?? '',
    );

    final left = deadline?.difference(DateTime.now());

    String countdown = 'Historical recovery';

    if (left != null) {
      countdown = left.isNegative
          ? 'Automatic recovery pending'
          : '${left.inHours}h '
                '${left.inMinutes % 60}m '
                '${left.inSeconds % 60}s';
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DefaultTextStyle(
        style: TextStyle(color: scheme.onErrorContainer),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'MISSED - STUDY RECOVERY',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              stored == null
                  ? 'Historical study progress unavailable'
                  : 'Studied: ${stored ~/ 60}m ${stored % 60}s',
            ),
            if (remaining != null)
              Text('Remaining: ${(remaining + 59) ~/ 60} minutes'),
            const SizedBox(height: 8),
            Text(
              countdown,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 5),
            Text(
              stored == null
                  ? 'Not started. The full study duration remains available for recovery.'
                  : remaining == 0
                  ? 'No remaining study time.'
                  : deadline == null
                  ? 'Historical session. Use Auto Adjust '
                        'to recover remaining study time.'
                  : session['RecoveryPendingReason']?.toString() ??
                        'Adjust manually within 48 hours. '
                            'The system will recover unfinished study time '
                            'after the deadline.',
            ),
          ],
        ),
      ),
    );
  }
}
