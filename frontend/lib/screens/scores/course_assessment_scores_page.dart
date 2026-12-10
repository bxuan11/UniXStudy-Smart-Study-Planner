

import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../widgets/app_popup.dart';
import '../../services/scores_service.dart';




String _scoreInputText(dynamic value, String fallback) {
  final number = double.tryParse(value?.toString() ?? '');
  if (number == null || !number.isFinite) {
    return fallback;
  }
  return number == number.roundToDouble()
      ? number.toStringAsFixed(0)
      : number.toString();
}

String _scorePercentageText(double percentage, dynamic score, dynamic maximum) {
  final s = double.tryParse(score?.toString() ?? '');
  final m = double.tryParse(maximum?.toString() ?? '');
  final fractional =
      (s != null && s.isFinite && s != s.roundToDouble()) ||
      (m != null && m.isFinite && m != m.roundToDouble());
  if (!fractional) {
    return '${percentage.toStringAsFixed(0)}%';
  }
  final formatted = percentage
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '$formatted%';
}

Color _scorePercentageColour(double percentage, bool dark) {
  if (percentage < 40) {
    return dark ? const Color(0xFFFCA5A5) : const Color(0xFFB83232);
  }
  if (percentage < 70) {
    return dark ? const Color(0xFFFCCB80) : const Color(0xFFAB570D);
  }
  return dark ? const Color(0xFF86D8A5) : const Color(0xFF187743);
}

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
  State<CourseAssessmentScoresPage> createState() =>
      _CourseAssessmentScoresPageState();
}

class _CourseAssessmentScoresPageState
    extends State<CourseAssessmentScoresPage> {
  final _scoresKey = GlobalKey<_AssessmentScoresSectionState>();
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: UniReportPageBody(
        title: const Text('Assessment Scores'),
        allowBack: true,
        controls: [],
        child: SafeArea(
          child: UniPullRefresh(
            onRefresh: () async {
              await _scoresKey.currentState?.reloadForReport();
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),
                  decoration: BoxDecoration(
                    color: theme.brightness == Brightness.dark
                        ? const Color(0xFF233E79)
                        : const Color(0xFF284DB7),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'YOUR COURSE',
                              style: TextStyle(
                                color: Color(0xFFCFDFFF),
                                fontSize: 10,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.courseName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                              ),
                            ),
                            if (widget.courseDetails.trim().isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                widget.courseDetails,
                                style: const TextStyle(
                                  color: Color(0xFFE1E9FF),
                                  fontSize: 13,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0x22FFFFFF),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.assignment_outlined,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: _AssessmentScoresSection(
                      key: _scoresKey,
                      studentCourseId: widget.studentCourseId,
                      courseName: widget.courseName,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


// Reuse the existing assessment CRUD, validation, and loading states.

// A local page stack within the existing Course Details bottom sheet.
class CourseDetailsSheetNavigator extends StatefulWidget {
  const CourseDetailsSheetNavigator({super.key, required this.child});
  final Widget child;

  @override
  State<CourseDetailsSheetNavigator> createState() =>
      _CourseDetailsSheetNavigatorState();
}

class _CourseDetailsSheetNavigatorState
    extends State<CourseDetailsSheetNavigator> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        const SizedBox(height: 14),
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: NavigatorPopHandler<Object?>(
            onPopWithResult: (_) async {
              final nav = _navigatorKey.currentState;
              if (nav != null && nav.canPop()) {
                await nav.maybePop();
              }
            },
            child: Navigator(
              key: _navigatorKey,
              onGenerateRoute: (settings) => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => widget.child,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class CourseAssessmentScoresPanel extends StatelessWidget {
  const CourseAssessmentScoresPanel({
    super.key,
    required this.studentCourseId,
    this.courseName = '',
    this.onCloseSheet,
  });
  final String courseName;
  final VoidCallback? onCloseSheet;

  final int studentCourseId;

  @override
  Widget build(BuildContext context) {
    return _AssessmentScoresSection(
      studentCourseId: studentCourseId,
      courseName: courseName,
      onCloseSheet: onCloseSheet,
    );
  }
}

class _AssessmentScoresSection extends StatefulWidget {
  final int studentCourseId;
  const _AssessmentScoresSection({
    super.key,
    required this.studentCourseId,
    this.courseName = '',
    this.onCloseSheet,
  });
  final String courseName;
  final VoidCallback? onCloseSheet;

  @override
  State<_AssessmentScoresSection> createState() =>
      _AssessmentScoresSectionState();
}

class _AssessmentScoresSectionState extends State<_AssessmentScoresSection> {
  
  List<Map<String, dynamic>>? _scores;
  bool _loading = false;
  bool _busy = false;
  bool _dialogOpen = false;
  String? _loadError;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant _AssessmentScoresSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.studentCourseId != widget.studentCourseId) {
      _generation++;
      _scores = null;
      _loadError = null;
      _loading = false;
      _busy = false;
      _dialogOpen = false;
      _refresh();
    }
  }

  Future<void> reloadForReport() => _refresh(force: true);

  Future<void> _refresh({bool force = false}) async {
    if (!mounted || _loading || _busy || _dialogOpen) {
      return;
    }
    final generation = ++_generation;
    final courseId = widget.studentCourseId;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final rows = await ScoresService.myScores(
        studentCourseId: courseId,
        forceRefresh: force,
        onCached: (cached) {
          if (!mounted || generation != _generation || _scores != null) {
            return;
          }
          setState(() => _scores = cached);
        },
      );
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _scores = rows;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted || generation != _generation) {
        return;
      }
      final message = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _loadError = message;
        if (_isAuthError(message)) {
          _scores = null;
        }
      });
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  bool _isAuthError(String message) {
    final text = message.toLowerCase();
    return text.contains('please login again') ||
        text.contains('session expired') ||
        text.contains('unauthorized');
  }

  void _message(String text) {
    if (!mounted) {
      return;
    }
    AppPopup.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  bool get _locked => _busy || _loading || _dialogOpen;

  bool _mergeSaved(Map<String, dynamic> saved) {
    final id = saved['ScoreID']?.toString();
    if (_scores == null ||
        id == null ||
        id.isEmpty ||
        saved['StudentCourseID']?.toString() !=
            widget.studentCourseId.toString() ||
        !saved.containsKey('AssessmentType') ||
        !saved.containsKey('Score') ||
        !saved.containsKey('MaxScore') ||
        !saved.containsKey('RecordedDate')) {
      return false;
    }
    final records = _scores!
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final index = records.indexWhere((row) => row['ScoreID']?.toString() == id);
    // Only copy assessment columns, not the accompanying risk-sync response.
    final canonical = <String, dynamic>{
      for (final key in [
        'ScoreID',
        'StudentCourseID',
        'AssessmentType',
        'Score',
        'MaxScore',
        'RecordedDate',
        'ModifiedDate',
      ])
        if (saved.containsKey(key)) key: saved[key],
    };
    if (index == -1) {
      records.insert(0, canonical);
    } else {
      records[index] = {...records[index], ...canonical};
    }
    records.sort(
      (a, b) => (b['RecordedDate']?.toString() ?? '').compareTo(
        a['RecordedDate']?.toString() ?? '',
      ),
    );
    setState(() {
      _scores = records;
      _loadError = null;
    });
    return true;
  }

  
  Future<void> _edit([Map<String, dynamic>? existing]) async {
    if (_locked) {
      return;
    }
    final generation = _generation;
    final courseId = widget.studentCourseId;
    setState(() => _dialogOpen = true);
    bool reload = false;

    // The original server write and risk sync still run exactly once.
    // Do not leave the editor until the server has confirmed the write.
    Future<void> commit(_ScoreInput input) async {
      if (!mounted || generation != _generation || _busy) {
        throw StateError('This course is no longer active. Please reopen it.');
      }
      setState(() => _busy = true);
      try {
        final Map<String, dynamic> saved;
        if (existing == null) {
          saved = await ScoresService.addScore(
            studentCourseId: courseId,
            assessmentType: input.type,
            score: input.score,
            maxScore: input.maxScore,
            recordedDate: input.date,
          );
        } else {
          saved = await ScoresService.updateScore(
            scoreId: (existing['ScoreID'] as num).toInt(),
            studentCourseId: courseId,
            assessmentType: input.type,
            score: input.score,
            maxScore: input.maxScore,
            recordedDate: input.date,
          );
        }
        if (!mounted || generation != _generation) {
          throw StateError(
            'This course is no longer active. Please reopen it.',
          );
        }
        final hadLoadError = _loadError != null;
        reload = !_mergeSaved(saved) || hadLoadError;
      } catch (e) {
        if (mounted && generation == _generation) {
          final message = e.toString().replaceFirst('Exception: ', '');
          if (_isAuthError(message)) {
            setState(() {
              _scores = null;
              _loadError = message;
            });
          }
        }
        rethrow;
      } finally {
        if (mounted && generation == _generation) {
          setState(() => _busy = false);
        }
      }
    }

    Widget editor(BuildContext _) => _ScoreDialog(
      existing: existing,
      courseName: widget.courseName,
      onSave: commit,
      onCloseSheet: widget.onCloseSheet,
    );

    _ScoreInput? result;
    try {
      if (widget.onCloseSheet != null) {
        // The nearest Navigator belongs to the Course Details sheet.
        // This is a page within the same modal, not another bottom sheet.
        result = await Navigator.of(context).push<_ScoreInput>(
          PageRouteBuilder<_ScoreInput>(
            pageBuilder: (routeContext, animation, secondaryAnimation) =>
                Material(
                  color: Theme.of(routeContext).colorScheme.surface,
                  child: editor(routeContext),
                ),
            transitionDuration: const Duration(milliseconds: 180),
            reverseTransitionDuration: const Duration(milliseconds: 160),
            transitionsBuilder:
                (routeContext, animation, secondaryAnimation, child) =>
                    FadeTransition(opacity: animation, child: child),
          ),
        );
      } else {
        // Standalone Assessment Scores page: just one editor sheet.
        result = await showModalBottomSheet<_ScoreInput>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          isDismissible: false,
          enableDrag: false,
          showDragHandle: false,
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          clipBehavior: Clip.antiAlias,
          builder: editor,
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _dialogOpen = false);
      }
    }
    if (result == null || !mounted || generation != _generation) {
      return;
    }
    _message(existing == null ? 'Score added' : 'Score updated');
    if (reload) {
      await _refresh(force: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> score) async {
    if (_locked) {
      return;
    }
    final generation = _generation;
    setState(() => _dialogOpen = true);
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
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
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _dialogOpen = false);
      }
    }
    if (confirmed != true || !mounted || generation != _generation) {
      return;
    }
    setState(() => _busy = true);
    bool reload = false;
    try {
      await ScoresService.deleteScore((score['ScoreID'] as num).toInt());
      if (!mounted || generation != _generation) {
        return;
      }
      if (_scores == null) {
        reload = true;
      } else {
        reload = _loadError != null;
        setState(() {
          _scores = _scores!
              .where(
                (row) =>
                    row['ScoreID']?.toString() != score['ScoreID']?.toString(),
              )
              .toList();
          _loadError = null;
        });
      }
      _message('Score deleted');
    } catch (e) {
      if (!mounted || generation != _generation) {
        return;
      }
      final message = e.toString().replaceFirst('Exception: ', '');
      if (_isAuthError(message)) {
        setState(() {
          _scores = null;
          _loadError = message;
        });
      }
      _message(message);
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
      }
    }
    if (reload && mounted && generation == _generation) {
      await _refresh(force: true);
    }
  }

  String _number(dynamic value) {
    final n = double.tryParse(value?.toString() ?? '');
    if (n == null || !n.isFinite) {
      return '—';
    }
    return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();
  }

  Widget _scoreTile(Map<String, dynamic> score) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = score['AssessmentType']?.toString() ?? 'Assessment';
    final value = double.tryParse(score['Score']?.toString() ?? '');
    final max = double.tryParse(score['MaxScore']?.toString() ?? '');
    final progress =
        value != null &&
            max != null &&
            value.isFinite &&
            max.isFinite &&
            max > 0 &&
            value >= 0 &&
            value <= max
        ? (value / max).clamp(0.0, 1.0).toDouble()
        : null;
    final resultColour = progress == null
        ? scheme.onSurfaceVariant
        : _scorePercentageColour(
            progress * 100,
            theme.brightness == Brightness.dark,
          );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.assignment_outlined,
                  color: scheme.onPrimaryContainer,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (score['RecordedDate'] != null)
                      Text(
                        score['RecordedDate'].toString(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (progress != null)
                Text(
                  _scorePercentageText(
                    progress * 100,
                    score['Score'],
                    score['MaxScore'],
                  ),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: resultColour,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (progress != null) ...[
            LinearProgressIndicator(
              value: progress,
              color: resultColour,
              backgroundColor: resultColour.withValues(alpha: 0.15),
              minHeight: 5,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_number(score['Score'])} / ${_number(score['MaxScore'])}',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: 'Edit score',
                onPressed: _locked ? null : () => _edit(score),
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Delete score',
                onPressed: _locked ? null : () => _delete(score),
                icon: Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: _locked ? null : scheme.error,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scores = _scores;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Assessment Scores',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (scores != null && scores.isNotEmpty)
                TextButton.icon(
                  onPressed: _locked ? null : () => _edit(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Score'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            scores != null && scores.isNotEmpty
                ? '${scores.length} ${scores.length == 1 ? 'assessment recorded' : 'assessments recorded'}'
                : 'Record your quiz, coursework and midterm results.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          if (_busy || (_loading && scores != null)) ...[
            LinearProgressIndicator(
              minHeight: 3,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 8),
            Text(
              _busy ? 'Saving changes…' : 'Refreshing scores…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (_loadError != null) ...[
            Text(
              scores == null
                  ? 'Unable to load scores: $_loadError'
                  : 'Unable to refresh. Previous scores are shown. $_loadError',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: SessionLoginAction(
                error: _loadError,
                fallback: TextButton.icon(
                  onPressed: _locked ? null : () => _refresh(force: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ),
            ),
          ],
          if (scores == null && _loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: UniReportSkeleton(compact: true),
            ),
          if (scores != null && scores.isEmpty && _loadError == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
              child: Column(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.assignment_outlined,
                      size: 28,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'No assessment scores yet',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Add your first result when it becomes available.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          if (scores != null && scores.isNotEmpty) ...scores.map(_scoreTile),
          const SizedBox(height: 4),
          if (scores == null || scores.isEmpty)
            FilledButton.icon(
              onPressed: _locked ? null : () => _edit(),
              icon: const Icon(Icons.add, size: 20),
              label: Text(
                scores != null && scores.isEmpty
                    ? 'Add First Score'
                    : 'Add Score',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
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
  const _ScoreDialog({
    this.existing,
    required this.courseName,
    required this.onSave,
    this.onCloseSheet,
  });
  final String courseName;
  final Future<void> Function(_ScoreInput) onSave;
  final VoidCallback? onCloseSheet;

  @override
  State<_ScoreDialog> createState() => _ScoreDialogState();
}

class _ScoreDialogState extends State<_ScoreDialog> {
  late final String _initialType;
  late final String _initialCustom;
  late final String _initialScore;
  late final String _initialMax;
  late final DateTime _initialDate;
  bool _submitting = false;
  bool _confirmDiscard = false;
  bool _discardClosesSheet = false;
  String? _saveError;

  bool get _hasChanges =>
      _selectedType != _initialType ||
      _customType.text != _initialCustom ||
      _score.text != _initialScore ||
      _max.text != _initialMax ||
      _date != _initialDate;

  void _closeEditor(bool closeSheet) {
    FocusScope.of(context).unfocus();
    final close = widget.onCloseSheet;
    Navigator.of(context).pop();
    if (closeSheet && close != null) {
      close();
    }
  }

  void _requestClose({bool closeSheet = false}) {
    if (_submitting) {
      return;
    }
    if (!_hasChanges) {
      _closeEditor(closeSheet);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _discardClosesSheet = closeSheet;
      _confirmDiscard = true;
    });
    // Ensure the inline confirmation is visible even when the form scrolls.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _discardKey.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 180),
          alignment: 1,
        );
      }
    });
  }

  final _discardKey = GlobalKey();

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
    _score = TextEditingController(
      text: _scoreInputText(existing?['Score'], ''),
    );
    _max = TextEditingController(
      text: _scoreInputText(existing?['MaxScore'], '100'),
    );
    _date =
        DateTime.tryParse(existing?['RecordedDate']?.toString() ?? '') ??
        DateTime.now();
    _initialType = _selectedType;
    _initialCustom = _customType.text;
    _initialScore = _score.text;
    _initialMax = _max.text;
    _initialDate = _date;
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

  Future<void> _save() async {
    if (!_canSave || _submitting) {
      return;
    }
    final input = _ScoreInput(
      _selectedType == 'Custom' ? _customType.text.trim() : _selectedType,
      double.parse(_score.text.trim()),
      double.parse(_max.text.trim()),
      _date,
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _saveError = null;
      _confirmDiscard = false;
    });
    try {
      await widget.onSave(input);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(input);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _saveError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? scheme.primary : const Color(0xFF3157C7);
    final fieldFill = dark
        ? scheme.surfaceContainerHighest
        : const Color(0xFFF5F7FB);
    final validNumbers = _scoreError == null && _maxError == null;
    
    final double? percentage = validNumbers
        ? double.parse(_score.text.trim()) /
              double.parse(_max.text.trim()) *
              100
        : null;
    
    final percentageText = percentage == null
        ? '—'
        : _scorePercentageText(percentage, _score.text, _max.text);
    final Color performanceColor = percentage == null
        ? scheme.onSurfaceVariant
        : percentage < 40
        ? (dark ? const Color(0xFFFF9B9B) : const Color(0xFFB83232))
        : percentage < 70
        ? (dark ? const Color(0xFFFFC078) : const Color(0xFFAB570D))
        : (dark ? const Color(0xFF80DCA5) : const Color(0xFF187743));
    final String performanceLabel = percentage == null
        ? 'Awaiting score'
        : percentage < 40
        ? 'Needs improvement'
        : percentage < 70
        ? 'Fair progress'
        : 'Strong performance';
    final IconData performanceIcon = percentage == null
        ? Icons.analytics_outlined
        : percentage < 40
        ? Icons.trending_down_rounded
        : percentage < 70
        ? Icons.trending_flat_rounded
        : Icons.trending_up_rounded;
    final String performanceHint = percentage == null
        ? 'Enter valid scores to preview your result.'
        : percentage < 40
        ? 'Focus on revising the topics you found difficult.'
        : percentage < 70
        ? 'Keep practising to build on this result.'
        : 'Keep up the good work!';
    final numberFormatter = TextInputFormatter.withFunction((
      oldValue,
      newValue,
    ) {
      return RegExp(r'^\d*\.?\d*$').hasMatch(newValue.text)
          ? newValue
          : oldValue;
    });

    InputDecoration decoration(String label, String hint, String? error) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: error,
        errorMaxLines: 3,
        filled: true,
        fillColor: fieldFill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      );
    }

    Widget numberField({
      required TextEditingController controller,
      required String label,
      required String hint,
      required String? error,
      required TextInputAction action,
    }) {
      return TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [numberFormatter],
        textInputAction: action,
        decoration: decoration(label, hint, error),
      );
    }

    final embedded = widget.onCloseSheet != null;
    final closeLabel = embedded ? 'Close course details' : 'Close';
    final labels = [..._fixedTypes, 'Custom'];

    Widget typeOption(String type) {
      final selected = _selectedType == type;
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: _submitting
                ? null
                : () => setState(() => _selectedType = type),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
              child: Text(
                type == 'Custom' ? 'Other' : type,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: selected
                      ? (dark ? scheme.onPrimary : Colors.white)
                      : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return PopScope<_ScoreInput>(
      canPop: !_submitting && !_hasChanges,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_submitting && _hasChanges) {
          _requestClose();
        }
      },
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!embedded) ...[
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    if (embedded)
                      IconButton(
                        tooltip: 'Back to course details',
                        onPressed: _submitting ? null : () => _requestClose(),
                        icon: Icon(Icons.arrow_back_rounded, color: accent),
                      ),
                    Expanded(
                      child: Text(
                        widget.existing == null
                            ? 'Add Assessment Score'
                            : 'Edit Assessment Score',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: closeLabel,
                      onPressed: _submitting
                          ? null
                          : () => _requestClose(closeSheet: true),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.only(bottom: 8),
                    child: IgnorePointer(
                      ignoring: _submitting,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.courseName.trim().isNotEmpty) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.09),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.menu_book_outlined,
                                    color: accent,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      widget.courseName,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                          ],
                          Text(
                            'Assessment Type',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 10),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              if (constraints.maxWidth < 290 ||
                                  MediaQuery.textScalerOf(context).scale(12) >
                                      15) {
                                return Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final type in labels) typeOption(type),
                                  ],
                                );
                              }
                              return Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: dark
                                      ? scheme.surfaceContainerHighest
                                      : const Color(0xFFE5EAF5),
                                  borderRadius: BorderRadius.circular(28),
                                ),
                                child: Row(
                                  children: [
                                    for (final type in labels)
                                      Expanded(
                                        flex: type == 'Coursework' ? 4 : 3,
                                        child: typeOption(type),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                          if (_selectedType == 'Custom') ...[
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _customType,
                              maxLength: 100,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: decoration(
                                'Assessment Name',
                                'e.g. Lab Test, Presentation',
                                _touchedCustom ? _customError : null,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final scoreField = numberField(
                                controller: _score,
                                label: 'Score',
                                hint: 'e.g. 30',
                                error: _touchedScore || _touchedMax
                                    ? _scoreError
                                    : null,
                                action: TextInputAction.next,
                              );
                              final maxField = numberField(
                                controller: _max,
                                label: 'Maximum Score',
                                hint: 'e.g. 40',
                                error: _touchedMax ? _maxError : null,
                                action: TextInputAction.done,
                              );
                              if (constraints.maxWidth < 270 ||
                                  MediaQuery.textScalerOf(context).scale(14) >
                                      18) {
                                return Column(
                                  children: [
                                    scoreField,
                                    const SizedBox(height: 14),
                                    maxField,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: scoreField),
                                  const SizedBox(width: 12),
                                  Expanded(child: maxField),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Color.alphaBlend(
                                performanceColor.withValues(
                                  alpha: dark ? 0.12 : 0.07,
                                ),
                                scheme.surface,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: performanceColor.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Percentage',
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        percentageText,
                                        textAlign: TextAlign.end,
                                        style: theme.textTheme.headlineSmall
                                            ?.copyWith(
                                              color: performanceColor,
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    begin: 0,
                                    end: ((percentage ?? 0) / 100)
                                        .clamp(0.0, 1.0)
                                        .toDouble(),
                                  ),
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOut,
                                  builder: (context, value, child) => ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: value,
                                      minHeight: 7,
                                      color: performanceColor,
                                      backgroundColor: performanceColor
                                          .withValues(alpha: 0.13),
                                      semanticsLabel: 'Assessment percentage',
                                      semanticsValue: percentage == null
                                          ? 'Not available'
                                          : percentageText,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: performanceColor.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          performanceIcon,
                                          color: performanceColor,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            performanceLabel,
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color: performanceColor,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  performanceHint,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Recorded Date',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 10),
                          Material(
                            color: fieldFill,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 4,
                              ),
                              leading: Icon(
                                Icons.calendar_today_outlined,
                                color: accent,
                              ),
                              title: Text(
                                '${_date.year}-'
                                '${_date.month.toString().padLeft(2, '0')}-'
                                '${_date.day.toString().padLeft(2, '0')}',
                              ),
                              trailing: Icon(
                                Icons.chevron_right_rounded,
                                color: accent,
                              ),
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
                          ),
                          if (_saveError != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _saveError!,
                              style: TextStyle(color: scheme.error),
                            ),
                            SessionLoginAction(error: _saveError),
                          ],
                          if (_confirmDiscard) ...[
                            const SizedBox(height: 14),
                            Container(
                              key: _discardKey,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Discard unsaved changes?',
                                    style: TextStyle(
                                      color: scheme.onErrorContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      TextButton(
                                        onPressed: () => setState(
                                          () => _confirmDiscard = false,
                                        ),
                                        child: const Text('Keep Editing'),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            _closeEditor(_discardClosesSheet),
                                        child: Text(
                                          'Discard',
                                          style: TextStyle(color: scheme.error),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_submitting) ...[
                  const LinearProgressIndicator(minHeight: 3),
                  const SizedBox(height: 10),
                ],
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: dark ? scheme.onPrimary : Colors.white,
                    minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _canSave && !_submitting ? _save : null,
                  icon: Icon(_submitting ? Icons.sync : Icons.check_rounded),
                  label: Text(_submitting ? 'Saving…' : 'Save Score'),
                ),
                if (!embedded)
                  TextButton(
                    onPressed: _submitting ? null : () => _requestClose(),
                    child: const Text('Cancel'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
