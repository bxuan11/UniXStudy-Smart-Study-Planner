
import '../../theme/report_ui.dart';
import '../../services/enrollment_service.dart';
import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/study_timetable_service.dart';

class PersonalisedReschedulePage extends StatefulWidget {
  final Map<String, dynamic> session;
  final List<Map<String, dynamic>> existingSessions;
  final DateTime? examDate;

  const PersonalisedReschedulePage({
    super.key,
    required this.session,
    required this.existingSessions,
    this.examDate,
  });

  @override
  State<PersonalisedReschedulePage> createState() =>
      _PersonalisedReschedulePageState();
}

class _Slot {
  final DateTime start;
  final DateTime end;
  final int score;

  const _Slot(this.start, this.end, this.score);
}

class _PersonalisedReschedulePageState
    extends State<PersonalisedReschedulePage> {
  int step = 0;
  bool saving = false;

  String reason = 'Cannot focus';
  String period = 'Evening';
  String days = 'Any';
  String priority = 'Preferred time';

  List<_Slot> suggestions = [];
  String? _optionError;
  bool _showMore = false;

  static const questions = [
    'Why is the suggested time unsuitable?',
    'When do you prefer studying?',
    'Which days are more convenient?',
    'What matters most to you?',
  ];

  static const choices = [
    ['Cannot focus', 'Other commitment', 'Too early', 'Too late'],
    ['Morning', 'Afternoon', 'Evening', 'Any time'],
    ['Weekdays', 'Weekends', 'Any'],
    [
      'Preferred time',
      'Earlier completion',
      'Fewer changes',
      'Short study blocks',
    ],
  ];

  String get currentChoice {
    switch (step) {
      case 0:
        return reason;
      case 1:
        return period;
      case 2:
        return days;
      default:
        return priority;
    }
  }

  void setChoice(String value) {
    setState(() {
      switch (step) {
        case 0:
          reason = value;
          break;
        case 1:
          period = value;
          break;
        case 2:
          days = value;
          break;
        default:
          priority = value;
      }
    });
  }

  int get sessionId => (widget.session['SessionID'] as num).toInt();

  int _minutes(String value) {
    final parts = value.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  String _time(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m:00';
  }

  String _date(DateTime value) {
    return '${value.year}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
  }

  DateTime _dayOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  DateTime _monday(DateTime value) =>
      _dayOnly(value).subtract(Duration(days: value.weekday - 1));

  int get durationMinutes {
    final start = _minutes(widget.session['StartTime'].toString());
    final end = _minutes(widget.session['EndTime'].toString());

    if (widget.session['Status'] == 'Missed') {
      final studied = int.tryParse(
        widget.session['StudiedSeconds']?.toString() ?? '',
      );
      if (studied == null) return 0;
      final seconds = (end - start) * 60 - studied;
      return seconds > 0 ? (seconds / 60).ceil() : 0;
    }
    return end - start;
  }

  bool _periodMatches(int hour) {
    switch (period) {
      case 'Morning':
        return hour >= 8 && hour < 12;
      case 'Afternoon':
        return hour >= 12 && hour < 18;
      case 'Evening':
        return hour >= 18 && hour < 22;
      default:
        return true;
    }
  }

  bool _dayMatches(DateTime date) {
    if (days == 'Weekdays') return date.weekday <= 5;
    if (days == 'Weekends') return date.weekday >= 6;
    return true;
  }

  bool _hasConflict(DateTime candidateStart, DateTime candidateEnd) {
    for (final other in widget.existingSessions) {
      final otherId = int.tryParse('${other['SessionID'] ?? ''}');

      if (otherId == sessionId) continue;

      final rawDate = other['ScheduledDate']?.toString();
      final rawStart = other['StartTime']?.toString();
      final rawEnd = other['EndTime']?.toString();

      if (rawDate == null || rawStart == null || rawEnd == null) {
        continue;
      }

      final date = DateTime.tryParse(rawDate);
      if (date == null) continue;

      final start = _dayOnly(date).add(Duration(minutes: _minutes(rawStart)));

      final end = _dayOnly(date).add(Duration(minutes: _minutes(rawEnd)));

      if (candidateStart.isBefore(end) && candidateEnd.isAfter(start)) {
        return true;
      }
    }

    return false;
  }

  Future<void> _generateSuggestions() async {
    if (widget.session['Status'] == 'Missed') {
      if (saving) return;
      setState(() {
        saving = true;
        _optionError = null;
        _showMore = false;
      });
      try {
        final response = await EnrollmentService.request(
          'GET',
          '/study-recovery/sessions/$sessionId/options',
          query: {'period': period, 'days': days},
        );
        final rows = response['Options'];
        final result = <_Slot>[];
        if (rows is List) {
          for (final row in rows) {
            if (row is! Map) continue;
            final start = DateTime.tryParse(
              "${row['ScheduledDate']}T${row['StartTime']}",
            );
            final end = DateTime.tryParse(
              "${row['ScheduledDate']}T${row['EndTime']}",
            );
            if (start != null && end != null) result.add(_Slot(start, end, 0));
          }
        }
        if (!mounted) return;
        setState(() {
          suggestions = result;
          _optionError = response['message']?.toString();
          step = 4;
        });
      } catch (e) {
        if (mounted) {
          setState(() {
            suggestions = [];
            _optionError =
                'Unable to retrieve suitable study times. Check the exam date and academic data.';
            step = 4;
          });
        }
      } finally {
        if (mounted) setState(() => saving = false);
      }
      return;
    }

    final scheduled = DateTime.tryParse(
      widget.session['ScheduledDate'].toString(),
    );

    if (scheduled == null || durationMinutes <= 0) {
      AppPopup.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Invalid session details.')));
      return;
    }

    final monday = _monday(scheduled);
    final now = DateTime.now();
    final result = <_Slot>[];

    for (var dayIndex = 0; dayIndex < 7; dayIndex++) {
      final day = monday.add(Duration(days: dayIndex));

      if (!_dayMatches(day)) continue;

      for (var hour = 8; hour <= 21; hour++) {
        final start = day.add(Duration(hours: hour));
        final end = start.add(Duration(minutes: durationMinutes));

        if (!start.isAfter(now)) continue;

        if (end.hour > 22 ||
            (end.hour == 22 && end.minute > 0) ||
            end.day != start.day) {
          continue;
        }

        if (widget.examDate != null && end.isAfter(widget.examDate!)) {
          continue;
        }

        if (start.year == scheduled.year &&
            start.month == scheduled.month &&
            start.day == scheduled.day &&
            hour * 60 == _minutes(widget.session['StartTime'].toString())) {
          continue;
        }

        if (_hasConflict(start, end)) continue;

        var score = 0;

        if (_periodMatches(hour)) {
          score += 50;
        } else if (period != 'Any time') {
          score -= 20;
        }

        if (priority == 'Earlier completion') {
          score += 20 - dayIndex * 3;
        }

        if (priority == 'Preferred time' && _periodMatches(hour)) {
          score += 20;
        }

        if (priority == 'Fewer changes') {
          final originalHour =
              _minutes(widget.session['StartTime'].toString()) ~/ 60;
          score += 15 - (hour - originalHour).abs();
        }

        if (priority == 'Short study blocks') {
          // Preserve the scheduled duration.
          // A shorter session requires separate plan editing.
          score += 0;
        }

        result.add(_Slot(start, end, score));
      }
    }

    result.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.start.compareTo(b.start);
    });

    final unique = <_Slot>[];
    final usedDays = <String>{};

    for (final slot in result) {
      final key = _date(slot.start);

      if (usedDays.add(key)) {
        unique.add(slot);
      }

      if (unique.length == 8) break;
    }

    if (unique.length < 8) {
      for (final slot in result) {
        if (unique.contains(slot)) continue;
        unique.add(slot);
        if (unique.length == 8) break;
      }
    }

    setState(() {
      suggestions = unique;
      step = 4;
    });
  }

  Future<void> _selectSlot(_Slot slot) async {
    final status = widget.session['Status']?.toString();

    if (status != 'Planned' && status != 'Rescheduled' && status != 'Missed') {
      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This session cannot be moved. '
            'Use Auto Adjust for a missed session.',
          ),
        ),
      );
      return;
    }

    if (saving) return;

    setState(() => saving = true);

    try {
      if (status == 'Missed') {
        final response = await StudyTimetableService.manualRescheduleMissed(
          sessionId: sessionId,
          scheduledDate: _date(slot.start),
          startTime: _time(slot.start.hour * 60 + slot.start.minute),
          endTime: _time(slot.end.hour * 60 + slot.end.minute),
        );
        if (response['rescheduled'] != true) {
          throw StateError(
            response['message']?.toString() ?? 'Recovery was not saved.',
          );
        }
      } else {
        await StudyTimetableService.moveSession(
          sessionId: sessionId,
          scheduledDate: _date(slot.start),
          startTime: _time(slot.start.hour * 60 + slot.start.minute),
          endTime: _time(slot.end.hour * 60 + slot.end.minute),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      AppPopup.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unable to reschedule: $e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isResult = step == 4;

    return Scaffold(
      backgroundColor: (Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF111217)
          : const Color(0xFFF4F7FB)),
      body: UniReportPageBody(title: FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.centerLeft,
  child: Text(
    'Personalised Rescheduling',
    maxLines: 1,
    softWrap: false,
    style: TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
    ),
  ),
), allowBack: true, controls: [], child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isResult
                    ? 'Choose Your Preferred Time'
                    : 'Find Your Better Study Time',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 10),
              Text(
                isResult
                    ? 'These options avoid conflicts with the supplied timetable.'
                    : 'Question ${step + 1} of 4',
              ),
              SizedBox(height: 20),
              if (!isResult) ...[
                LinearProgressIndicator(
                  value: (step + 1) / 4,
                  color: Theme.of(context).colorScheme.primary,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(10),
                ),
                SizedBox(height: 24),
                Text(
                  questions[step],
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 16),
                RadioGroup<String>(
                  groupValue: currentChoice,
                  onChanged: (value) {
                    if (value != null) {
                      setChoice(value);
                    }
                  },
                  child: Column(
                    children: choices[step].map((answer) {
                      return Card(
                        child: RadioListTile<String>(
                          title: Text(answer),
                          value: answer,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ] else if (suggestions.isEmpty) ...[
                Text(
                  _optionError ??
                      'No suitable slots found. Try changing preferences or update your study availability.',
                ),
              ] else ...[
                Expanded(
                  child: ListView(
                    children: [
                      ...suggestions
                          .take(_showMore ? 8 : 5)
                          .toList()
                          .asMap()
                          .entries
                          .map((entry) {
                            final slot = entry.value;

                            return Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: Theme.of(
                                    context,
                                  ).colorScheme.primary,
                                  foregroundColor: Theme.of(
                                    context,
                                  ).colorScheme.onPrimary,
                                  child: Text(
                                    String.fromCharCode(65 + entry.key),
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                                title: Text(
                                  '${_date(slot.start)} '
                                  '${slot.start.hour.toString().padLeft(2, '0')}:'
                                  '${slot.start.minute.toString().padLeft(2, '0')}',
                                ),
                                subtitle: Text(
                                  'Duration: $durationMinutes minutes',
                                ),
                                trailing: saving
                                    ? null
                                    : Icon(Icons.arrow_forward_ios),
                                onTap: saving ? null : () => _selectSlot(slot),
                              ),
                            );
                          }),
                      if (suggestions.length > 5)
                        TextButton(
                          onPressed: () =>
                              setState(() => _showMore = !_showMore),
                          child: Text(
                            _showMore
                                ? 'Show fewer options'
                                : 'Show more options',
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (!isResult || suggestions.isEmpty) const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  padding: const EdgeInsets.all(16),
                ),
                onPressed: saving
                    ? null
                    : () {
                        if (isResult) {
                          setState(() => step = 0);
                        } else if (step < 3) {
                          setState(() => step++);
                        } else {
                          _generateSuggestions();
                        }
                      },
                child: Text(
                  isResult
                      ? 'Change Preferences'
                      : step == 3
                      ? 'Find Available Times'
                      : 'Next',
                ),
              ),
              if (step > 0 && !isResult)
                TextButton(
                  onPressed: () => setState(() => step--),
                  child: Text('Back'),
                ),
            ],
          ),
        ),
      )),
    );
  }
}
