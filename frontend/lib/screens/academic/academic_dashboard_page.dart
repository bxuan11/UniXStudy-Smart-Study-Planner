// UX_PAGE_ALIGNMENT_V1
// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import '../../widgets/app_popup.dart';
import '../../services/fast_api_cache.dart';
import 'academic_explanation_page.dart';
import 'package:flutter/material.dart';

import '../../services/enrollment_service.dart';
import '../../services/study_timetable_service.dart';

class AcademicDashboardPage extends StatefulWidget {
  const AcademicDashboardPage({
    super.key,
    this.embedded = false,
    this.riskOnly = false,
  });

  final bool embedded;
  final bool riskOnly;

  @override
  State<AcademicDashboardPage> createState() => _AcademicDashboardPageState();
}

class _AcademicDashboardPageState extends State<AcademicDashboardPage> {
  // Android USB debugging + ADB reverse tcp:8000

  bool loading = true;
  String? error;

  List<Map<String, dynamic>> courses = [];
  List<Map<String, dynamic>> assessments = [];
  List<Map<String, dynamic>> exams = [];
  List<Map<String, dynamic>> timetables = [];
  List<Map<String, dynamic>> scores = [];

  final List<TextEditingController> creditControllers = [];
  final List<TextEditingController> gradeControllers = [];

  double? calculatedGpa;

  @override
  void initState() {
    super.initState();
    loadDashboard();
  }

  Future<dynamic> apiGet(String path) {
    return EnrollmentService.request('GET', path);
  }

  List<Map<String, dynamic>> asRows(dynamic value) {
    if (value is! List) return [];

    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<void> loadDashboard() async {
    setState(() {
      loading = true;
      error = null;
    });

    try {
      FastApiCache.clear();
      final results = await Future.wait([
        apiGet('/enrollment/my-courses'),
        StudyTimetableService.studyRecommendations(),
        apiGet('/exams/my-exams'),
        apiGet('/study-timetable/my-timetables'),
        apiGet('/scores/my-scores'),
      ]);

      if (!mounted) return;

      setState(() {
        courses = asRows(results[0]);
        assessments = asRows(results[1]);
        exams = asRows(results[2]);
        timetables = asRows(results[3]);
        scores = asRows(results[4]);
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  String field(
    Map<String, dynamic> row,
    List<String> keys, [
    String fallback = '-',
  ]) {
    for (final key in keys) {
      final value = row[key];

      if (value != null && value.toString().isNotEmpty) {
        return value.toString();
      }
    }

    return fallback;
  }

  String courseName(Map<String, dynamic> row) {
    final nested = row['Course'];

    if (nested is Map) {
      final course = Map<String, dynamic>.from(nested);

      return field(course, ['CourseName', 'CourseCode'], 'Unknown Course');
    }

    return field(row, [
      'CourseName',
      'course_name',
      'CourseCode',
    ], 'Unknown Course');
  }

  Widget sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: Colors.indigo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget infoCard({
    required String title,
    required List<String> details,
    Color? color,
  }) {
    final accent = color ?? const Color(0xFF3157C7);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).dividerColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 5,
                height: 24,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF17233D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: Theme.of(context).dividerColor),
          const SizedBox(height: 12),
          ...details.map(
            (detail) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                detail,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: Color(0xFF48556B),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildCourses() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle('My Courses', Icons.menu_book),
        if (courses.isEmpty) const Text('No enrolled courses found.'),
        ...courses.map((course) {
          final nested = course['Course'];

          final data = nested is Map
              ? Map<String, dynamic>.from(nested)
              : course;

          return infoCard(
            title: courseName(course),
            details: [
              'Code: ${field(data, ['CourseCode'])}',
              'Credits: ${field(data, ['CreditHours'])}',
              'Semester: ${field(course, ['Semester'])}',
              'Type: ${EnrollmentService.enrollmentLabel(course)}',
            ],
          );
        }),
      ],
    );
  }

  // CREATIVE_ACADEMIC_CARDS_V3

  String _friendlyHours(dynamic value) {
    final n = double.tryParse(value?.toString() ?? '');
    if (n == null || n < 0) return 'Not available';
    final total = (n * 60).round();
    final hours = total ~/ 60;
    final minutes = total % 60;
    if (hours == 0) return '$minutes min';
    if (minutes == 0) return '$hours hr';
    return '$hours hr $minutes min';
  }

  String _friendlyNumber(dynamic value) {
    final n = double.tryParse(value?.toString() ?? '');
    if (n == null || !n.isFinite) return '—';
    if (n == n.roundToDouble()) return n.toInt().toString();
    return n
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _friendlyDate(dynamic value, {bool time = false}) {
    if (value == null) return 'Not available';
    try {
      final parsed = DateTime.parse(value.toString());
      final date = time ? parsed.toLocal() : parsed;
      String two(int n) => n.toString().padLeft(2, '0');
      final text = '${two(date.day)}/${two(date.month)}/${date.year}';
      return time ? '$text ${two(date.hour)}:${two(date.minute)}' : text;
    } catch (_) {
      return value.toString();
    }
  }

  Color _accentForRisk(String risk) {
    switch (risk.toLowerCase()) {
      case 'high':
        return const Color(0xFFE55A56);
      case 'medium':
        return const Color(0xFFE39B28);
      case 'low':
        return const Color(0xFF21A675);
      default:
        return const Color(0xFF5273E7);
    }
  }

  Widget _modernCard({required Color accent, required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: dark ? 0.48 : 0.26)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: dark ? 0.05 : 0.07),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _dataLabel(String label, String value) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: secondary)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  String _scoreCourseName(Map<String, dynamic> score) {
    final id = score['StudentCourseID']?.toString();

    for (final course in courses) {
      if (course['StudentCourseID']?.toString() == id && id != null) {
        return courseName(course);
      }
    }

    return 'Course not available';
  }

  // UX_RISK_OVERVIEW_V1

  // UX_RISK_SEARCH_DROPDOWN_V1
  String _riskFilter = 'All';
  String _riskSearchQuery = '';
  final TextEditingController _riskSearchController = TextEditingController();

  String _riskLevelOf(Map<String, dynamic> row) {
    final value = field(row, [
      'RiskLevel',
      'risk_level',
    ], '').trim().toLowerCase();

    switch (value) {
      case 'high':
        return 'High';
      case 'medium':
        return 'Medium';
      case 'low':
        return 'Low';
      default:
        return 'Unassessed';
    }
  }

  List<Map<String, dynamic>> get _visibleRiskRows {
    final rows = assessments.where((row) {
      final matchesRisk =
          _riskFilter == 'All' || _riskLevelOf(row) == _riskFilter;

      final query = _riskSearchQuery.trim().toLowerCase();

      final matchesSearch =
          query.isEmpty ||
          courseName(row).toLowerCase().contains(query) ||
          (row['CourseCode']?.toString() ?? '').toLowerCase().contains(query);

      return matchesRisk && matchesSearch;
    }).toList();

    int rank(Map<String, dynamic> row) {
      switch (_riskLevelOf(row)) {
        case 'High':
          return 3;
        case 'Medium':
          return 2;
        case 'Low':
          return 1;
        default:
          return 0;
      }
    }

    double priority(Map<String, dynamic> row) {
      return double.tryParse(row['PriorityScore']?.toString() ?? '') ?? 0;
    }

    rows.sort((x, y) {
      final byRisk = rank(y).compareTo(rank(x));
      if (byRisk != 0) return byRisk;
      return priority(y).compareTo(priority(x));
    });

    return rows;
  }

  Widget _riskToolbar() {
    final colors = Theme.of(context).colorScheme;

    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: colors.outlineVariant),
    );

    const options = ['All', 'High', 'Medium', 'Low', 'Unassessed'];

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 48,
            child: TextField(
              controller: _riskSearchController,
              onChanged: (value) {
                setState(() {
                  _riskSearchQuery = value;
                });
              },
              style: const TextStyle(fontSize: 13),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search course...',
                hintStyle: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
                suffixIcon: _riskSearchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded, size: 17),
                        onPressed: () {
                          _riskSearchController.clear();

                          setState(() {
                            _riskSearchQuery = '';
                          });
                        },
                      ),
                filled: true,
                fillColor: colors.surface,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 14,
                ),
                border: border,
                enabledBorder: border,
              ),
            ),
          ),
        ),

        const SizedBox(width: 8),

        Container(
          width: 122,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _riskFilter,
              isExpanded: true,
              isDense: true,
              borderRadius: BorderRadius.circular(12),
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
              dropdownColor: colors.surface,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.onSurface,
              ),
              items: options.map((option) {
                return DropdownMenuItem<String>(
                  value: option,
                  child: Text(
                    option == 'All' ? 'All Risks' : option,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value == null) return;

                setState(() {
                  _riskFilter = value;
                });
              },
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _riskOverviewWidgets() {
    final colors = Theme.of(context).colorScheme;

    final counts = <String, int>{
      'High': 0,
      'Medium': 0,
      'Low': 0,
      'Unassessed': 0,
    };

    for (final row in assessments) {
      final level = _riskLevelOf(row);
      counts[level] = (counts[level] ?? 0) + 1;
    }

    final assessed = counts['High']! + counts['Medium']! + counts['Low']!;

    final levels = ['High', 'Medium', 'Low'];

    return [
      Text('Know where to focus', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: colors.onSurface)),
      const SizedBox(height: 6),
      Text(
        'Find courses that need attention.',
        style: TextStyle(
          fontSize: 12,
          color: colors.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 18),

      Row(
        children: [
          for (final level in levels)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () {
                    setState(() {
                      _riskFilter = _riskFilter == level ? 'All' : level;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 15,
                      horizontal: 5,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: _accentForRisk(
                          level,
                        ).withValues(alpha: _riskFilter == level ? 1.0 : 0.25),
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${counts[level]}',
                          style: TextStyle(
                            color: _accentForRisk(level),
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$level Risk',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),

      const SizedBox(height: 14),

      _overviewCard(
        title: 'Risk Distribution',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (assessed > 0)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  height: 10,
                  child: Row(
                    children: [
                      for (final level in levels)
                        if (counts[level]! > 0)
                          Expanded(
                            flex: counts[level]!,
                            child: Container(color: _accentForRisk(level)),
                          ),
                    ],
                  ),
                ),
              )
            else
              Text(
                'No assessed courses yet.',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
              ),
            const SizedBox(height: 10),
            Text(
              '$assessed assessed courses',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
            if (counts['Unassessed']! > 0)
              Text(
                '${counts['Unassessed']} courses need more academic data.',
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
          ],
        ),
      ),

      const SizedBox(height: 12),

      _riskToolbar(),

      const SizedBox(height: 14),

      buildAcademicRisk(),

      const SizedBox(height: 10),

      FilledButton.icon(
        onPressed: () {
          Navigator.pushNamed(context, '/timetable');
        },
        icon: const Icon(Icons.calendar_month_outlined),
        label: const Text('Open Study Planner'),
      ),

      const SizedBox(height: 24),
    ];
  }

  Widget buildAcademicRisk() {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle('Academic Risk & Study Hours', Icons.analytics_outlined),
        if (_visibleRiskRows.isEmpty) const Text('No matching courses found.'),
        ..._visibleRiskRows.map((assessment) {
          final risk = field(assessment, [
            'RiskLevel',
            'risk_level',
          ], 'Unknown');
          final accent = _accentForRisk(risk);
          final recommended = field(assessment, [
            'RecommendedStudyHours',
            'RecommendedHours',
            'recommended_hours',
          ], '');
          final weekly = field(assessment, [
            'SuggestedStudyHours',
            'RecommendedHours',
          ], '');
          final priority = field(assessment, [
            'PriorityScore',
            'priority_score',
          ], '');

          return _modernCard(
            accent: accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_graph_rounded, color: accent),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        courseName(assessment),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    '$risk Academic Risk',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _dataLabel(
                        'Recommended study time',
                        _friendlyHours(recommended),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _dataLabel(
                        'Suggested weekly target',
                        _friendlyHours(weekly),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                Divider(color: Theme.of(context).dividerColor),
                const SizedBox(height: 9),
                Text(
                  'Study Priority Score: ${_friendlyNumber(priority)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'A planning score used to compare which subjects '
                  'need attention earlier. It is not an exam mark.',
                  style: TextStyle(color: secondary, fontSize: 11, height: 1.4),
                ),
                const SizedBox(height: 6),
                Text(
                  'Risk Assessment Score: ${_friendlyNumber(field(assessment, ['RiskScoreValue', 'risk_score'], ''))}',
                  style: TextStyle(fontSize: 11, color: secondary),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AcademicExplanationPage(
                            course: assessment,
                            riskMode: true,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.analytics_outlined, size: 18),
                      label: const Text('View Academic Insights'),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget buildExams() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle('Upcoming Exams', Icons.event),
        if (exams.isEmpty) const Text('No exam records found.'),
        ...exams
            .where((exam) => exam['ExamDate'] != null)
            .map(
              (exam) => infoCard(
                title: courseName(exam),
                details: [
                  'Exam Date: ${field(exam, ['ExamDate'])}',
                  'Reminder: ${exam['ReminderSet'] == true ? 'On' : 'Off'}',
                ],
              ),
            ),
      ],
    );
  }

  Widget buildScores() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle('Assessment Results', Icons.workspace_premium_outlined),
        if (scores.isEmpty) const Text('No saved assessment results found.'),
        ...scores.map((score) {
          final earned = double.tryParse(score['Score']?.toString() ?? '');
          final maximum = double.tryParse(score['MaxScore']?.toString() ?? '');

          final valid =
              earned != null &&
              maximum != null &&
              maximum > 0 &&
              earned >= 0 &&
              earned <= maximum;

          final ratio = valid ? earned / maximum : 0.0;
          const accent = Color(0xFF5273E7);

          return _modernCard(
            accent: accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.assignment_turned_in_outlined,
                      color: accent,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        _scoreCourseName(score),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  field(score, ['AssessmentType'], 'Assessment'),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${_friendlyNumber(score['Score'])} / '
                      '${_friendlyNumber(score['MaxScore'])}',
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                    ),
                    const Spacer(),
                    if (valid)
                      Text(
                        '${(ratio * 100).round()}%',
                        style: const TextStyle(
                          color: accent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
                if (valid) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 8,
                      color: accent,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Recorded on ${_friendlyDate(score['RecordedDate'])}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget buildTimetables() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle('Study Timetable History', Icons.calendar_month_outlined),
        if (timetables.isEmpty) const Text('No confirmed timetables found.'),
        ...timetables.map((plan) {
          const accent = Color(0xFF219E92);

          return _modernCard(
            accent: accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined, color: accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Week of ${_friendlyDate(plan['WeekStartDate'])}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _dataLabel(
                  'Planned study time',
                  _friendlyHours(plan['TotalPlannedHours']),
                ),
                const SizedBox(height: 15),
                Divider(color: Theme.of(context).dividerColor),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.history, size: 16, color: accent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Generated on '
                        '${_friendlyDate(plan['GeneratedDate'], time: true)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  void addGpaCourse() {
    setState(() {
      creditControllers.add(TextEditingController());
      gradeControllers.add(TextEditingController());
    });
  }

  void calculateGpa() {
    double totalPoints = 0;
    double totalCredits = 0;

    for (int i = 0; i < creditControllers.length; i++) {
      final credits = double.tryParse(creditControllers[i].text.trim());
      final grade = double.tryParse(gradeControllers[i].text.trim());

      if (credits == null ||
          grade == null ||
          credits <= 0 ||
          grade < 0 ||
          grade > 4) {
        AppPopup.of(context).showSnackBar(
          const SnackBar(
            content: Text('Enter valid credits and grade points (0-4).'),
          ),
        );
        return;
      }

      totalCredits += credits;
      totalPoints += credits * grade;
    }

    if (totalCredits == 0) return;

    setState(() {
      calculatedGpa = totalPoints / totalCredits;
    });
  }

  Widget buildGpaCalculator() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle('GPA Calculator', Icons.calculate),
        const Text('Enter credit hours and grade points for each course.'),
        const SizedBox(height: 10),
        ...List.generate(creditControllers.length, (index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: creditControllers[index],
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Credits ${index + 1}',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: gradeControllers[index],
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Grade Point',
                      hintText: '0.0 - 4.0',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: addGpaCourse,
              icon: const Icon(Icons.add),
              label: const Text('Add Course'),
            ),
            ElevatedButton(
              onPressed: calculateGpa,
              child: const Text('Calculate GPA'),
            ),
          ],
        ),
        if (calculatedGpa != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'Calculated GPA: ${calculatedGpa!.toStringAsFixed(2)}',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.indigo,
              ),
            ),
          ),
      ],
    );
  }

  // UX_COMPACT_SEMESTER_METRICS_V1
  Widget _analysisMetric(
    String label,
    String value,
    IconData icon,
    Color accent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accent, size: 20),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: TextStyle(
                        color: accent,
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _coursePerformance() {
    final result = <Map<String, dynamic>>[];

    for (final course in courses) {
      final id = course['StudentCourseID']?.toString();
      if (id == null) continue;

      double earned = 0;
      double maximum = 0;

      for (final score in scores) {
        if (score['StudentCourseID']?.toString() != id) {
          continue;
        }

        final a = double.tryParse(score['Score']?.toString() ?? '');
        final b = double.tryParse(score['MaxScore']?.toString() ?? '');

        if (a != null && b != null && b > 0 && a >= 0 && a <= b) {
          earned += a;
          maximum += b;
        }
      }

      if (maximum > 0) {
        result.add({
          'name': courseName(course),
          'percentage': (earned / maximum * 100).clamp(0.0, 100.0),
        });
      }
    }

    return result;
  }

  Widget _overviewCard({required String title, required Widget child}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  List<Widget> _overviewWidgets() {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();

    final upcoming = exams.where((exam) {
      final date = DateTime.tryParse(exam['ExamDate']?.toString() ?? '');
      return date != null &&
          !DateTime(
            date.year,
            date.month,
            date.day,
          ).isBefore(DateTime(now.year, now.month, now.day));
    }).length;

    final plannedHours = timetables.fold<double>(
      0,
      (total, plan) =>
          total +
          (double.tryParse(plan['TotalPlannedHours']?.toString() ?? '') ?? 0),
    );

    final performance = _coursePerformance()
      ..sort(
        (a, b) =>
            (b['percentage'] as double).compareTo(a['percentage'] as double),
      );

    final highRisk = assessments
        .where(
          (item) =>
              field(item, ['RiskLevel', 'risk_level'], '').toLowerCase() ==
              'high',
        )
        .length;

    final mediumRisk = assessments
        .where(
          (item) =>
              field(item, ['RiskLevel', 'risk_level'], '').toLowerCase() ==
              'medium',
        )
        .length;

    return [
      if (!widget.embedded) ...[
      const Text(
        'Semester Overview',
        style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 4),
      Text(
        'Track your academic performance.',
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      ),
      const SizedBox(height: 16),
      ],

      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisExtent: 96.0 +
            (MediaQuery.textScalerOf(context).scale(14) - 14)
                .clamp(0.0, 40.0).toDouble() * 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          _analysisMetric(
            'Enrolled Courses',
            '${courses.length}',
            Icons.menu_book_outlined,
            const Color(0xFF5273E7),
          ),
          _analysisMetric(
            'High Risk Subjects',
            '$highRisk',
            Icons.warning_amber_outlined,
            const Color(0xFFD59A27),
          ),
          _analysisMetric(
            'Saved Planned Hours',
            timetables.isEmpty ? '—' : '${plannedHours.toStringAsFixed(1)}h',
            Icons.schedule,
            const Color(0xFF28A968),
          ),
          _analysisMetric(
            'Upcoming Exams',
            '$upcoming',
            Icons.event_note,
            const Color(0xFF8B66D6),
          ),
        ],
      ),

      const SizedBox(height: 15),

      // ANALYSIS_REAL_DATA_V2
      _overviewCard(
        title: 'Academic Risk Distribution',
        child: assessments.isEmpty
            ? Text(
                'No academic risk assessment available.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${assessments.length} academic assessments',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Expanded(child: Text('High Risk')),
                      Text('$highRisk'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: highRisk / assessments.length,
                    minHeight: 9,
                    color: const Color(0xFFD84C4C),
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Expanded(child: Text('Medium Risk')),
                      Text('$mediumRisk'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: mediumRisk / assessments.length,
                    minHeight: 9,
                    color: const Color(0xFFD48A20),
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                  const SizedBox(height: 13),
                  Text(
                    'Other assessments: '
                    '${assessments.length - highRisk - mediumRisk}',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
      ),

      const SizedBox(height: 8),

      Row(
        children: [
          Expanded(
            child: _analysisMetric(
              'Strongest Recorded Course',
              performance.isEmpty
                  ? '—'
                  : '${(performance.first['percentage'] as double).round()}%',
              Icons.trending_up,
              const Color(0xFF28A968),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _analysisMetric(
              'Needs Work (Recorded Scores)',
              performance.isEmpty
                  ? '—'
                  : '${(performance.last['percentage'] as double).round()}%',
              Icons.trending_down,
              const Color(0xFFD66A52),
            ),
          ),
        ],
      ),

      if (performance.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Strongest: ${performance.first['name']}   ·   '
            'Needs work: ${performance.last['name']}',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ),

      const SizedBox(height: 15),

      _overviewCard(
        title: 'Subject Performance',
        child: performance.isEmpty
            ? Text(
                'No recorded assessment scores available.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            : Column(
                children: [
                  for (final item in performance) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${item['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          '${(item['percentage'] as double).round()}%',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (item['percentage'] as double) / 100,
                        minHeight: 8,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ),
      ),

      const SizedBox(height: 15),

      const SizedBox(height: 15),
      _overviewCard(
        title: 'Academic Risk',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('High Risk: $highRisk   ·   Medium Risk: $mediumRisk'),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (context) => SafeArea(
                    child: FractionallySizedBox(
                      heightFactor: 0.75,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [buildAcademicRisk()],
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.analytics_outlined),
              label: const Text('View Risk Details'),
            ),
          ],
        ),
      ),

      const SizedBox(height: 15),

      ExpansionTile(
        title: const Text('Detailed Academic Records'),
        subtitle: const Text(
          'Courses, exams, scores and study plans',
        ),
        children: [
          buildCourses(),

          buildExams(),
          buildScores(),
          buildTimetables(),
        ],
      ),
      const SizedBox(height: 36),
    ];
  }

  @override
  void dispose() {
    _riskSearchController.dispose();
    for (final controller in creditControllers) {
      controller.dispose();
    }

    for (final controller in gradeControllers) {
      controller.dispose();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: UniReportPageBody(title: Text(widget.riskOnly ? 'Academic Risk' : 'Academic Analysis'),
        showTitle: !widget.embedded, allowBack: !widget.embedded, controls: [
          
        ], child: loading
          ? const UniReportSkeleton()
          : error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: loadDashboard,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : UniPullRefresh(
              onRefresh: loadDashboard,
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), 
                padding: EdgeInsets.fromLTRB(18, widget.riskOnly && widget.embedded ? 16 : 20, 18, 20),
                children: widget.riskOnly
                    ? _riskOverviewWidgets()
                    : _overviewWidgets(),
              ),
            )),
    );
  }
}
