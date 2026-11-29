// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import 'package:flutter/material.dart';
import '../../widgets/app_popup.dart';
import '../../services/scores_service.dart';

// UX_COURSE_EXAM_SEPARATION_V1
class CourseAssessmentScoresPage extends StatefulWidget {
  const CourseAssessmentScoresPage({
    super.key,
    required this.studentCourseId,
    required this.courseName,
    required this.courseDetails,
  });

  final int studentCourseId;
  final String courseName;
  final String courseDetails;

  @override
  State<CourseAssessmentScoresPage> createState() => _CourseAssessmentScoresPageState();
}
class _CourseAssessmentScoresPageState extends State<CourseAssessmentScoresPage> {
  final _scoresKey = GlobalKey<_AssessmentScoresSectionState>();
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: UniReportPageBody(title: const Text('Assessment Scores'), allowBack: true, controls: [], child: SafeArea(
        child: UniPullRefresh(onRefresh: () async { await _scoresKey.currentState?.reloadForReport(); }, child: ListView(physics: const AlwaysScrollableScrollPhysics(), 
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.courseName, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(widget.courseDetails, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _AssessmentScoresSection(key: _scoresKey, studentCourseId: widget.studentCourseId),
              ),
            ),
          ],
        )),
      )),
    );
  }
}

class _AssessmentScoresSection extends StatefulWidget {
  final int studentCourseId;
  const _AssessmentScoresSection({super.key, required this.studentCourseId});

  @override
  State<_AssessmentScoresSection> createState() =>
      _AssessmentScoresSectionState();
}

class _AssessmentScoresSectionState extends State<_AssessmentScoresSection> {
  late Future<List<Map<String, dynamic>>> _scoresFuture;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> reloadForReport() async {
    if (_busy) return;
    _refresh();
    await _scoresFuture;
  }

  void _refresh() {
    setState(() {
      _scoresFuture = ScoresService.myScores(
        studentCourseId: widget.studentCourseId,
      );
    });
  }

  void _message(String text) {
    if (!mounted) return;
    AppPopup.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _edit([Map<String, dynamic>? existing]) async {
    if (_busy) return;
    final input = await showDialog<_ScoreInput>(
      context: context,
      builder: (_) => _ScoreDialog(existing: existing),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (existing == null) {
        await ScoresService.addScore(
          studentCourseId: widget.studentCourseId,
          assessmentType: input.type,
          score: input.score,
          maxScore: input.maxScore,
          recordedDate: input.date,
        );
      } else {
        await ScoresService.updateScore(
          scoreId: (existing['ScoreID'] as num).toInt(),
          studentCourseId: widget.studentCourseId,
          assessmentType: input.type,
          score: input.score,
          maxScore: input.maxScore,
          recordedDate: input.date,
        );
      }
      _message(existing == null ? 'Score added' : 'Score updated');
      _refresh();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> score) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete assessment score?'),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ScoresService.deleteScore((score['ScoreID'] as num).toInt());
      _message('Score deleted');
      _refresh();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Assessment Scores',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _edit(),
                icon: const Icon(Icons.add),
                label: const Text('Add Score'),
              ),
            ],
          ),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _scoresFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: UniReportSkeleton(compact: true),
                );
              }
              if (snapshot.hasError) {
                return Column(
                  children: [
                    Text('Unable to load scores: ${snapshot.error}'),
                    TextButton(onPressed: _refresh, child: const Text('Retry')),
                  ],
                );
              }
              final scores = snapshot.data ?? [];
              if (scores.isEmpty) {
                return const Text('No assessment scores recorded yet.');
              }
              return Column(
                children: scores.map((score) {
                  final value = score['Score']?.toString() ?? '-';
                  final max = score['MaxScore']?.toString() ?? '-';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      score['AssessmentType']?.toString() ?? 'Assessment',
                    ),
                    subtitle: Text(
                      '$value / $max · ${score['RecordedDate'] ?? ''}',
                    ),
                    trailing: Wrap(
                      spacing: 0,
                      children: [
                        IconButton(
                          tooltip: 'Edit score',
                          onPressed: _busy ? null : () => _edit(score),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Delete score',
                          onPressed: _busy ? null : () => _delete(score),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ScoreInput {
  final String type;
  final double score;
  final double maxScore;
  final DateTime date;
  const _ScoreInput(this.type, this.score, this.maxScore, this.date);
}

class _ScoreDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _ScoreDialog({this.existing});

  @override
  State<_ScoreDialog> createState() => _ScoreDialogState();
}

class _ScoreDialogState extends State<_ScoreDialog> {
  static const List<String> _fixedTypes = ['Quiz', 'Coursework', 'Midterm'];

  late String _selectedType;
  late final TextEditingController _customType;
  late final TextEditingController _score;
  late final TextEditingController _max;
  late DateTime _date;
  bool _touchedCustom = false;
  bool _touchedScore = false;
  bool _touchedMax = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final savedType = existing?['AssessmentType']?.toString().trim() ?? '';
    final matched = _fixedTypes.where(
      (type) => type.toLowerCase() == savedType.toLowerCase(),
    );
    _selectedType = savedType.isEmpty
        ? 'Quiz'
        : (matched.isNotEmpty ? matched.first : 'Custom');
    _customType = TextEditingController(
      text: _selectedType == 'Custom' ? savedType : '',
    );
    _score = TextEditingController(text: existing?['Score']?.toString() ?? '');
    _max = TextEditingController(
      text: existing?['MaxScore']?.toString() ?? '100',
    );
    _date =
        DateTime.tryParse(existing?['RecordedDate']?.toString() ?? '') ??
        DateTime.now();
    _customType.addListener(_onCustomChanged);
    _score.addListener(_onScoreChanged);
    _max.addListener(_onMaxChanged);
  }

  void _onCustomChanged() {
    if (mounted) setState(() => _touchedCustom = true);
  }

  void _onScoreChanged() {
    if (mounted) setState(() => _touchedScore = true);
  }

  void _onMaxChanged() {
    if (mounted) setState(() => _touchedMax = true);
  }

  @override
  void dispose() {
    _customType.removeListener(_onCustomChanged);
    _score.removeListener(_onScoreChanged);
    _max.removeListener(_onMaxChanged);
    _customType.dispose();
    _score.dispose();
    _max.dispose();
    super.dispose();
  }

  String? _numberError(String raw, {required bool positive}) {
    if (raw.trim().isEmpty) return 'This field is required';
    final value = double.tryParse(raw.trim());
    if (value == null || !value.isFinite) return 'Enter a valid number';
    if (positive && value <= 0) return 'Must be greater than 0';
    if (!positive && value < 0) return 'Cannot be negative';
    if (value > 100) return 'Maximum allowed is 100';
    return null;
  }

  String? get _customError {
    if (_selectedType != 'Custom') return null;
    final text = _customType.text.trim();
    if (text.isEmpty) return 'Please enter an assessment name';
    if (text.length > 100) return 'Maximum 100 characters';
    return null;
  }

  String? get _maxError => _numberError(_max.text, positive: true);

  String? get _scoreError {
    final error = _numberError(_score.text, positive: false);
    if (error != null) return error;
    if (_maxError != null) return null;
    if (double.parse(_score.text.trim()) > double.parse(_max.text.trim())) {
      return 'Score cannot exceed maximum score';
    }
    return null;
  }

  bool get _canSave =>
      _customError == null && _scoreError == null && _maxError == null;

  void _save() {
    if (!_canSave) return;
    Navigator.of(context).pop(
      _ScoreInput(
        _selectedType == 'Custom' ? _customType.text.trim() : _selectedType,
        double.parse(_score.text.trim()),
        double.parse(_max.text.trim()),
        _date,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'Add Assessment Score'
            : 'Edit Assessment Score',
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _selectedType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Assessment Type'),
                items: const [
                  DropdownMenuItem(value: 'Quiz', child: Text('Quiz')),
                  DropdownMenuItem(
                    value: 'Coursework',
                    child: Text('Coursework'),
                  ),
                  DropdownMenuItem(value: 'Midterm', child: Text('Midterm')),
                  DropdownMenuItem(
                    value: 'Custom',
                    child: Text('Custom / Other'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _selectedType = value);
                },
              ),
              if (_selectedType == 'Custom') ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _customType,
                  maxLength: 100,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Custom Assessment Name',
                    hintText: 'e.g. Lab Test, Presentation',

                    errorText: _touchedCustom ? _customError : null,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _score,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Score',
                  hintText: 'e.g. 30',

                  errorText: _touchedScore || _touchedMax ? _scoreError : null,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _max,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Maximum Score',
                  hintText: 'e.g. 40',

                  errorText: _touchedMax ? _maxError : null,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Recorded Date'),
                subtitle: Text(
                  '${_date.year}-'
                  '${_date.month.toString().padLeft(2, '0')}-'
                  '${_date.day.toString().padLeft(2, '0')}',
                ),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (selected != null && mounted) {
                    setState(() => _date = selected);
                  }
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Select Quiz, Coursework or Midterm. '
                'Choose Custom / Other to enter your own assessment name.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _canSave ? _save : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
