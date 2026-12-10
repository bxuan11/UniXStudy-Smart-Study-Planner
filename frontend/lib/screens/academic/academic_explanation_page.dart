
import '../../theme/report_ui.dart';
import 'package:flutter/material.dart';
import '../../services/study_timetable_service.dart';
import '../../services/fast_api_cache.dart';

class AcademicExplanationPage extends StatefulWidget {
  const AcademicExplanationPage({
    super.key,
    required this.course,
    required this.riskMode,
  });
  final Map<String, dynamic> course;
  final bool riskMode;
  @override
  State<AcademicExplanationPage> createState() =>
      _AcademicExplanationPageState();
}

class _AcademicExplanationPageState extends State<AcademicExplanationPage> {
  late Map<String, dynamic> row;
  bool loading = false;
  String? error;
  @override
  void initState() {
    super.initState();
    row = widget.course;
  }

  Future<void> refresh() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      FastApiCache.clear();
      final rows = await StudyTimetableService.studyRecommendations();
      final updated = rows.firstWhere(
        (r) =>
            r['StudentCourseID'].toString() ==
            row['StudentCourseID'].toString(),
      );
      if (!mounted) return;
      setState(() => row = Map<String, dynamic>.from(updated));
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Unable to refresh this course. Previous values are shown.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String show(dynamic x, [String suffix = '']) =>
      x == null ? 'Not available' : '$x$suffix';
  Map<String, dynamic> map(dynamic x) =>
      x is Map ? Map<String, dynamic>.from(x) : {};
  Widget line(String label, dynamic value, [String suffix = '']) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            show(value, suffix),
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  Widget section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
  

  String _insightNumber(dynamic value) {
    final n = double.tryParse(value?.toString() ?? '');
    if (n == null || !n.isFinite) return 'Not available';

    return n
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _insightDuration(dynamic value) {
    final n = double.tryParse(value?.toString() ?? '');

    if (n == null || !n.isFinite || n < 0) {
      return 'Not available';
    }

    final minutes = (n * 60).round();
    final h = minutes ~/ 60;
    final m = minutes % 60;

    if (h == 0) return '$m min';
    if (m == 0) return '$h hr';

    return '$h hr $m min';
  }

  Widget _insightCard(List<Widget> children) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _insightRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _insightHeading(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _insightAction(IconData icon, String title, String description) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: colors.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  
  Widget _explanationPanel({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> children,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey<String>('insight-$title'),
        initiallyExpanded: false,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 15),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 21, color: colors.onPrimaryContainer),
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            color: colors.onSurfaceVariant,
          ),
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _explanationNote(String message, {Color? accent}) {
    final colors = Theme.of(context).colorScheme;
    final ink = accent ?? colors.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(fontSize: 12, height: 1.5, color: colors.onSurface),
      ),
    );
  }

  Widget _riskContribution(
    String title,
    dynamic raw,
    double maxPoints,
    String explanation,
  ) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final points = double.tryParse(raw?.toString() ?? '');
    final valid = points != null && points.isFinite && points >= 0;
    final fraction = valid
        ? (points / maxPoints).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final accent = fraction >= .7
        ? (dark ? Colors.red.shade300 : Colors.red.shade700)
        : fraction >= .4
        ? (dark ? Colors.amber.shade300 : Colors.orange.shade800)
        : (dark ? Colors.green.shade300 : Colors.green.shade700);
    return Padding(
      padding: const EdgeInsets.only(top: 13, bottom: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                valid
                    ? '${_insightNumber(points)} / ${_insightNumber(maxPoints)}'
                    : 'Not available',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: valid ? accent : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (valid) ...[
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              color: accent,
              borderRadius: BorderRadius.circular(8),
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ],
          const SizedBox(height: 5),
          Text(
            explanation,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _insightContent(Map<String, dynamic> data) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    double? number(String key) {
      final n = double.tryParse(data[key]?.toString() ?? '');
      return n != null && n.isFinite ? n : null;
    }

    String percent(String key) {
      final n = number(key);
      return n == null ? 'Not available' : '${_insightNumber(n)}%';
    }

    final course = data['CourseName']?.toString() ?? 'Course details';

    final risk = data['RiskLevel']?.toString() ?? 'Insufficient Data';

    final riskScore = number('RiskScoreValue');
    final quiz = number('QuizAverage');
    final midterm = number('MidtermAverage');

    final days = number('DaysToExam');

    final base = number('RecommendedHours');
    final suggested = number('SuggestedStudyHours') ?? base;

    final logged = number('StudyHoursLogged');

    final recovery = number('AdditionalRecoveryHours');
    final goal = number('GoalAdditionalHours');

    final remaining = suggested != null && logged != null
        ? (suggested - logged).clamp(0.0, suggested).toDouble()
        : null;

    final progress = suggested != null && suggested > 0 && logged != null
        ? (logged / suggested).clamp(0.0, 1.0).toDouble()
        : 0.0;

    final riskColor = switch (risk.toLowerCase()) {
      'high' => dark ? Colors.red.shade300 : Colors.red.shade700,
      'medium' => dark ? Colors.amber.shade300 : Colors.orange.shade800,
      'low' => dark ? Colors.green.shade300 : Colors.green.shade700,
      _ => colors.onSurfaceVariant,
    };

    final breakdown = data['RiskBreakdown'] is Map
        ? Map<String, dynamic>.from(data['RiskBreakdown'] as Map)
        : <String, dynamic>{};

    final missedCount = double.tryParse(
      breakdown['UnresolvedMissedCount']?.toString() ?? '',
    );
    final appliedPenalty = double.tryParse(
      breakdown['AppliedMissedPenalty']?.toString() ?? '',
    );
    final actions = <Widget>[];

    if (missedCount != null &&
        missedCount > 0 &&
        (recovery == null || recovery <= 0)) {
      actions.add(
        _insightAction(
          Icons.update_rounded,
          'Review missed sessions',
          'You have ${_insightNumber(missedCount)} unresolved missed attempts. Open your planner to review recovery options.',
        ),
      );
    }

    if (quiz != null && quiz < 60) {
      actions.add(
        _insightAction(
          Icons.menu_book_outlined,
          'Improve your quiz results',
          'Review incorrect answers and practise similar questions before your next quiz.',
        ),
      );
    }

    if (midterm != null && midterm < 60) {
      actions.add(
        _insightAction(
          Icons.assignment_outlined,
          'Revise your midterm topics',
          'Revisit difficult chapters and practise questions from your midterm syllabus.',
        ),
      );
    }

    if (risk.toLowerCase() == 'high') {
      actions.add(
        _insightAction(
          Icons.priority_high_rounded,
          'Prioritise this course',
          'Include this course in your next personalised study plan.',
        ),
      );
    }

    if (days != null && days > 0 && days <= 14) {
      actions.add(
        _insightAction(
          Icons.event_outlined,
          'Prepare for your examination',
          'Schedule revision and practice sessions before your examination date.',
        ),
      );
    }

    if (remaining != null && remaining > 0) {
      actions.add(
        _insightAction(
          Icons.timer_outlined,
          'Complete your weekly target',
          'Aim to study another ${_insightDuration(remaining)} within this week.',
        ),
      );
    }

    if (recovery != null && recovery > 0) {
      actions.add(
        _insightAction(
          Icons.update_rounded,
          'Recover missed study time',
          'Your suggested target includes ${_insightDuration(recovery)} of additional recovery study. Review outstanding missed sessions in the planner.',
        ),
      );
    }

    if (risk.toLowerCase() == 'low' && actions.isEmpty) {
      actions.add(
        _insightAction(
          Icons.check_circle_outline,
          'Maintain your progress',
          'Continue following your study timetable and record new assessment results.',
        ),
      );
    }

    if (base == null) {
      actions.add(
        _insightAction(
          Icons.edit_note,
          'Complete your academic information',
          'Add valid assessment results, credit hours and a future examination date.',
        ),
      );
    }

    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              course,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              '${_insightNumber(data['CreditHours'])} credits'
              ' | ${days == null
                  ? 'Exam date not available'
                  : days == 0
                  ? 'Exam today'
                  : days < 0
                  ? 'Exam date passed'
                  : 'Exam in ${_insightNumber(days)} days'}',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),

      _insightCard([
        Row(
          children: [
            Icon(Icons.shield_outlined, color: riskColor, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    risk == 'Insufficient Data' ? risk : '$risk Risk',
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: riskColor,
                    ),
                  ),
                  const Text(
                    'Your current risk level',
                    style: TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
            if (riskScore != null)
              Text(
                '${_insightNumber(riskScore)}/100',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (risk.toLowerCase() == 'high')
          Text(
            'This course needs additional attention. Follow your personalised improvement plan.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: colors.onSurfaceVariant,
            ),
          )
        else if (risk.toLowerCase() == 'medium')
          const Text(
            'Improve your assessment performance and maintain consistent study progress.',
          )
        else if (risk.toLowerCase() == 'low')
          const Text('Continue your current study routine.'),
      ]),

      Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: colors.primary,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Weekly Study Target',
              style: TextStyle(color: colors.onPrimary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Text(
              _insightDuration(suggested),
              style: TextStyle(
                color: colors.onPrimary,
                fontSize: 29,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            if (logged != null && suggested != null) ...[
              LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                color: colors.onPrimary,
                backgroundColor: colors.onPrimary.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Time Studied',
                        style: TextStyle(color: colors.onPrimary, fontSize: 11),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _insightDuration(logged),
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Time Left to Study',
                        style: TextStyle(color: colors.onPrimary, fontSize: 11),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _insightDuration(remaining),
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      _insightCard([
        _insightHeading('Recorded Assessment Results'),
        for (final item in <String, String>{
          'QuizAverage': 'Average Quiz Score',
          'MidtermAverage': 'Average Midterm Score',
          'LatestScoreAverage': 'Overall Recorded Average',
        }.entries) ...[
          _insightRow(item.value, percent(item.key)),
          if (number(item.key) != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(
                value: (number(item.key)! / 100).clamp(0.0, 1.0).toDouble(),
                minHeight: 5,
                borderRadius: BorderRadius.circular(8),
                color: number(item.key)! < 60
                    ? (dark ? Colors.amber.shade300 : Colors.orange.shade800)
                    : colors.primary,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ),
        ],
      ]),

      if (actions.isNotEmpty)
        _insightCard([_insightHeading('What You Can Do Next'), ...actions]),

      Padding(
        padding: const EdgeInsets.fromLTRB(2, 5, 2, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Understand Your Plan',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'See why your risk level and study target were recommended.',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      _explanationPanel(
        title: 'Why is this my risk level?',
        subtitle: 'See which factors affect your risk',
        icon: Icons.shield_outlined,
        children: [
          _explanationNote(
            'A higher risk score means more academic risk. These bars show risk points, not exam marks. A fuller bar means more of the factor’s available risk points.',
          ),
          _riskContribution(
            'Quiz results',
            breakdown['QuizRisk'],
            30,
            'Lower quiz marks can increase your risk.',
          ),
          _riskContribution(
            'Midterm results',
            breakdown['MidtermRisk'],
            35,
            'Lower midterm marks can increase your risk.',
          ),
          _riskContribution(
            'Exam countdown',
            breakdown['UrgencyRisk'],
            20,
            'An approaching exam can increase the need for revision.',
          ),
          _riskContribution(
            'Study time',
            breakdown['EffortRisk'],
            15,
            'Insufficient study time can increase your risk.',
          ),
          if (missedCount != null && missedCount > 0) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: colors.error,
                        size: 19,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Missed study sessions',
                          style: TextStyle(
                            color: colors.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _insightRow(
                    'Unresolved missed attempts',
                    _insightNumber(missedCount),
                  ),
                  if (appliedPenalty != null)
                    _insightRow(
                      'Extra risk points',
                      '+${_insightNumber(appliedPenalty)}',
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    'Use Auto Adjust in your planner to review missed sessions. Completing recovery sessions can reduce the penalty.',
                    style: TextStyle(fontSize: 12, height: 1.45),
                  ),
                ],
              ),
            ),
          ],
          if (riskScore != null) ...[
            const SizedBox(height: 12),
            _insightRow(
              'Final risk score',
              '${_insightNumber(riskScore)} / 100',
            ),
            Text(
              'The final score uses the system’s risk rules and applicable penalties.',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
      _explanationPanel(
        title: 'Why these study hours?',
        subtitle: 'Understand your weekly study target',
        icon: Icons.schedule_outlined,
        children: [
          _explanationNote(
            'Your study target is based on the course information, academic results and applicable study adjustments.',
          ),
          const SizedBox(height: 8),
          _insightRow('Recommended study time', _insightDuration(base)),
          if (recovery != null)
            _insightRow(
              'Extra time for missed sessions',
              _insightDuration(recovery),
            ),
          if (goal != null)
            _insightRow('Extra time for your goal', _insightDuration(goal)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Weekly study target',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _insightDuration(suggested),
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          if (goal != null && goal > 0) ...[
            const SizedBox(height: 10),
            _explanationNote(
              'Extra revision can still be recommended even when your estimated GPA meets your goal. Predicted grades are not official results.',
            ),
          ],
          if (breakdown['PreferredStudyPeriod'] != null) ...[
            const SizedBox(height: 10),
            _insightAction(
              Icons.wb_sunny_outlined,
              'Suggested study period',
              breakdown['PreferredStudyPeriod'].toString(),
            ),
          ],
        ],
      ),
      _explanationPanel(
        title: 'Detailed calculations',
        subtitle: 'Risk points, planning rules and formulas',
        icon: Icons.calculate_outlined,
        children: [
          _explanationNote(
            'These are the detailed values returned by the system. Study priority is a planning score, not an exam mark.',
          ),
          const SizedBox(height: 12),
          const Divider(),
          _insightHeading('Your Risk Score'),
          _insightRow('Total Risk Score', '${_insightNumber(riskScore)} / 100'),
          
          if (breakdown['MissedPenalty'] != null) ...[
            _insightRow(
              'Base Risk Score',
              '${_insightNumber(breakdown['BaseRiskScore'])} / 100',
            ),
            _insightRow(
              'Unresolved Missed Attempts',
              _insightNumber(breakdown['UnresolvedMissedCount']),
            ),
            _insightRow(
              'Missed Session Penalty',
              '+${_insightNumber(breakdown['MissedPenalty'])} points',
            ),
            _insightRow(
              'Applied Penalty',
              '+${_insightNumber(breakdown['AppliedMissedPenalty'])} points',
            ),
            if ((double.tryParse('${breakdown['UnresolvedMissedCount']}') ??
                    0) >
                0)
              const Text(
                'Complete recovery sessions to reduce the missed-session penalty. Use Auto Adjust in the timetable.',
              ),
            if (breakdown['PreferredStudyPeriod'] != null)
              _insightRow(
                'Suggested Study Period',
                breakdown['PreferredStudyPeriod'].toString(),
              ),
          ],
          _insightRow(
            'Risk from Quiz Results',
            '${_insightNumber(breakdown['QuizRisk'])} / 30',
          ),
          _insightRow(
            'Risk from Midterm Results',
            '${_insightNumber(breakdown['MidtermRisk'])} / 35',
          ),
          _insightRow(
            'Risk from Upcoming Exam',
            '${_insightNumber(breakdown['UrgencyRisk'])} / 20',
          ),
          _insightRow(
            'Risk from Low Study Time',
            '${_insightNumber(breakdown['EffortRisk'])} / 15',
          ),
          _insightRow('Study Priority', _insightNumber(data['PriorityScore'])),
          for (final entry in data.entries)
            if ([
                  'WeightedRiskLevel',
                  'WeightedClassification',
                  'RiskDecisionReason',
                  'EarlyRiskReason',
                  'RiskReason',
                ].contains(entry.key) &&
                entry.value != null)
              _insightRow(
                entry.key.replaceAllMapped(
                  RegExp(r'([a-z])([A-Z])'),
                  (m) => '${m[1]} ${m[2]}',
                ),
                entry.value.toString(),
              ),
          const Divider(),
          _insightHeading('Your Study Time'),
          _insightRow('Course Credits', _insightNumber(data['CreditHours'])),
          _insightRow('Average Score', percent('LatestScoreAverage')),
          _insightRow('Recommended Study Time', _insightDuration(base)),
          if (recovery != null)
            _insightRow(
              'Extra Time for Missed Sessions',
              _insightDuration(recovery),
            ),
          if (goal != null)
            _insightRow('Extra Time for Your Goal', _insightDuration(goal)),
          _insightRow('Total Weekly Study Time', _insightDuration(suggested)),
          if (data['Reasons'] is List)
            for (final reason in data['Reasons'] as List)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(
                  reason.toString(),
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
              ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: UniReportPageBody(
        title: Text('Academic Insights'),
        allowBack: true,
        controls: [],
        child: UniPullRefresh(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (loading) const LinearProgressIndicator(minHeight: 2),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _explanationNote(
                    error!,
                    accent: Theme.of(context).colorScheme.error,
                  ),
                ),
              ..._insightContent(Map<String, dynamic>.from(row)),
              FilledButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/timetable'),
                icon: const Icon(Icons.calendar_month_outlined),
                label: const Text('Open Study Planner'),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
