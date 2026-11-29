// UX_INSIGHTS_UNIFORM_V1
// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import 'package:flutter/material.dart';

import '../../services/study_timetable_service.dart';

/// Converts decimal study hours into hours and minutes.
/// Calculation data remains unchanged.
String studyTimeLabel(dynamic hours) {
  final value = double.tryParse(hours?.toString() ?? '');

  if (value == null || !value.isFinite || value < 0) {
    return 'Not available';
  }

  final totalMinutes = (value * 60).round();
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;

  if (h == 0) return '$m mins';
  if (m == 0) return '$h ${h == 1 ? 'hr' : 'hrs'}';

  return '$h ${h == 1 ? 'hr' : 'hrs'} $m mins';
}

Color insightRiskColor(dynamic risk) {
  switch (risk?.toString().toLowerCase()) {
    case 'high':
      return const Color(0xFFD84C4C);
    case 'medium':
      return const Color(0xFFD48A20);
    case 'low':
      return const Color(0xFF229B59);
    default:
      return const Color(0xFF667085);
  }
}

class StudyInsightsPage extends StatefulWidget {
  final List<Map<String, dynamic>> summaries;

  const StudyInsightsPage({super.key, required this.summaries});

  @override
  State<StudyInsightsPage> createState() => _StudyInsightsPageState();
}

class _StudyInsightsPageState extends State<StudyInsightsPage> {
  static const blue = Color(0xFF3157C7);

  late Future<List<Map<String, dynamic>>> _recommendations;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _recommendations = StudyTimetableService.studyRecommendations();
  }

  List<String> _strings(dynamic value) {
    if (value is! List) return const [];

    return value
        .where((item) => item != null)
        .map((item) => item.toString())
        .where((item) => item.trim().isNotEmpty)
        .toList();
  }

  double _score(dynamic value) {
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  Map<String, dynamic>? _matchedRecommendation(
    Map<String, dynamic> summary,
    List<Map<String, dynamic>> recommendations,
  ) {
    final name = summary['name']?.toString().trim().toLowerCase() ?? '';

    for (final item in recommendations) {
      final courseName =
          item['CourseName']?.toString().trim().toLowerCase() ?? '';

      if (courseName.isNotEmpty && courseName == name) {
        return item;
      }
    }

    return null;
  }

  Widget _explanation(Map<String, dynamic>? recommendation) {
    if (recommendation == null) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'Detailed rule-based explanation is unavailable '
          'for this course. Please refresh and try again.',
          style: TextStyle(fontSize: 12),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final reasons = _strings(recommendation['Reasons']);
    final actions = _strings(recommendation['Actions']);
    final rules = _strings(recommendation['TriggeredRules']);

    final focus = recommendation['FocusAction']?.toString();

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (reasons.isNotEmpty) ...[
            Text('Why?', style: TextStyle(fontWeight: FontWeight.bold, color: scheme.primary)),
            const SizedBox(height: 7),
            for (final reason in reasons) _bullet(reason, Icons.info_outline),
            const SizedBox(height: 12),
          ],

          if (actions.isNotEmpty) ...[
            Text('Suggested Actions', style: TextStyle(fontWeight: FontWeight.bold, color: scheme.primary)),
            const SizedBox(height: 7),
            for (final action in actions)
              _bullet(action, Icons.check_circle_outline),
            const SizedBox(height: 12),
          ],

          if (focus != null && focus.trim().isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(focus, style: const TextStyle(fontSize: 12)),
            ),

          if (rules.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Triggered Rules',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final rule in rules)
                  Chip(
                    label: Text(
                      rule.replaceAll('_', ' ').toLowerCase(),
                      style: const TextStyle(fontSize: 10),
                    ),
                    backgroundColor: scheme.surfaceContainerHighest,
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],

          if (reasons.isEmpty &&
              actions.isEmpty &&
              rules.isEmpty &&
              (focus == null || focus.isEmpty))
            const Text(
              'No detailed explanation was returned '
              'for this recommendation.',
              style: TextStyle(fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _bullet(String content, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              content,
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _courseCard(
    Map<String, dynamic> summary,
    Map<String, dynamic>? recommendation, {
    bool featured = false,
  }) {
    final risk = recommendation?['RiskLevel'] ?? summary['risk'];
    final hours = recommendation?['RecommendedHours'] ?? summary['hours'];
    final priority = recommendation?['PriorityScore'] ?? summary['priority'];

    final score = _score(priority);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final riskColor = dark
        ? Color.lerp(insightRiskColor(risk), Colors.white, 0.35)!
        : insightRiskColor(risk);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
          unselectedWidgetColor: scheme.primary,
        ),
        child: ExpansionTile(
          iconColor: scheme.primary,
          collapsedIconColor: scheme.primary,
          tilePadding: const EdgeInsets.all(16),
          childrenPadding: EdgeInsets.zero,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (featured) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('Top study priority', style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w600, color: scheme.primary,
                  )),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                '${summary['name']}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                risk == 'Pending' ? 'Risk pending' : '${risk ?? 'Unknown'} Risk',
                style: TextStyle(
                  fontSize: 12,
                  color: riskColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                studyTimeLabel(hours),
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                  color: scheme.primary,
                ),
              ),
              Text(
                'Recommended per week',
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Priority Score: ${score.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Why this recommendation?',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
          children: [
            Container(
              width: double.infinity,
              color: scheme.surfaceContainerLow,
              child: _explanation(recommendation),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: UniReportPageBody(title: const Text('Study Insights'), allowBack: true, controls: [
          
        ], child: SafeArea(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _recommendations,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) return const UniReportSkeleton();
            final data = snapshot.data ?? [];

            final summaries = [...widget.summaries];

            summaries.sort(
              (a, b) => _score(b['priority']).compareTo(_score(a['priority'])),
            );

            return UniPullRefresh(onRefresh: () async { setState(_load); await _recommendations; }, child: ListView(physics: const AlwaysScrollableScrollPhysics(), 
              padding: const EdgeInsets.all(18),
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome, color: blue),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Your Study Insights',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Personalised recommendations '
                  'based on your academic information.',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
                const SizedBox(height: 18),

                if (snapshot.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: LinearProgressIndicator(),
                  ),

                if (snapshot.hasError)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      'Could not load rule-based explanations. '
                      'Check your connection and pull down to refresh.\n'
                      '${snapshot.error}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFD84C4C),
                      ),
                    ),
                  ),

                for (int i = 0; i < summaries.length; i++)
                  _courseCard(
                    summaries[i],
                    _matchedRecommendation(summaries[i], data),
                    featured: i == 0,
                  ),
              ],
            ));
          },
        ),
      )),
    );
  }
}
