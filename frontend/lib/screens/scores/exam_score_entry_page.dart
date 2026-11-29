// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import '../../services/enrollment_service.dart';
import '../../widgets/app_popup.dart';
import '../../theme/app_colors.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/exam_service.dart';
import '../../services/auth_service.dart';
import 'course_assessment_scores_page.dart';
import '../../services/reminder_service.dart';
import '../../services/local_notification_service.dart';

class ExamScoreEntryPage extends StatefulWidget {
  const ExamScoreEntryPage({super.key});

  @override
  State<ExamScoreEntryPage> createState() => _ExamScoreEntryPageState();
}

class _ExamScoreEntryPageState extends State<ExamScoreEntryPage> {
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _exams = [];
  List<Map<String, dynamic>> _reminders = [];

  final Set<int> _saving = {};
  // EXAM_REMINDER_OPTIMISTIC_V1
  final Set<int> _reminderSaving = {};
  final Map<int, bool> _desiredReminder = {};
  final Map<int, int> _reminderRevision = {};
  Timer? _timer;

  static const _blue = Color(0xFF3157C7);

  static const _assessmentTypes = [
    'Final Exam',
    'Midterm',
    'Quiz',
    'Coursework',
    'Assignment',
    'Presentation',
    'Custom',
  ];

  static const Map<String, int> _intervals = {
    'At assessment time': 0,
    '15 minutes before': 15,
    '30 minutes before': 30,
    '1 hour before': 60,
    '1 day before': 1440,
    '3 days before': 4320,
    '1 week before': 10080,
    'Custom minutes': -1,
  };

  @override
  void initState() {
    super.initState();
    _load();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && !_loading) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _message(Object error) {
    return error.toString().replaceFirst('Exception: ', '');
  }

  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  String _formatDate(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');

    return '${date.year}-${two(date.month)}-${two(date.day)}';
  }

  String _formatDateTime(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');

    return '${_formatDate(date)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  int _daysUntil(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    return target.difference(today).inDays;
  }

  String _examCountdown(DateTime? date) {
    if (date == null) return 'Exam date not set';

    final days = _daysUntil(date);

    if (days < 0) return 'Exam date passed';
    if (days == 0) return 'Exam today';
    if (days == 1) return '1 day remaining';

    return '$days days remaining';
  }

  String _preciseCountdown(DateTime date) {
    final remaining = date.difference(DateTime.now());

    if (remaining.isNegative || remaining == Duration.zero) {
      return 'Assessment time reached';
    }

    final days = remaining.inDays;
    final hours = remaining.inHours.remainder(24);
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);

    if (days > 0) {
      return '${days}d ${hours}h ${minutes}m ${seconds}s';
    }

    return '${hours}h ${minutes}m ${seconds}s';
  }

  String _courseName(Map<String, dynamic> exam) {
    final course = exam['Course'];

    if (course is Map) {
      return course['CourseName']?.toString() ?? 'Unknown Course';
    }

    return 'Unknown Course';
  }

  String _courseCode(Map<String, dynamic> exam) {
    final course = exam['Course'];

    if (course is Map) {
      return course['CourseCode']?.toString() ?? '';
    }

    return '';
  }

  int _courseId(Map<String, dynamic> exam) {
    return (exam['StudentCourseID'] as num).toInt();
  }

  int _reminderId(Map<String, dynamic> reminder) {
    return (reminder['ReminderID'] as num).toInt();
  }

  List<Map<String, dynamic>> _courseReminders(int courseId) {
    final result = _reminders.where((reminder) {
      return (reminder['StudentCourseID'] as num).toInt() == courseId;
    }).toList();

    result.sort((a, b) {
      final first = DateTime.parse(a['DueAt'].toString());
      final second = DateTime.parse(b['DueAt'].toString());
      return first.compareTo(second);
    });

    return result;
  }

  Future<void> _load() async {
    final revisionsAtStart = Map<int, int>.from(_reminderRevision);
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        ExamService.myExams(),
        ReminderService.getReminders(),
      ]);

      if (!mounted) return;

      final previousExams = {for (final exam in _exams) _courseId(exam): exam};
      final loadedExams = List<Map<String, dynamic>>.from(results[0] as List);
      // A refresh started during a write must not undo the latest switch value.
      for (final exam in loadedExams) {
        final id = _courseId(exam);
        final previous = previousExams[id];
        if (previous != null &&
            previous['ExamDate'] == exam['ExamDate'] &&
            (_reminderSaving.contains(id) ||
                revisionsAtStart[id] != _reminderRevision[id])) {
          exam['ReminderSet'] = previous['ReminderSet'];
        }
      }
      _exams = loadedExams;

      _reminders = List<Map<String, dynamic>>.from(results[1] as List);

      setState(() => _loading = false);

      await _syncNotifications();
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  Future<void> _syncNotifications() async {
    try {
      for (final reminder in _reminders) {
        final id = _reminderId(reminder);

        if (reminder['ReminderEnabled'] != true) {
          await LocalNotificationService.cancel(id);
          continue;
        }

        final courseId = (reminder['StudentCourseID'] as num).toInt();

        String courseName = 'Your course';

        for (final exam in _exams) {
          if (_courseId(exam) == courseId) {
            courseName = _courseName(exam);
            break;
          }
        }

        final dueAt = DateTime.parse(reminder['DueAt'].toString());

        await LocalNotificationService.schedule(
          reminderId: id,
          title:
              '${reminder['AssessmentType']} - '
              '${reminder['AssessmentName']}',
          body:
              '$courseName \u00B7 '
              '${_formatDateTime(dueAt.toLocal())}',
          dueAt: dueAt,
          minutesBefore: (reminder['MinutesBefore'] as num).toInt(),
        );
      }
    } catch (error) {
      if (!mounted) return;

      AppPopup.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Data loaded, but phone notification scheduling '
            'failed: ${_message(error)}',
          ),
        ),
      );
    }
  }

  Future<void> _saveExam(
    Map<String, dynamic> exam, {
    required DateTime? date,
    required bool reminder,
  }) async {
    final id = _courseId(exam);

    if (_saving.contains(id)) return;

    setState(() => _saving.add(id));

    try {
      await ExamService.updateExam(
        studentCourseId: id,
        examDate: date,
        reminderSet: reminder,
      );

      if (!mounted) return;

      setState(() {
        exam['ExamDate'] = date == null ? null : _formatDate(date);
        exam['ReminderSet'] = reminder;
      });
    } catch (error) {
      if (!mounted) return;

      AppPopup.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_message(error))));
    } finally {
      if (mounted) {
        setState(() => _saving.remove(id));
      }
    }
  }

  void _applyReminderValue(int id, bool value) {
    for (final exam in _exams) {
      if (_courseId(exam) == id) exam['ReminderSet'] = value;
    }
    _reminderRevision[id] = (_reminderRevision[id] ?? 0) + 1;
  }

  void _toggleExamReminder(Map<String, dynamic> exam, bool value) {
    final id = _courseId(exam);
    final date = _parseDate(exam['ExamDate']);
    if (date == null || (_saving.contains(id) && !_reminderSaving.contains(id))) {
      return;
    }
    final confirmed = exam['ReminderSet'] == true;
    final alreadySaving = _reminderSaving.contains(id);
    setState(() {
      _desiredReminder[id] = value;
      _applyReminderValue(id, value);
      _saving.add(id);
      _reminderSaving.add(id);
    });
    if (!alreadySaving) {
      unawaited(_saveReminderPreference(id, date, confirmed));
    }
  }

  Future<void> _saveReminderPreference(
    int id,
    DateTime date,
    bool confirmed,
  ) async {
    try {
      final originalToken = await AuthService.getToken();
      if (originalToken == null || originalToken.isEmpty) {
        throw Exception('Please login again.');
      }
      // Coalesce rapid taps, but never overlap writes for the same course.
      // Finish pending writes on navigation only while the same login is active.
      while (_desiredReminder[id] != confirmed) {
        final requested = _desiredReminder[id]!;
        if (await AuthService.getToken() != originalToken) {
          throw Exception('Session changed. Please reopen this page.');
        }
        await ExamService.updateExam(
          studentCourseId: id,
          examDate: date,
          reminderSet: requested,
        );
        confirmed = requested;
      }
    } catch (error) {
      if (mounted) {
        setState(() => _applyReminderValue(id, confirmed));
        AppPopup.of(context).showSnackBar(
          SnackBar(content: Text('Reminder save could not be confirmed. '
              '${_message(error)} Refresh to verify.')),
        );
      }
    } finally {
      void finish() {
        _desiredReminder.remove(id);
        _reminderSaving.remove(id);
        _saving.remove(id);
        _reminderRevision[id] = (_reminderRevision[id] ?? 0) + 1;
      }
      if (mounted) {
        setState(finish);
      } else {
        finish();
      }
    }
  }

  Future<void> _chooseDate(Map<String, dynamic> exam) async {
    final current = _parseDate(exam['ExamDate']);

    final selected = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (selected == null || !mounted) return;

    await _saveExam(
      exam,
      date: selected,
      reminder: exam['ReminderSet'] == true,
    );
  }

  Future<void> _showReminderDialog(
    Map<String, dynamic> exam, {
    Map<String, dynamic>? existing,
  }) async {
    final isEditing = existing != null;

    final savedType = existing?['AssessmentType']?.toString() ?? 'Quiz';

    String selectedType = _assessmentTypes.contains(savedType)
        ? savedType
        : 'Custom';

    final customTypeController = TextEditingController(
      text: selectedType == 'Custom' ? savedType : '',
    );

    final nameController = TextEditingController(
      text: existing?['AssessmentName']?.toString() ?? '',
    );

    DateTime dueAt = existing == null
        ? DateTime.now().add(const Duration(days: 1))
        : DateTime.parse(existing['DueAt'].toString()).toLocal();

    int minutesBefore = existing == null
        ? 1440
        : (existing['MinutesBefore'] as num).toInt();

    String selectedInterval = 'Custom minutes';

    for (final entry in _intervals.entries) {
      if (entry.value == minutesBefore && entry.value >= 0) {
        selectedInterval = entry.key;
        break;
      }
    }

    final minutesController = TextEditingController(text: '$minutesBefore');

    bool enabled = existing?['ReminderEnabled'] != false;
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, update) {
            final name = nameController.text.trim();
            final customType = customTypeController.text.trim();

            final customMinutes = int.tryParse(minutesController.text.trim());

            final selectedMinutes = selectedInterval == 'Custom minutes'
                ? customMinutes
                : _intervals[selectedInterval];

            final validName = name.isNotEmpty && name.length <= 150;

            final validType =
                selectedType != 'Custom' ||
                (customType.isNotEmpty && customType.length <= 100);

            final validMinutes =
                selectedMinutes != null &&
                selectedMinutes >= 0 &&
                selectedMinutes <= 525600;

            final validDate = dueAt.isAfter(DateTime.now());

            final canSave =
                validName && validType && validMinutes && validDate && !saving;

            return AlertDialog(
              title: Text(
                isEditing
                    ? 'Edit Assessment Reminder'
                    : 'Add Assessment Reminder',
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _courseName(exam),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 16),

                      DropdownButtonFormField<String>(
                        initialValue: selectedType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assessment Type',
                          border: OutlineInputBorder(),
                        ),
                        items: _assessmentTypes.map((type) {
                          return DropdownMenuItem(
                            value: type,
                            child: Text(type),
                          );
                        }).toList(),
                        onChanged: saving
                            ? null
                            : (value) {
                                if (value != null) {
                                  update(() {
                                    selectedType = value;
                                  });
                                }
                              },
                      ),

                      if (selectedType == 'Custom') ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: customTypeController,
                          maxLength: 100,
                          onChanged: (_) => update(() {}),
                          decoration: InputDecoration(
                            labelText: 'Custom Assessment Type',
                            hintText: 'e.g. Lab Test',
                            border: const OutlineInputBorder(),
                            errorText: customTypeController.text.isEmpty
                                ? null
                                : !validType
                                ? 'Enter a valid type'
                                : null,
                          ),
                        ),
                      ],

                      const SizedBox(height: 12),

                      TextField(
                        controller: nameController,
                        maxLength: 150,
                        onChanged: (_) => update(() {}),
                        decoration: InputDecoration(
                          labelText: 'Assessment Name',
                          hintText: 'e.g. Quiz 2',
                          border: const OutlineInputBorder(),
                          errorText:
                              nameController.text.isNotEmpty && !validName
                              ? 'Enter a valid name'
                              : null,
                        ),
                      ),

                      const SizedBox(height: 8),

                      const Text(
                        'Assessment Date & Time',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),

                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_month),
                        title: Text(_formatDateTime(dueAt)),
                        subtitle: const Text('Tap to change date and time'),
                        onTap: saving
                            ? null
                            : () async {
                                final date = await showDatePicker(
                                  context: dialogContext,
                                  initialDate: dueAt,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100),
                                );

                                if (date == null || !dialogContext.mounted) {
                                  return;
                                }

                                final time = await showTimePicker(
                                  context: dialogContext,
                                  initialTime: TimeOfDay.fromDateTime(dueAt),
                                );

                                if (time == null || !dialogContext.mounted) {
                                  return;
                                }

                                update(() {
                                  dueAt = DateTime(
                                    date.year,
                                    date.month,
                                    date.day,
                                    time.hour,
                                    time.minute,
                                  );
                                });
                              },
                      ),

                      if (!validDate)
                        const Text(
                          'Please select a future date and time.',
                          style: TextStyle(
                            color: AppColors.error,
                            fontSize: 12,
                          ),
                        ),

                      const SizedBox(height: 12),

                      DropdownButtonFormField<String>(
                        initialValue: selectedInterval,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Remind Me',
                          border: OutlineInputBorder(),
                        ),
                        items: _intervals.keys.map((label) {
                          return DropdownMenuItem(
                            value: label,
                            child: Text(label),
                          );
                        }).toList(),
                        onChanged: saving
                            ? null
                            : (value) {
                                if (value != null) {
                                  update(() {
                                    selectedInterval = value;
                                  });
                                }
                              },
                      ),

                      if (selectedInterval == 'Custom minutes') ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: minutesController,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => update(() {}),
                          decoration: InputDecoration(
                            labelText: 'Minutes Before',
                            border: const OutlineInputBorder(),
                            errorText: validMinutes
                                ? null
                                : 'Enter 0â€“525600 minutes',
                          ),
                        ),
                      ],

                      const SizedBox(height: 12),

                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable Reminder'),
                        subtitle: const Text('Show a phone notification'),
                        value: enabled,
                        onChanged: saving
                            ? null
                            : (value) {
                                update(() {
                                  enabled = value;
                                });
                              },
                      ),

                      const SizedBox(height: 8),

                      Text(
                        'Countdown: '
                        '${_preciseCountdown(dueAt)}',
                        style: const TextStyle(
                          color: _blue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: !canSave
                      ? null
                      : () async {
                          update(() => saving = true);

                          try {
                            final type = selectedType == 'Custom'
                                ? customTypeController.text.trim()
                                : selectedType;

                            if (isEditing) {
                              await ReminderService.updateReminder(
                                reminderId: _reminderId(existing),
                                studentCourseId: _courseId(exam),
                                type: type,
                                name: nameController.text.trim(),
                                dueAt: dueAt,
                                minutesBefore: selectedMinutes,
                                enabled: enabled,
                              );
                            } else {
                              await ReminderService.addReminder(
                                studentCourseId: _courseId(exam),
                                type: type,
                                name: nameController.text.trim(),
                                dueAt: dueAt,
                                minutesBefore: selectedMinutes,
                                enabled: enabled,
                              );
                            }

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                          } catch (error) {
                            if (dialogContext.mounted) {
                              AppPopup.of(dialogContext).showSnackBar(
                                SnackBar(content: Text(_message(error))),
                              );

                              update(() => saving = false);
                            }
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _deleteReminder(Map<String, dynamic> reminder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Reminder?'),
          content: const Text('This assessment reminder will be deleted.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      final id = _reminderId(reminder);

      await ReminderService.deleteReminder(id);

      try {
        await LocalNotificationService.cancel(id);
      } catch (error) {
        if (mounted) {
          AppPopup.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Deleted from database, but notification '
                'cancellation failed: ${_message(error)}',
              ),
            ),
          );
        }
      }

      if (mounted) await _load();
    } catch (error) {
      if (!mounted) return;

      AppPopup.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_message(error))));
    }
  }

  Widget _reminderCard(
    Map<String, dynamic> exam,
    Map<String, dynamic> reminder,
  ) {
    final dueAt = DateTime.parse(reminder['DueAt'].toString()).toLocal();

    final enabled = reminder['ReminderEnabled'] == true;

    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: const Color(0xFFF2F4FA),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  enabled
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                  color: enabled ? _blue : Colors.grey,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${reminder['AssessmentType']} - '
                    '${reminder['AssessmentName']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'edit') {
                      _showReminderDialog(exam, existing: reminder);
                    } else if (action == 'delete') {
                      _deleteReminder(reminder);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 4),

            Text(_formatDateTime(dueAt)),

            const SizedBox(height: 6),

            Text(
              _preciseCountdown(dueAt),
              style: const TextStyle(color: _blue, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 6),

            Text(
              enabled
                  ? 'Reminder: '
                        '${reminder['MinutesBefore']} '
                        'minutes before'
                  : 'Reminder disabled',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _examCard(Map<String, dynamic> exam) {
    final id = _courseId(exam);
    final date = _parseDate(exam['ExamDate']);
    final reminder = exam['ReminderSet'] == true;
    final busy = _saving.contains(id);

    final courseReminders = _courseReminders(id);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _courseName(exam),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),

            const SizedBox(height: 4),

            Text(
              '${_courseCode(exam)} \u00B7 '
              '${EnrollmentService.enrollmentLabel(exam)}',
            ),

            const SizedBox(height: 12),

            Text(
              _examCountdown(date),
              style: const TextStyle(fontWeight: FontWeight.w600, color: _blue),
            ),

            const SizedBox(height: 8),

            OutlinedButton.icon(
              onPressed: busy ? null : () => _chooseDate(exam),
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(date == null ? 'Set Exam Date' : _formatDate(date)),
            ),

            if (date != null)
              TextButton(
                onPressed: busy
                    ? null
                    : () => _saveExam(exam, date: null, reminder: false),
                child: const Text('Clear Exam Date'),
              ),

            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Exam Reminder'),
              subtitle: Text(
                date == null
                    ? 'Set an exam date first'
                    : _reminderSaving.contains(id)
                        ? 'Saving preference...'
                        : 'Save exam reminder preference',
              ),
              value: reminder,
              onChanged: date == null || (busy && !_reminderSaving.contains(id))
                  ? null
                  : (value) => _toggleExamReminder(exam, value),
            ),

            const Divider(),

            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Assessment Reminders',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _showReminderDialog(exam),
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
              ],
            ),

            if (courseReminders.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No assessment reminders yet.',
                  style: TextStyle(color: Colors.grey),
                ),
              ),

            for (final item in courseReminders) _reminderCard(exam, item),

            const SizedBox(height: 8),

            TextButton.icon(
              onPressed: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => CourseAssessmentScoresPage(
                      studentCourseId: id,
                      courseName: _courseName(exam),
                      courseDetails:
                          '${_courseCode(exam)} · ${EnrollmentService.enrollmentLabel(exam)}',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.assignment_outlined),
              label: const Text('Manage Assessment Scores'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _exams.where((exam) {
      final date = _parseDate(exam['ExamDate']);
      return date != null && _daysUntil(date) >= 0;
    }).toList();

    upcoming.sort((a, b) {
      final first = _parseDate(a['ExamDate'])!;
      final second = _parseDate(b['ExamDate'])!;
      return first.compareTo(second);
    });

    final upcomingAssessments = _reminders.where((item) {
      final date = DateTime.tryParse(item['DueAt'].toString());
      return date != null && date.isAfter(DateTime.now());
    }).toList();

    upcomingAssessments.sort((a, b) {
      return DateTime.parse(
        a['DueAt'].toString(),
      ).compareTo(DateTime.parse(b['DueAt'].toString()));
    });

    return Scaffold(
      body: UniReportPageBody(title: const Text('Exam Countdown & Reminders'), allowBack: true, controls: [
          
        ], child: _loading
          ? const UniReportSkeleton()
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              ),
            )
          : UniPullRefresh(
              onRefresh: _load,
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), 
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Upcoming Exams',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 12),

                  if (upcoming.isNotEmpty)
                    Card(
                      color: const Color(0xFFE8EDFF),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Nearest Upcoming Exam',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _courseName(upcoming.first),
                              style: const TextStyle(fontSize: 18),
                            ),
                            Text(
                              _examCountdown(
                                _parseDate(upcoming.first['ExamDate']),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const Text('No upcoming exams scheduled.'),

                  const SizedBox(height: 24),

                  const Text(
                    'Upcoming Assessments',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 12),

                  if (upcomingAssessments.isNotEmpty)
                    Card(
                      color: const Color(0xFFE8EDFF),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${upcomingAssessments.first['AssessmentType']}'
                              ' - '
                              '${upcomingAssessments.first['AssessmentName']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _formatDateTime(
                                DateTime.parse(
                                  upcomingAssessments.first['DueAt'].toString(),
                                ).toLocal(),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _preciseCountdown(
                                DateTime.parse(
                                  upcomingAssessments.first['DueAt'].toString(),
                                ),
                              ),
                              style: const TextStyle(
                                color: _blue,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const Text('No upcoming assessments.'),

                  const SizedBox(height: 24),

                  const Text(
                    'Exams & Assessment Records',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 12),

                  if (_exams.isEmpty)
                    const Text(
                      'No enrolled courses yet. '
                      'Please select courses first.',
                    ),

                  for (final exam in _exams) _examCard(exam),
                ],
              ),
            )),
    );
  }
}
