

import '../../widgets/uni_page_guide.dart';
import '../../services/study_reminder_service.dart';
import '../../services/exam_day_notifications.dart';


import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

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
  BuildContext get _spotlightContext => context;

  bool _loading = true;
  bool _notificationFocusHandled = false;
  String? _error;

  List<Map<String, dynamic>> _exams = [];
  List<Map<String, dynamic>> _reminders = [];

  final Set<int> _saving = {};
  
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
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      if (ModalRoute.of(context)?.settings.arguments is String) {
        return;
      }
      await UniPageGuide.first(context, UniGuide.exam);
    });
    _load();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && !_loading) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    UniPageGuide.dispose(context);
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
    final assessmentRevisionAtStart = _assessmentMutationRevision;
    final revisionsAtStart = Map<int, int>.from(_reminderRevision);
    setState(() {
      _loading = _exams.isEmpty && _reminders.isEmpty;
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

      if (assessmentRevisionAtStart == _assessmentMutationRevision) {
        _reminders = List<Map<String, dynamic>>.from(results[1] as List);
      }

      setState(() {
        _loading = false;
        final payload = ModalRoute.of(context)?.settings.arguments;
        if (!_notificationFocusHandled && payload is String) {
          _notificationFocusHandled = true;
          final parts = payload.split(':');
          final notificationId = parts.length == 2
              ? int.tryParse(parts[1])
              : null;
          if (notificationId != null && parts.first == 'exam-day') {
            final courseId = notificationId - 1500000000;
            if (_exams.any((exam) => _courseId(exam) == courseId)) {
              _expandedExams.add(courseId);
              _examTab = 1;
            }
          } else if (notificationId != null && parts.first == 'reminder') {
            for (final item in _reminders) {
              if (_reminderId(item) == notificationId) {
                final courseId = (item['StudentCourseID'] as num).toInt();
                _expandedExams.add(courseId);
                _expandedPast.add(courseId);
                _examTab = 2;
                break;
              }
            }
          }
        }
      });

      unawaited(_syncNotifications());
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  
  Future<void> _syncNotifications() async {
    unawaited(ExamDayNotifications.sync());
    try {
      await _queueAssessmentNotification(() => StudyReminderService.syncAll());
    } catch (error) {
      if (!mounted) {
        return;
      }
      AppPopup.of(context).showSnackBar(
        SnackBar(content: Text('Notification sync failed: ${_message(error)}')),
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
    if (date == null ||
        (_saving.contains(id) && !_reminderSaving.contains(id))) {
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
          SnackBar(
            content: Text(
              'Reminder save could not be confirmed. '
              '${_message(error)} Refresh to verify.',
            ),
          ),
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

    
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .90,
      ),
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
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

            return PopScope(
              canPop: !saving,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      Center(
                        child: Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(dialogContext)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: .55),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 8, 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                isEditing ? 'Edit Reminder' : 'Add Reminder',
                                style: Theme.of(dialogContext)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: saving
                                  ? null
                                  : () => Navigator.pop(dialogContext, false),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF284DB7),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.school_outlined,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _courseName(exam),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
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
                                      nameController.text.isNotEmpty &&
                                          !validName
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
                                subtitle: const Text(
                                  'Tap to change date and time',
                                ),
                                onTap: saving
                                    ? null
                                    : () async {
                                        final date = await showDatePicker(
                                          context: dialogContext,
                                          initialDate: dueAt,
                                          firstDate: DateTime(2000),
                                          lastDate: DateTime(2100),
                                        );

                                        if (date == null ||
                                            !dialogContext.mounted) {
                                          return;
                                        }

                                        final time = await showTimePicker(
                                          context: dialogContext,
                                          initialTime: TimeOfDay.fromDateTime(
                                            dueAt,
                                          ),
                                        );

                                        if (time == null ||
                                            !dialogContext.mounted) {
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
                                subtitle: const Text(
                                  'Show a phone notification',
                                ),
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
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                        child: Row(
                          children: [
                            TextButton(
                              onPressed: saving
                                  ? null
                                  : () => Navigator.pop(dialogContext, false),
                              style: TextButton.styleFrom(
                                foregroundColor: Theme.of(
                                  dialogContext,
                                ).colorScheme.error,
                              ),
                              child: const Text('Cancel'),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: !canSave
                                    ? null
                                    : () async {
                                        update(() => saving = true);

                                        try {
                                          final type = selectedType == 'Custom'
                                              ? customTypeController.text.trim()
                                              : selectedType;

                                          final Map<String, dynamic> savedRow;
                                          if (isEditing) {
                                            savedRow =
                                                await ReminderService.updateReminder(
                                                  reminderId: _reminderId(
                                                    existing,
                                                  ),
                                                  studentCourseId: _courseId(
                                                    exam,
                                                  ),
                                                  type: type,
                                                  name: nameController.text
                                                      .trim(),
                                                  dueAt: dueAt,
                                                  minutesBefore:
                                                      selectedMinutes,
                                                  enabled: enabled,
                                                );
                                          } else {
                                            savedRow =
                                                await ReminderService.addReminder(
                                                  studentCourseId: _courseId(
                                                    exam,
                                                  ),
                                                  type: type,
                                                  name: nameController.text
                                                      .trim(),
                                                  dueAt: dueAt,
                                                  minutesBefore:
                                                      selectedMinutes,
                                                  enabled: enabled,
                                                );
                                          }

                                          _applySavedAssessment(savedRow);
                                          if (dialogContext.mounted) {
                                            Navigator.pop(dialogContext, true);
                                          }
                                          unawaited(
                                            _syncSavedAssessment(
                                              savedRow,
                                              _courseName(exam),
                                            ),
                                          );
                                        } catch (error) {
                                          if (dialogContext.mounted) {
                                            AppPopup.of(
                                              dialogContext,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(_message(error)),
                                              ),
                                            );

                                            update(() => saving = false);
                                          }
                                        }
                                      },
                                child: Text(
                                  saving ? 'Saving...' : 'Save Reminder',
                                ),
                              ),
                            ),
                          ],
                        ),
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

    final id = _reminderId(reminder);
    if (!mounted || _deletingAssessments.contains(id)) {
      return;
    }
    setState(() => _deletingAssessments.add(id));
    try {
      await ReminderService.deleteReminder(id);
      if (mounted) {
        setState(() {
          _assessmentMutationRevision++;
          _reminders.removeWhere((item) => _reminderId(item) == id);
        });
      }

      try {
        await _queueAssessmentNotification(
          () => LocalNotificationService.cancel(id),
        );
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
    } catch (error) {
      if (!mounted) return;

      AppPopup.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_message(error))));
    } finally {
      if (mounted) {
        setState(() => _deletingAssessments.remove(_reminderId(reminder)));
      }
    }
  }

  
  Future<void> _assessmentNotificationTail = Future<void>.value();
  int _assessmentMutationRevision = 0;
  final Set<int> _deletingAssessments = {};

  void _applySavedAssessment(Map<String, dynamic> row) {
    final id = _reminderId(row);
    void merge() {
      _assessmentMutationRevision++;
      final index = _reminders.indexWhere((item) => _reminderId(item) == id);
      if (index < 0) {
        _reminders.add(row);
      } else {
        _reminders[index] = row;
      }
    }

    if (mounted) {
      setState(merge);
    } else {
      merge();
    }
  }

  Future<void> _queueAssessmentNotification(Future<void> Function() action) {
    final operation = _assessmentNotificationTail.then((_) => action());
    _assessmentNotificationTail = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return operation;
  }

  Future<void> _syncSavedAssessment(
    Map<String, dynamic> row,
    String courseName,
  ) async {
    try {
      await _queueAssessmentNotification(() async {
        await LocalNotificationService.cancel(_reminderId(row));
        await StudyReminderService.syncAll();
      });
    } catch (error) {
      if (mounted) {
        AppPopup.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Reminder saved, but phone notification sync failed: ${_message(error)}',
            ),
          ),
        );
      }
    }
  }

  String _assessmentTimeLeft(DateTime dueAt) {
    final left = dueAt.difference(DateTime.now());
    if (left.isNegative || left == Duration.zero) {
      return 'Time reached';
    }
    if (left.inDays > 0) {
      return '${left.inDays}d ${left.inHours % 24}h left';
    }
    if (left.inHours > 0) {
      return '${left.inHours}h ${left.inMinutes % 60}m left';
    }
    if (left.inMinutes > 0) {
      return '${left.inMinutes}m left';
    }
    return '<1 min left';
  }

  String _assessmentReminderLabel(Map<String, dynamic> row) {
    if (row['ReminderEnabled'] != true) {
      return 'Reminder off';
    }
    final minutes = (row['MinutesBefore'] as num).toInt();
    if (minutes == 0) {
      return 'At assessment time';
    }
    for (final entry in _intervals.entries) {
      if (entry.value == minutes) {
        return entry.key;
      }
    }
    return '$minutes min before';
  }

  Widget _reminderCard(
    Map<String, dynamic> exam,
    Map<String, dynamic> reminder,
  ) {
    final dueAt = DateTime.parse(reminder['DueAt'].toString()).toLocal();
    final enabled = reminder['ReminderEnabled'] == true;
    final scheme = Theme.of(context).colorScheme;
    final accent = _countdownColour(dueAt, timed: true);
    final deleting = _deletingAssessments.contains(_reminderId(reminder));
    final local = MaterialLocalizations.of(context);
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .75)),
        borderRadius: BorderRadius.circular(15),
      ),
      padding: const EdgeInsets.fromLTRB(10, 9, 5, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 48,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .11),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${dueAt.day}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 21,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  months[dueAt.month - 1],
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "${reminder['AssessmentType']} · ${reminder['AssessmentName']}",
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _courseName(exam),
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${local.formatTimeOfDay(TimeOfDay.fromDateTime(dueAt))} · ${dueAt.year}',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _assessmentTimeLeft(dueAt),
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Icon(
                      enabled
                          ? Icons.notifications_none_rounded
                          : Icons.notifications_off_outlined,
                      color: scheme.onSurfaceVariant,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _assessmentReminderLabel(reminder),
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (deleting)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Edit reminder',
                  onPressed: () =>
                      _showReminderDialog(exam, existing: reminder),
                  icon: Icon(
                    Icons.edit_outlined,
                    color: scheme.primary,
                    size: 19,
                  ),
                ),
                IconButton(
                  tooltip: 'Delete reminder',
                  onPressed: () => _deleteReminder(reminder),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: scheme.error,
                    size: 19,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _confirmClearExamDate(Map<String, dynamic> exam) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear exam date?'),
        content: const Text('This also turns off the exam-day reminder.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear date'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _saveExam(exam, date: null, reminder: false);
    }
  }

  
  int _examTab = 0;
  String _examSearch = '';
  int _examFilter = 0;
  int _examSortOrder = 0;
  final Set<int> _expandedExams = {};
  final Set<int> _expandedPast = {};

  Color _countdownColour(DateTime? date, {bool timed = false}) {
    if (date == null ||
        (timed ? !date.isAfter(DateTime.now()) : _daysUntil(date) < 0)) {
      return Theme.of(context).colorScheme.onSurfaceVariant;
    }
    final days = timed
        ? date.difference(DateTime.now()).inDays
        : _daysUntil(date);
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (days <= 3) {
      return dark ? const Color(0xFFFFA4A4) : const Color(0xFFB83232);
    }
    if (days <= (timed ? 7 : 10)) {
      return dark ? const Color(0xFFFFC56D) : const Color(0xFF9A5A0B);
    }
    return dark ? const Color(0xFF86D8A3) : const Color(0xFF187743);
  }

  Widget _examSegments(
    List<String> labels,
    int selected,
    ValueChanged<int> onChange,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: selected == i,
                button: true,
                child: Material(
                  color: selected == i ? scheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => onChange(i),
                    child: Container(
                      alignment: Alignment.center,
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      child: Text(
                        labels[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected == i
                              ? scheme.onPrimary
                              : scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  
  Widget _nextExamHero(List<Map<String, dynamic>> upcoming) {
    if (upcoming.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF284DB7),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'UPCOMING EXAMS',
                    style: TextStyle(
                      color: Color(0xFFE1E9FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'No upcoming exams',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Set an exam date to get started.',
                    style: TextStyle(color: Color(0xFFE1E9FF), fontSize: 13),
                  ),
                ],
              ),
            ),
            SizedBox(width: 12),
            Icon(Icons.calendar_month_outlined, color: Colors.white, size: 34),
          ],
        ),
      );
    }

    return _ExamCountdownDeck(
      key: ValueKey(
        upcoming
            .map((exam) => '${_courseId(exam)}:${exam['ExamDate']}')
            .join('|'),
      ),
      cards: [
        for (var i = 0; i < upcoming.length; i++)
          _examCountdownFace(upcoming[i], i),
      ],
    );
  }

  Widget _examCountdownFace(Map<String, dynamic> exam, int index) {
    final date = _parseDate(exam['ExamDate'])!;
    final days = _daysUntil(date);
    final accent = days <= 3
        ? const Color(0xFFFFB4B4)
        : days <= 10
        ? const Color(0xFFFFD18A)
        : const Color(0xFF9FE6B3);
    final status = days <= 3
        ? 'Exam soon'
        : days <= 10
        ? 'Approaching'
        : 'Upcoming';
    final label = days == 0
        ? 'Today'
        : days == 1
        ? 'day left'
        : 'days left';

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 34, 14, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF284DB7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  index == 0 ? 'NEXT UPCOMING EXAM' : 'UPCOMING EXAM',
                  style: const TextStyle(
                    color: Color(0xFFE1E9FF),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _courseName(exam),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatDate(date),
                  style: const TextStyle(
                    color: Color(0xFFE1E9FF),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  status,
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: days == 0 ? 'Exam today' : '$days days remaining',
            excludeSemantics: true,
            child: Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: accent, width: 2.6),
                color: const Color(0x22FFFFFF),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$days',
                      style: TextStyle(
                        color: accent,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  
  Widget _examStat(String label, int count, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = label == 'Scheduled'
        ? (dark ? const Color(0xFF86D8A3) : const Color(0xFF187743))
        : label == 'Assessments'
        ? (dark ? const Color(0xFFA9C2FF) : const Color(0xFF3157C7))
        : (dark ? const Color(0xFFFFC56D) : const Color(0xFF9A5A0B));
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accent.withValues(alpha: dark ? .14 : .09),
            scheme.surface,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: .22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent, size: 20),
            const SizedBox(height: 7),
            Text(
              '$count',
              style: TextStyle(
                color: accent,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _filteredExamCourses() {
    final query = _examSearch.trim().toLowerCase();
    final result = _exams.where((exam) {
      if (!_courseName(exam).toLowerCase().contains(query)) {
        return false;
      }
      final date = _parseDate(exam['ExamDate']);
      if (_examFilter == 1) {
        return date != null && _daysUntil(date) >= 0;
      }
      if (_examFilter == 2) {
        return date == null;
      }
      if (_examFilter == 3) {
        return date != null && _daysUntil(date) < 0;
      }
      return true;
    }).toList();
    result.sort((a, b) {
      final nameOrder = _courseName(
        a,
      ).toLowerCase().compareTo(_courseName(b).toLowerCase());
      if (_examSortOrder == 1) return nameOrder;
      if (_examSortOrder == 2) return -nameOrder;
      final first = _parseDate(a['ExamDate']);
      final second = _parseDate(b['ExamDate']);
      // Upcoming exams first, past exams next, unset dates last.
      final firstGroup = first == null
          ? 2
          : _daysUntil(first) < 0
          ? 1
          : 0;
      final secondGroup = second == null
          ? 2
          : _daysUntil(second) < 0
          ? 1
          : 0;
      final groupOrder = firstGroup.compareTo(secondGroup);
      if (groupOrder != 0) return groupOrder;
      if (first != null && second != null) {
        final dateOrder = first.compareTo(second);
        if (dateOrder != 0) return dateOrder;
      }
      return nameOrder;
    });
    return result;
  }

  
  Widget _examFilters() {
    final scheme = Theme.of(context).colorScheme;
    const filters = ['All', 'Upcoming', 'Not set', 'Past'];
    const orders = ['Earliest first', 'A–Z', 'Z–A'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (value) => setState(() => _examSearch = value),
                decoration: InputDecoration(
                  hintText: 'Search courses',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 20),
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: _openExamFilterSheet,
              tooltip: 'Filter & Sort',
              icon: const Icon(Icons.tune_rounded),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _examTab == 2
              ? orders[_examSortOrder]
              : '${filters[_examFilter]} · ${orders[_examSortOrder]}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }

  Future<void> _openExamFilterSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final scheme = Theme.of(sheetContext).colorScheme;
          void change(int filter, int sort) {
            if (!mounted) {
              return;
            }
            setState(() {
              _examFilter = filter;
              _examSortOrder = sort;
            });
            setSheetState(() {});
          }

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Filter & Sort',
                          style: Theme.of(sheetContext).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => change(0, 0),
                        child: const Text('Reset'),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (_examTab != 2) ...[
                    const SizedBox(height: 10),
                    const Text('Show'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final option in const [
                          'All',
                          'Upcoming',
                          'Not set',
                          'Past',
                        ].asMap().entries)
                          ChoiceChip(
                            label: Text(option.value),
                            selected: _examFilter == option.key,
                            onSelected: (_) =>
                                change(option.key, _examSortOrder),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text('Sort by'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final option in const [
                        'Earliest first',
                        'A–Z',
                        'Z–A',
                      ].asMap().entries)
                        ChoiceChip(
                          label: Text(option.value),
                          selected: _examSortOrder == option.key,
                          onSelected: (_) => change(_examFilter, option.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 17,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Results update automatically',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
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
    );
  }

  Widget _examCard(Map<String, dynamic> exam) {
    final id = _courseId(exam);
    final date = _parseDate(exam['ExamDate']);
    final reminder = exam['ReminderSet'] == true;
    final busy = _saving.contains(id);
    final courseReminders = _courseReminders(id);
    final future = courseReminders
        .where(
          (item) =>
              (DateTime.tryParse(
                item['DueAt'].toString(),
              )?.isAfter(DateTime.now()) ??
              false),
        )
        .toList();
    final past = courseReminders
        .where(
          (item) =>
              !(DateTime.tryParse(
                    item['DueAt'].toString(),
                  )?.isAfter(DateTime.now()) ??
                  false),
        )
        .toList();
    final scheme = Theme.of(context).colorScheme;
    final accent = _countdownColour(date);
    final expanded = _expandedExams.contains(id);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() {
              if (expanded) {
                _expandedExams.remove(id);
              } else {
                _expandedExams.add(id);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.school_outlined, color: accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _courseName(exam),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          EnrollmentService.enrollmentLabel(exam),
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _examTab == 2
                              ? '${future.length} upcoming assessments'
                              : _examCountdown(date),
                          style: TextStyle(
                            color: _examTab == 2 ? scheme.primary : accent,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: scheme.primary,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 4),
                  if (_examTab != 2) ...[
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: .045),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.event_outlined,
                                color: accent,
                                size: 21,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: InkWell(
                                  onTap: busy ? null : () => _chooseDate(exam),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 7,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Exam date',
                                          style: TextStyle(
                                            color: scheme.onSurfaceVariant,
                                            fontSize: 11,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          date == null
                                              ? 'Set exam date'
                                              : MaterialLocalizations.of(
                                                  context,
                                                ).formatMediumDate(date),
                                          style: TextStyle(
                                            color: scheme.onSurface,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Edit exam date',
                                onPressed: busy
                                    ? null
                                    : () => _chooseDate(exam),
                                icon: Icon(
                                  Icons.edit_outlined,
                                  color: scheme.primary,
                                  size: 19,
                                ),
                              ),
                              if (date != null)
                                IconButton(
                                  tooltip: 'Clear exam date',
                                  onPressed: busy
                                      ? null
                                      : () => _confirmClearExamDate(exam),
                                  icon: Icon(
                                    Icons.event_busy_outlined,
                                    color: scheme.error,
                                    size: 19,
                                  ),
                                ),
                            ],
                          ),
                          Row(
                            children: [
                              Icon(
                                Icons.notifications_none_rounded,
                                color: scheme.primary,
                                size: 21,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Exam-day reminder',
                                      style: TextStyle(
                                        color: scheme.onSurface,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      date == null
                                          ? 'Set a date first'
                                          : _reminderSaving.contains(id)
                                          ? 'Saving…'
                                          : '8:00 AM · Malaysia time',
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: reminder,
                                onChanged:
                                    date == null ||
                                        (busy && !_reminderSaving.contains(id))
                                    ? null
                                    : (value) =>
                                          _toggleExamReminder(exam, value),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_examTab != 1) ...[
                    if (_examTab == 0) const Divider(),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Assessment Reminders',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _showReminderDialog(exam),
                          icon: const Icon(Icons.add),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                    if (future.isEmpty)
                      Text(
                        'No upcoming assessments',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    for (final item in future) _reminderCard(exam, item),
                    if (past.isNotEmpty) ...[
                      TextButton.icon(
                        onPressed: () => setState(() {
                          if (_expandedPast.contains(id)) {
                            _expandedPast.remove(id);
                          } else {
                            _expandedPast.add(id);
                          }
                        }),
                        icon: Icon(
                          _expandedPast.contains(id)
                              ? Icons.expand_less
                              : Icons.expand_more,
                        ),
                        label: Text('Past Assessments (${past.length})'),
                      ),
                      if (_expandedPast.contains(id))
                        for (final item in past) _reminderCard(exam, item),
                    ],
                  ],
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () async {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => CourseAssessmentScoresPage(
                            studentCourseId: id,
                            courseName: _courseName(exam),
                            courseDetails: EnrollmentService.enrollmentLabel(
                              exam,
                            ),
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
        ],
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

    final visibleExams = _filteredExamCourses();
    final visibleCourseIds = visibleExams.map(_courseId).toSet();
    return Scaffold(
      body: UniReportPageBody(
        title: const Text('Exam & Reminders'),
        allowBack: true,
        headerActions: [UniPageGuide.button(context, UniGuide.exam)],
        controls: [],
        child: _loading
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
                      SessionLoginAction(
                        error: _error,
                        fallback: FilledButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : UniPullRefresh(
                onRefresh: _load,
                child: ListView(
                  // ignore: deprecated_member_use
                  cacheExtent: 5000,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: [
                    UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.exam,
                      'hero',
                      _nextExamHero(upcoming),
                    ),
                    const SizedBox(height: 12),
                    UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.exam,
                      'stats',
                      Row(
                        children: [
                          _examStat(
                            'Scheduled',
                            upcoming.length,
                            Icons.event_available_outlined,
                          ),
                          const SizedBox(width: 8),
                          _examStat(
                            'Assessments',
                            upcomingAssessments.length,
                            Icons.assignment_outlined,
                          ),
                          const SizedBox(width: 8),
                          _examStat(
                            'Not set',
                            _exams
                                .where(
                                  (exam) =>
                                      _parseDate(exam['ExamDate']) == null,
                                )
                                .length,
                            Icons.event_note_outlined,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.exam,
                      'tabs',
                      _examSegments(
                        const ['All', 'Exams', 'Assessments'],
                        _examTab,
                        (value) => setState(() {
                          _examTab = value;
                          _examFilter = 0;
                        }),
                      ),
                    ),
                    const SizedBox(height: 12),
                    UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.exam,
                      'search',
                      _examFilters(),
                    ),
                    const SizedBox(height: 18),
                    if (_examTab != 1) ...[
                      const Text(
                        'Upcoming Assessments',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (!upcomingAssessments.any(
                        (item) => visibleCourseIds.contains(
                          (item['StudentCourseID'] as num).toInt(),
                        ),
                      ))
                        const Text('No upcoming assessments.'),
                      for (final item in upcomingAssessments)
                        for (final exam in visibleExams)
                          if (_courseId(exam) ==
                              (item['StudentCourseID'] as num).toInt())
                            UniPageGuide.target(
                              _spotlightContext,
                              UniGuide.exam,
                              'assessment',
                              _reminderCard(exam, item),
                              enabled: identical(
                                item,
                                upcomingAssessments.firstWhere(
                                  (candidate) => visibleCourseIds.contains(
                                    (candidate['StudentCourseID'] as num)
                                        .toInt(),
                                  ),
                                ),
                              ),
                            ),
                      const SizedBox(height: 20),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _examTab == 2
                                ? 'Assessment Records'
                                : 'Exam Schedule',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '${visibleExams.length}',
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (visibleExams.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: Text('No matching courses.')),
                      ),
                    for (final exam in visibleExams)
                      UniPageGuide.target(
                        _spotlightContext,
                        UniGuide.exam,
                        'examCard',
                        _examCard(exam),
                        enabled: identical(exam, visibleExams.first),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

// Separate controller lifecycle; no changes to the reminder page's state or API.
// Separate controller lifecycle; no changes to the reminder page's state or API.
class _ExamCountdownDeck extends StatefulWidget {
  const _ExamCountdownDeck({super.key, required this.cards});

  final List<Widget> cards;

  @override
  State<_ExamCountdownDeck> createState() => _ExamCountdownDeckState();
}

class _ExamCountdownDeckState extends State<_ExamCountdownDeck> {
  final PageController _controller = PageController(keepPage: false);
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int delta) {
    final target = _index + delta;
    if (!_controller.hasClients ||
        target < 0 ||
        target >= widget.cards.length) {
      return;
    }
    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _navButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Material(
        color: const Color(0x22FFFFFF),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, color: Colors.white, size: 20),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.cards.length;
    final scheme = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final faceHeight = 152.0 + (scale > 1 ? (scale - 1) * 120 : 0.0);
    final depth = count > 2
        ? 10.0
        : count > 1
        ? 5.0
        : 0.0;

    return SizedBox(
      height: faceHeight + depth,
      child: Stack(
        children: [
          if (count > 2)
            Positioned(
              left: 18,
              right: 18,
              top: 10,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          if (count > 1)
            Positioned(
              left: 10,
              right: 10,
              top: 5,
              bottom: depth - 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: faceHeight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: PageView.builder(
                controller: _controller,
                itemCount: count,
                onPageChanged: (index) => setState(() => _index = index),
                physics: count == 1
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemBuilder: (context, index) => widget.cards[index],
              ),
            ),
          ),
          if (count > 1)
            Positioned(
              left: 10,
              right: 10,
              top: 8,
              child: Row(
                children: [
                  _navButton(
                    icon: Icons.chevron_left_rounded,
                    enabled: _index > 0,
                    onTap: () => _move(-1),
                  ),
                  Expanded(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x22FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color(0x33FFFFFF)),
                        ),
                        child: Text(
                          '${_index + 1} / $count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _navButton(
                    icon: Icons.chevron_right_rounded,
                    enabled: _index < count - 1,
                    onTap: () => _move(1),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
