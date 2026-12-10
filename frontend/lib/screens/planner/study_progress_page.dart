
import '../../theme/report_ui.dart';
import '../academic/academic_explanation_page.dart';

import '../../services/student_local_storage.dart';
import '../../services/study_timetable_service.dart';
import '../academic/gpa_what_if_page.dart';
import 'package:flutter/material.dart';
import '../../services/enrollment_service.dart';
import '../../widgets/app_popup.dart';

class StudyProgressPage extends StatefulWidget {
  const StudyProgressPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<StudyProgressPage> createState() => _StudyProgressPageState();
}

class _StudyProgressPageState extends State<StudyProgressPage> {
  String period = 'Weekly';
  String statusFilter = 'All';
  String courseFilter = 'All';

  DateTime selected = DateTime.now();

  bool loading = true;
  String? error;

  int requestId = 0;
  int visibleCount = 10;

  List<Map<String, dynamic>> sessions = [];

  static const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  Color get primary => Theme.of(context).colorScheme.primary;

  DateTime clean(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime shiftDays(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);

  String dateKey(DateTime d) =>
      '${d.year}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  String displayDate(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

  DateTime get startDate {
    final d = clean(selected);

    switch (period) {
      case 'Daily':
        return d;
      case 'Monthly':
        return DateTime(d.year, d.month);
      case 'Yearly':
        return DateTime(d.year);
      default:
        return shiftDays(d, 1 - d.weekday);
    }
  }

  DateTime get endDate {
    final d = startDate;

    switch (period) {
      case 'Daily':
        return d;
      case 'Monthly':
        return DateTime(d.year, d.month + 1, 0);
      case 'Yearly':
        return DateTime(d.year, 12, 31);
      default:
        return shiftDays(d, 6);
    }
  }

  String get rangeLabel {
    if (period == 'Yearly') {
      return '${selected.year}';
    }

    if (period == 'Monthly') {
      return '${months[selected.month - 1]} '
          '${selected.year}';
    }

    if (period == 'Daily') {
      return displayDate(selected);
    }

    return '${displayDate(startDate)} - '
        '${displayDate(endDate)}';
  }

  @override
  void initState() {
    super.initState();
    loadProgress();
  }

  
  Future<Map<String, dynamic>>? _academicGoalFuture;

  double? _academicNumber(dynamic raw) {
    final value = double.tryParse(raw?.toString() ?? '');
    return value != null && value.isFinite ? value : null;
  }

  Future<Map<String, dynamic>> _loadAcademicGoal() async {
    final owner = await StudentLocalStorage.scopedKey('progress_goal_owner');
    final saved = await StudyTimetableService.readAppliedGoal();
    final data = <String, dynamic>{};
    if (saved != null) {
      data['previous'] = _academicNumber(saved['previous_cgpa']);
      data['credits'] = _academicNumber(saved['previous_credits']);
      data['target'] = _academicNumber(saved['target_cgpa']);
      try {
        final result = await StudyTimetableService.recommendationPreview(saved);
        final analysis = result['GoalAnalysis'];
        if (analysis is Map && analysis['TargetAchievable'] == true) {
          final required = _academicNumber(analysis['RequiredGPA']);
          if (required != null && required <= 4) {
            data['required'] = required.clamp(0.0, 4.0).toDouble();
            data['verified'] = true;
            data['course_insights'] = StudyTimetableService.recommendationRows(
              result,
            );
          }
        }
      } catch (_) {
        // A saved target is not proof that the server still accepts it.
        data['verified'] = false;
      }
    } else {
      final simulation = await StudentLocalStorage.readSimulation();
      if (simulation != null) {
        data['previous'] = _academicNumber(simulation['previousCgpa']);
        data['credits'] = _academicNumber(simulation['previousCredits']);
      }
    }
    if (owner != await StudentLocalStorage.scopedKey('progress_goal_owner')) {
      throw StateError('Account changed');
    }
    return data;
  }

  Future<void> _openAcademicGoal() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const GpaWhatIfPage()),
    );
    if (!mounted) return;
    setState(() => _academicGoalFuture = _loadAcademicGoal());
  }

  
  
  bool _insightsExpanded = false;
  bool _sessionsExpanded = false;

  Widget _progressDetailCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool expanded,
    required VoidCallback onToggle,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: colors.primary, size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            heading(title),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (expanded) ...[const SizedBox(height: 12), ...children],
        ],
      ),
    );
  }

  Widget _appliedCourseInsights() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    String duration(dynamic value) {
      final n = _academicNumber(value);
      if (n == null || n < 0) return 'Not available';
      final minutes = (n * 60).round();
      return '${minutes ~/ 60}h ${minutes % 60}m';
    }

    return FutureBuilder<Map<String, dynamic>>(
      future: _academicGoalFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.hasError) {
          return const SizedBox.shrink();
        }
        final data = snapshot.data;
        final raw = data?['course_insights'];
        if (data?['verified'] != true || raw is! List || raw.isEmpty) {
          return const SizedBox.shrink();
        }
        final rows = raw
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        return _progressDetailCard(
          title: 'Course Insights',
          subtitle: '${rows.length} courses · Weekly study targets',
          icon: Icons.menu_book_outlined,
          expanded: _insightsExpanded,
          onToggle: () =>
              setState(() => _insightsExpanded = !_insightsExpanded),
          children: [
            
            Divider(height: 1, color: colors.outlineVariant.withAlpha(120)),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                Divider(height: 1, color: colors.outlineVariant.withAlpha(100)),
              Builder(
                builder: (context) {
                  final row = rows[i];
                  final target = duration(
                    row['SuggestedStudyHours'] ?? row['RecommendedHours'],
                  );
                  final adjustment = _academicNumber(
                    row['GoalAdditionalHours'],
                  );
                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => AcademicExplanationPage(
                            course: row,
                            riskMode: false,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 14,
                          horizontal: 2,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row['CourseName']?.toString() ?? 'Course',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      height: 1.3,
                                    ),
                                  ),
                                  if (adjustment != null &&
                                      adjustment != 0) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.primary.withValues(
                                          alpha: 0.09,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Goal ${adjustment > 0 ? '+' : '-'}${duration(adjustment.abs())}',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    target,
                                    textAlign: TextAlign.end,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'per week',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 19,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }

  
  bool _goalCardExpanded = false;

  Widget _academicGoalSummary() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget metric(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.primary,
            ),
          ),
        ],
      ),
    );
    return FutureBuilder<Map<String, dynamic>>(
      future: _academicGoalFuture,
      builder: (context, snapshot) {
        final pending = snapshot.connectionState != ConnectionState.done;
        final data = pending || snapshot.hasError
            ? <String, dynamic>{}
            : snapshot.data ?? {};
        final previous = _academicNumber(data['previous']);
        final credits = _academicNumber(data['credits']);
        final target = _academicNumber(data['target']);
        final required = _academicNumber(data['required']);
        final first = credits == 0 && previous == 0;
        final validHistory =
            previous != null &&
            previous >= 0 &&
            previous <= 4 &&
            credits != null &&
            credits > 0;
        String label(double? n) => n == null ? 'Not set' : n.toStringAsFixed(2);
        return _progressDetailCard(
          title: 'Academic Goal',
          subtitle: pending
              ? 'Loading saved goal...'
              : snapshot.hasError
              ? 'Unable to load saved goal'
              : target == null
              ? 'Set your CGPA target'
              : 'Target CGPA: ${label(target)}',
          icon: Icons.track_changes,
          expanded: _goalCardExpanded,
          onToggle: () =>
              setState(() => _goalCardExpanded = !_goalCardExpanded),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _openAcademicGoal,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: const Text('Manage goal'),
              ),
            ),
            if (pending)
              const LinearProgressIndicator()
            else if (snapshot.hasError)
              const Text('Unable to load saved academic goal.')
            else ...[
              Row(
                children: [
                  metric(
                    'Previous CGPA',
                    first ? 'N/A' : label(validHistory ? previous : null),
                  ),
                  const SizedBox(width: 12),
                  metric('Target CGPA', label(target)),
                ],
              ),
              const Divider(height: 24),
              Row(
                children: [
                  metric(
                    'Completed credits',
                    first
                        ? '0'
                        : validHistory
                        ? credits.toStringAsFixed(1)
                        : 'Not set',
                  ),
                  const SizedBox(width: 12),
                  metric(
                    'Target Semester GPA',
                    target != null && required == null
                        ? 'Unavailable'
                        : label(required),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                target == null
                    ? 'No applied goal. Set a target in GPA & CGPA What-if.'
                    : data['verified'] == true
                    ? 'Applied goal synced to your account. Used for new study plans.'
                    : 'Goal saved. Current recommendations could not be verified.',
                style: theme.textTheme.bodySmall,
              ),
              if (first)
                Text(
                  'First semester: no previous CGPA.',
                  style: theme.textTheme.bodySmall,
                ),
              if (validHistory)
                Text(
                  'Previous results are self-reported.',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ],
        );
      },
    );
  }

  
  Future<void> loadProgress({bool refreshGoal = true}) async {
    if (!mounted) return;
    final id = ++requestId;
    final from = dateKey(startDate);
    final to = dateKey(endDate);
    final watch = Stopwatch()..start();

    setState(() {
      loading = true;
      error = null;
    });
    debugPrint('[STUDY_PROGRESS] History request started: $from to $to');

    try {
      final response =
          await EnrollmentService.request(
            'GET',
            '/session-progress/history',
            query: {'start_date': from, 'end_date': to},
          ).timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw Exception(
              'Study history request timed out. Please retry.',
            ),
          );
      if (!mounted || id != requestId) return;

      if (response is! Map || response['Sessions'] is! List) {
        throw const FormatException('Invalid study history response.');
      }
      final raw = response['Sessions'] as List;
      final records = raw
          .whereType<Map>()
          .map((x) => Map<String, dynamic>.from(x))
          .toList();

      setState(() {
        sessions = records;
        visibleCount = 10;
        loading = false;
        if (!courseOptions.containsKey(courseFilter)) {
          courseFilter = 'All';
        }
      });
      debugPrint(
        '[STUDY_PROGRESS] History loaded: ${records.length} records (${watch.elapsedMilliseconds}ms)',
      );
    } catch (e) {
      if (!mounted || id != requestId) return;
      setState(() {
        error = e.toString().replaceFirst('Exception: ', '');
        loading = false;
      });
      debugPrint(
        '[STUDY_PROGRESS] History failed (${watch.elapsedMilliseconds}ms): $error',
      );
      AppPopup.show(context, message: error!, type: AppPopupType.error);
    } finally {
      watch.stop();
      // Optional goal preview must not compete with the initial history request.
      // A date/filter change does not require another account-level goal preview.
      if (mounted &&
          id == requestId &&
          (refreshGoal || _academicGoalFuture == null)) {
        setState(
          () => _academicGoalFuture = _loadAcademicGoal().timeout(
            const Duration(seconds: 25),
          ),
        );
      }
    }
  }

  void changePeriod(String value) {
    if (period == value) return;

    setState(() {
      period = value;
      visibleCount = 10;
    });

    loadProgress(refreshGoal: false);
  }

  DateTime adjacentDate(int direction) {
    final d = startDate;

    switch (period) {
      case 'Daily':
        return shiftDays(d, direction);
      case 'Weekly':
        return shiftDays(d, direction * 7);
      case 'Monthly':
        return DateTime(d.year, d.month + direction);
      default:
        return DateTime(d.year + direction);
    }
  }

  void navigatePeriod(int direction) {
    final next = adjacentDate(direction);

    if (next.isAfter(clean(DateTime.now())) || next.isBefore(DateTime(2000))) {
      return;
    }

    setState(() => selected = next);
    loadProgress(refreshGoal: false);
  }

  

  String get selectPeriodLabel {
    switch (period) {
      case 'Yearly':
        return 'Select Year';
      case 'Monthly':
        return 'Select Month';
      case 'Weekly':
        return 'Select Week';
      default:
        return 'Select Date';
    }
  }

  String get currentPeriodLabel {
    switch (period) {
      case 'Yearly':
        return 'This Year';
      case 'Monthly':
        return 'This Month';
      case 'Weekly':
        return 'This Week';
      default:
        return 'Today';
    }
  }

  Future<void> chooseDate() async {
    DateTime? picked;

    switch (period) {
      case 'Yearly':
        picked = await showYearSelection();
        break;

      case 'Monthly':
        picked = await showMonthSelection();
        break;

      case 'Weekly':
        picked = await showWeekSelection();
        break;

      default:
        picked = await showDatePicker(
          context: context,
          initialDate: clean(selected),
          firstDate: DateTime(2000),
          lastDate: clean(DateTime.now()),
          helpText: 'Select Date',
        );
    }

    if (!mounted || picked == null) return;

    setState(() {
      selected = picked!;
      visibleCount = 10;
    });

    loadProgress(refreshGoal: false);
  }

  // ========================================
  // YEAR PICKER
  // ========================================

  Future<DateTime?> showYearSelection() async {
    final now = DateTime.now();

    return showDialog<DateTime>(
      context: context,

      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;

        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),

          title: const Text('Select Year'),

          content: SizedBox(
            width: 310,

            height: 290,

            child: YearPicker(
              firstDate: DateTime(2000),

              lastDate: now,

              selectedDate: selected,

              onChanged: (value) {
                Navigator.pop(dialogContext, DateTime(value.year));
              },
            ),
          ),

          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),

              child: Text('Cancel', style: TextStyle(color: colors.primary)),
            ),
          ],
        );
      },
    );
  }

  // ========================================
  // MONTH PICKER
  // ========================================

  Future<DateTime?> showMonthSelection() async {
    final now = DateTime.now();

    int displayYear = selected.year;

    return showDialog<DateTime>(
      context: context,

      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, updateDialog) {
            final colors = Theme.of(context).colorScheme;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),

              title: const Text('Select Month'),

              content: SizedBox(
                width: 310,

                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Previous year',

                          onPressed: displayYear <= 2000
                              ? null
                              : () => updateDialog(() => displayYear--),

                          icon: const Icon(Icons.chevron_left),
                        ),

                        Expanded(
                          child: Text(
                            '$displayYear',

                            textAlign: TextAlign.center,

                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),

                        IconButton(
                          tooltip: 'Next year',

                          onPressed: displayYear >= now.year
                              ? null
                              : () => updateDialog(() => displayYear++),

                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    GridView.builder(
                      shrinkWrap: true,

                      physics: const NeverScrollableScrollPhysics(),

                      itemCount: 12,

                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,

                            crossAxisSpacing: 8,

                            mainAxisSpacing: 8,

                            childAspectRatio: 1.7,
                          ),

                      itemBuilder: (context, index) {
                        final month = index + 1;

                        final disabled =
                            displayYear == now.year && month > now.month;

                        final active =
                            displayYear == selected.year &&
                            month == selected.month;

                        return Material(
                          color: active
                              ? colors.primary
                              : colors.surfaceContainerHighest,

                          borderRadius: BorderRadius.circular(12),

                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),

                            onTap: disabled
                                ? null
                                : () => Navigator.pop(
                                    dialogContext,

                                    DateTime(displayYear, month),
                                  ),

                            child: Center(
                              child: Text(
                                months[index],

                                style: TextStyle(
                                  fontWeight: FontWeight.w600,

                                  color: disabled
                                      ? colors.onSurface.withAlpha(75)
                                      : active
                                      ? colors.onPrimary
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),

                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ========================================
  // WEEK PICKER
  // ========================================

  Future<DateTime?> showWeekSelection() async {
    final now = clean(DateTime.now());

    DateTime displayMonth = DateTime(selected.year, selected.month);

    return showDialog<DateTime>(
      context: context,

      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, updateDialog) {
            final colors = Theme.of(context).colorScheme;

            final firstWeek = shiftDays(displayMonth, 1 - displayMonth.weekday);

            final lastDay = DateTime(
              displayMonth.year,

              displayMonth.month + 1,

              0,
            );

            final weeks = <DateTime>[];

            for (
              DateTime day = firstWeek;

              !day.isAfter(lastDay);

              day = shiftDays(day, 7)
            ) {
              weeks.add(day);
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),

              title: const Text('Select Week'),

              content: SizedBox(
                width: 310,

                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Previous month',

                          onPressed:
                              displayMonth.year == 2000 &&
                                  displayMonth.month == 1
                              ? null
                              : () => updateDialog(() {
                                  displayMonth = DateTime(
                                    displayMonth.year,

                                    displayMonth.month - 1,
                                  );
                                }),

                          icon: const Icon(Icons.chevron_left),
                        ),

                        Expanded(
                          child: Text(
                            '${months[displayMonth.month - 1]} '
                            '${displayMonth.year}',

                            textAlign: TextAlign.center,

                            style: const TextStyle(
                              fontSize: 17,

                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),

                        IconButton(
                          tooltip: 'Next month',

                          onPressed:
                              !DateTime(
                                displayMonth.year,

                                displayMonth.month + 1,
                              ).isAfter(now)
                              ? () => updateDialog(() {
                                  displayMonth = DateTime(
                                    displayMonth.year,

                                    displayMonth.month + 1,
                                  );
                                })
                              : null,

                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),

                    TextButton.icon(
                      icon: const Icon(Icons.calendar_month_outlined, size: 18),

                      label: const Text('Jump to month'),

                      onPressed: () async {
                        final date = await showMonthSelection();

                        if (!context.mounted || date == null) return;

                        updateDialog(() {
                          displayMonth = date;
                        });
                      },
                    ),

                    const SizedBox(height: 8),

                    for (final week in weeks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),

                        child: Builder(
                          builder: (context) {
                            final weekEnd = shiftDays(week, 6);

                            final active =
                                dateKey(week) ==
                                dateKey(
                                  shiftDays(
                                    clean(selected),

                                    1 - selected.weekday,
                                  ),
                                );

                            final disabled = week.isAfter(now);

                            return Material(
                              color: active
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerHighest.withAlpha(
                                      100,
                                    ),

                              borderRadius: BorderRadius.circular(12),

                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),

                                onTap: disabled
                                    ? null
                                    : () => Navigator.pop(
                                        dialogContext,

                                        week.isBefore(DateTime(2000))
                                            ? DateTime(2000)
                                            : week,
                                      ),

                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,

                                    vertical: 14,
                                  ),

                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.date_range_outlined,

                                        size: 20,

                                        color: disabled
                                            ? colors.onSurface.withAlpha(75)
                                            : colors.primary,
                                      ),

                                      const SizedBox(width: 10),

                                      Expanded(
                                        child: Text(
                                          '${week.day} '
                                          '${months[week.month - 1]}'
                                          ' - '
                                          '${weekEnd.day} '
                                          '${months[weekEnd.month - 1]}',

                                          style: TextStyle(
                                            fontWeight: active
                                                ? FontWeight.bold
                                                : FontWeight.normal,

                                            color: disabled
                                                ? colors.onSurface.withAlpha(75)
                                                : colors.onSurface,
                                          ),
                                        ),
                                      ),

                                      if (active)
                                        Icon(
                                          Icons.check_circle,

                                          color: colors.primary,

                                          size: 20,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),

              scrollable: true,

              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),

                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void jumpToday() {
    setState(() => selected = DateTime.now());
    loadProgress(refreshGoal: false);
  }

  String courseName(Map<String, dynamic> s) =>
      s['CourseName']?.toString() ?? 'Course unavailable';

  

  String courseKey(Map<String, dynamic> s) => s['StudentCourseID'].toString();

  Map<String, String> get courseOptions => {
    'All': 'All Courses',
    for (final s in sessions) courseKey(s): courseName(s),
  };

  List<Map<String, dynamic>> get courseSessions => sessions.where((s) {
    return courseFilter == 'All' || courseKey(s) == courseFilter;
  }).toList();

  List<Map<String, dynamic>> get filteredSessions => courseSessions.where((s) {
    return statusFilter == 'All' || s['Status'] == statusFilter;
  }).toList();

  int countStatus(String status) =>
      courseSessions.where((s) => s['Status'] == status).length;

  int timeSeconds(Object? raw) {
    final parts = raw.toString().split(':');

    if (parts.length < 2) return 0;

    return (int.tryParse(parts[0]) ?? 0) * 3600 +
        (int.tryParse(parts[1]) ?? 0) * 60 +
        (parts.length > 2 ? (double.tryParse(parts[2]) ?? 0).floor() : 0);
  }

  int scheduledSeconds(Map<String, dynamic> s) {
    final duration = timeSeconds(s['EndTime']) - timeSeconds(s['StartTime']);

    return duration > 0 ? duration : 0;
  }

  int studiedSeconds(Map<String, dynamic> s) {
    final raw = s['StudiedSeconds'];

    if (raw == null) return 0;

    final value = raw is num ? raw.toInt() : int.tryParse(raw.toString()) ?? 0;

    return value.clamp(0, scheduledSeconds(s)).toInt();
  }

  int get actualSeconds =>
      courseSessions.fold<int>(0, (sum, s) => sum + studiedSeconds(s));

  int get plannedSeconds =>
      courseSessions.fold<int>(0, (sum, s) => sum + scheduledSeconds(s));

  double get completionRate {
    if (courseSessions.isEmpty) return 0;

    return countStatus('Completed') / courseSessions.length;
  }

  String durationLabel(int seconds) {
    if (seconds < 60 && seconds > 0) {
      return '${seconds}s';
    }

    final minutes = seconds ~/ 60;
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;

    if (hours == 0) return '${remainder}m';
    if (remainder == 0) return '${hours}h';

    return '${hours}h ${remainder}m';
  }

  String clockLabel(Object? raw) {
    final seconds = timeSeconds(raw);
    final hour = seconds ~/ 3600;
    final minute = (seconds ~/ 60) % 60;

    return TimeOfDay(
      hour: hour.clamp(0, 23).toInt(),
      minute: minute,
    ).format(context);
  }

  Color statusColor(String status) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    switch (status) {
      case 'Completed':
        return dark ? const Color(0xFF81D7A3) : const Color(0xFF29995B);
      case 'Missed':
        return dark ? const Color(0xFFFF9A9A) : const Color(0xFFD83D48);
      case 'Rescheduled':
        return dark ? const Color(0xFFFFCA80) : const Color(0xFFBD7818);
      default:
        return primary;
    }
  }

  IconData statusIcon(String status) {
    switch (status) {
      case 'Completed':
        return Icons.check_circle_outline;
      case 'Missed':
        return Icons.cancel_outlined;
      case 'Rescheduled':
        return Icons.event_repeat;
      default:
        return Icons.event_available_outlined;
    }
  }

  Widget surface(Widget child) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant.withAlpha(120)),
      ),
      child: child,
    );
  }

  Widget heading(String text) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
  );

  

  Widget compactStatSurface({
    required String label,

    required int count,

    required Color color,

    required IconData icon,

    required VoidCallback onTap,

    required bool selectedCard,
  }) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surface,

      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),

        side: BorderSide(
          color: selectedCard
              ? color.withAlpha(160)
              : colors.outlineVariant.withAlpha(120),
        ),
      ),

      clipBehavior: Clip.antiAlias,

      child: InkWell(
        onTap: onTap,

        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            mainAxisSize: MainAxisSize.min,

            children: [
              Row(
                children: [
                  Container(
                    width: 32,

                    height: 32,

                    decoration: BoxDecoration(
                      color: color.withAlpha(25),

                      borderRadius: BorderRadius.circular(9),
                    ),

                    child: Icon(icon, color: color, size: 20),
                  ),

                  const SizedBox(width: 6),

                  Expanded(
                    child: Text(
                      '$count',

                      textAlign: TextAlign.right,

                      style: TextStyle(
                        color: color,

                        fontSize: 25,

                        fontWeight: FontWeight.w700,

                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 6),

              Text(
                label,

                maxLines: 1,

                overflow: TextOverflow.ellipsis,

                style: TextStyle(
                  fontSize: 13,

                  color: colors.onSurface,

                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget statCard(String status) {
    return compactStatSurface(
      label: status,

      count: countStatus(status),

      color: statusColor(status),

      icon: statusIcon(status),

      selectedCard: statusFilter == status,

      onTap: () {
        setState(() {
          statusFilter = statusFilter == status ? 'All' : status;
          _sessionsExpanded = true;

          visibleCount = 10;
        });
      },
    );
  }

  // ========================================
  // 3. TOTAL SESSION RECORDS
  // ========================================

  Widget totalSessionRecordsCard() {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surface,

      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),

        side: BorderSide(color: colors.outlineVariant.withAlpha(120)),
      ),

      clipBehavior: Clip.antiAlias,

      child: InkWell(
        onTap: () {
          setState(() {
            statusFilter = 'All';
            _sessionsExpanded = true;

            visibleCount = 10;
          });
        },

        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),

          child: Row(
            children: [
              Container(
                width: 36,

                height: 36,

                decoration: BoxDecoration(
                  color: primary.withAlpha(25),

                  borderRadius: BorderRadius.circular(10),
                ),

                child: Icon(
                  Icons.calendar_month_outlined,

                  color: primary,

                  size: 21,
                ),
              ),

              const SizedBox(width: 11),

              Expanded(
                child: Text(
                  'Total Session Records',

                  style: TextStyle(
                    color: colors.onSurface,

                    fontSize: 13,

                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

              const SizedBox(width: 8),

              Text(
                '${courseSessions.length}',

                style: TextStyle(
                  color: primary,

                  fontSize: 27,

                  fontWeight: FontWeight.bold,

                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget periodSelector() {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withAlpha(110),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        children: [
          for (final value in ['Daily', 'Weekly', 'Monthly', 'Yearly'])
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: () => changePeriod(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: period == value
                        ? colors.primary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: period == value
                          ? colors.onPrimary
                          : colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget dateSelector() {
    final colors = Theme.of(context).colorScheme;

    final canGoNext = !adjacentDate(1).isAfter(clean(DateTime.now()));

    final canGoPrevious = !adjacentDate(-1).isBefore(DateTime(2000));

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),

      decoration: BoxDecoration(
        color: colors.surface,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(color: colors.outlineVariant.withAlpha(120)),
      ),

      child: Column(
        mainAxisSize: MainAxisSize.min,

        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous period',

                onPressed: canGoPrevious ? () => navigatePeriod(-1) : null,

                icon: const Icon(Icons.chevron_left_rounded, size: 23),
              ),

              Expanded(
                child: InkWell(
                  onTap: chooseDate,

                  borderRadius: BorderRadius.circular(8),

                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),

                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,

                      children: [
                        Icon(
                          Icons.calendar_month_outlined,
                          size: 19,
                          color: primary,
                        ),

                        const SizedBox(width: 8),

                        Flexible(
                          child: Text(
                            rangeLabel,

                            textAlign: TextAlign.center,

                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              IconButton(
                tooltip: 'Next period',

                onPressed: canGoNext ? () => navigatePeriod(1) : null,

                icon: const Icon(Icons.chevron_right_rounded, size: 23),
              ),
            ],
          ),

          const Divider(height: 1),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [
              TextButton.icon(
                onPressed: chooseDate,

                icon: const Icon(Icons.date_range_outlined, size: 16),

                label: Text(
                  selectPeriodLabel,
                  style: const TextStyle(fontSize: 12),
                ),

                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
              ),

              TextButton(
                onPressed: jumpToday,

                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),

                child: Text(
                  currentPeriodLabel,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget performanceCard() {
    final percent = (completionRate * 100).toStringAsFixed(0);

    return surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading('Learning Performance'),
          const SizedBox(height: 22),
          Row(
            children: [
              SizedBox(
                width: 104,
                height: 104,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CircularProgressIndicator(
                        value: completionRate,
                        strokeWidth: 9,
                        backgroundColor: primary.withAlpha(30),
                        color: primary,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$percent%',
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Completion',
                          style: TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Actual Study Time'),
                    Text(
                      durationLabel(actualSeconds),
                      style: TextStyle(
                        color: primary,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Divider(height: 24),
                    const Text('Scheduled Study Time'),
                    Text(
                      durationLabel(plannedSeconds),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '${countStatus('Completed')} of '
            '${courseSessions.length} sessions completed',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (courseSessions.any((s) => s['StudiedSeconds'] == null))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Some older sessions do not have '
                'recorded study duration.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget activityChart() {
    final values = <int>[];
    final labels = <String>[];

    if (period == 'Daily') {
      for (int i = 0; i < 24; i++) {
        labels.add(i % 6 == 0 ? '$i:00' : '');
        values.add(0);
      }
    } else if (period == 'Yearly') {
      labels.addAll(months);
      values.addAll(List.filled(12, 0));
    } else {
      final count = endDate.difference(startDate).inDays + 1;

      for (int i = 0; i < count; i++) {
        final day = shiftDays(startDate, i);

        labels.add(
          period == 'Weekly'
              ? ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i]
              : i % 5 == 0
              ? '${day.day}'
              : '',
        );

        values.add(0);
      }
    }

    for (final s in courseSessions) {
      final d = DateTime.tryParse(s['ScheduledDate'].toString());

      if (d == null) continue;

      final index = period == 'Daily'
          ? timeSeconds(s['StartTime']) ~/ 3600
          : period == 'Yearly'
          ? d.month - 1
          : clean(d).difference(startDate).inDays;

      if (index >= 0 && index < values.length) {
        values[index] += studiedSeconds(s);
      }
    }

    final maxValue = values.fold<int>(0, (a, b) => a > b ? a : b);

    return surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading('Study Activity'),
          const SizedBox(height: 5),
          Text(
            period == 'Daily'
                ? 'Recorded duration by session start hour'
                : 'Recorded duration by scheduled date',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          if (maxValue == 0)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('No recorded study time.'),
            ),
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 0; i < values.length; i++)
                  Expanded(
                    child: Tooltip(
                      message: durationLabel(values[i]),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: values.length > 12 ? 1 : 4,
                        ),
                        child: Container(
                          height: maxValue == 0
                              ? 2
                              : (values[i] / maxValue * 112)
                                    .clamp(2.0, 112.0)
                                    .toDouble(),
                          decoration: BoxDecoration(
                            color: values[i] == 0
                                ? primary.withAlpha(35)
                                : primary,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 12),
          Row(
            children: [
              for (final label in labels)
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 9),
                    overflow: TextOverflow.visible,
                  ),
                ),
            ],
          ),
          if (maxValue > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Highest: ${durationLabel(maxValue)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget sessionCard(Map<String, dynamic> s) {
    final status = s['Status']?.toString() ?? 'Planned';
    final color = statusColor(status);
    final date = DateTime.tryParse(s['ScheduledDate'].toString());

    final planned = scheduledSeconds(s);
    final actual = studiedSeconds(s);

    return surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withAlpha(24),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(statusIcon(status), color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      courseName(s),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withAlpha(25),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.calendar_today_outlined, size: 15),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  date == null ? 'Date unavailable' : displayDate(date),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.access_time, size: 16),
              const SizedBox(width: 8),
              Text(
                '${clockLabel(s['StartTime'])} - '
                '${clockLabel(s['EndTime'])}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          const Divider(height: 26),
          Row(
            children: [
              const Expanded(
                child: Text('Study progress', style: TextStyle(fontSize: 12)),
              ),
              Text(
                s['StudiedSeconds'] == null
                    ? 'Not recorded'
                    : '${durationLabel(actual)} / '
                          '${durationLabel(planned)}',
                style: TextStyle(
                  color: primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: planned > 0
                ? (actual / planned).clamp(0.0, 1.0).toDouble()
                : 0,
            minHeight: 6,
            borderRadius: BorderRadius.circular(8),
            backgroundColor: primary.withAlpha(25),
            color: color,
          ),
        ],
      ),
    );
  }

  Widget filters() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(courseOptions.keys.join(',') + courseFilter),
          initialValue: courseFilter,
          isExpanded: true,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.menu_book),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
          items: courseOptions.entries.map((entry) {
            return DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              courseFilter = value;
              visibleCount = 10;
            });
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final status in [
              'All',
              'Completed',
              'Missed',
              'Planned',
              'Rescheduled',
            ])
              Padding(
                padding: const EdgeInsets.only(right: 7),
                child: ChoiceChip(
                  label: Text(status),
                  selected: statusFilter == status,
                  onSelected: (_) {
                    setState(() {
                      statusFilter = status;
                      visibleCount = 10;
                    });
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget skeleton() {
    final color = Theme.of(context).colorScheme.outlineVariant.withAlpha(70);

    return Column(
      children: [
        for (final height in [100.0, 170.0, 150.0])
          Container(
            height: height,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(18),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visible = filteredSessions;

    return Scaffold(
      body: UniReportPageBody(
        title: const Text('Study Progress'),
        showTitle: !widget.embedded,
        allowBack: true,
        controls: [],
        child: UniPullRefresh(
          onRefresh: loadProgress,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              if (!widget.embedded) ...[
                Text(
                  'Your study journey',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Track your learning habits and progress.',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 20),
              ],
              periodSelector(),
              const SizedBox(height: 10),
              dateSelector(),
              const SizedBox(height: 12),

              if (loading)
                skeleton()
              else if (error != null)
                surface(
                  Column(
                    children: [
                      Icon(
                        Icons.cloud_off_outlined,
                        size: 36,
                        color: colors.error,
                      ),
                      const SizedBox(height: 12),
                      const Text('Unable to load study progress.'),
                      const SizedBox(height: 6),
                      Text(
                        error!,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      TextButton(
                        onPressed: loadProgress,
                        child: const Text('Try Again'),
                      ),
                    ],
                  ),
                )
              else ...[
                totalSessionRecordsCard(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: statCard('Completed')),
                    const SizedBox(width: 10),
                    Expanded(child: statCard('Missed')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: statCard('Planned')),
                    const SizedBox(width: 10),
                    Expanded(child: statCard('Rescheduled')),
                  ],
                ),
                const SizedBox(height: 14),
                performanceCard(),
                const SizedBox(height: 18),
                activityChart(),
                const SizedBox(height: 16),
                _appliedCourseInsights(),
                const SizedBox(height: 12),
                _progressDetailCard(
                  title: 'Study Sessions',
                  subtitle:
                      '${visible.length} records · ${statusFilter == 'All' ? 'All statuses' : statusFilter}',
                  icon: Icons.event_note_outlined,
                  expanded: _sessionsExpanded,
                  onToggle: () =>
                      setState(() => _sessionsExpanded = !_sessionsExpanded),
                  children: [
                    filters(),
                    const SizedBox(height: 14),

                    if (visible.isEmpty)
                      surface(
                        Column(
                          children: [
                            Icon(
                              Icons.event_busy_outlined,
                              size: 42,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            heading('No study sessions'),
                            const SizedBox(height: 6),
                            const Text(
                              'Try another date or filter.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),

                    for (final s in visible.take(visibleCount))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: sessionCard(s),
                      ),

                    if (visible.length > visibleCount)
                      OutlinedButton.icon(
                        onPressed: () => setState(() => visibleCount += 10),
                        icon: const Icon(Icons.keyboard_arrow_down),
                        label: const Text('Load more'),
                      ),

                    if (visible.isNotEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            'Showing ${visible.length < visibleCount ? visible.length : visibleCount}'
                            ' of ${visible.length} sessions',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              _academicGoalSummary(),
            ],
          ),
        ),
      ),
    );
  }
}
