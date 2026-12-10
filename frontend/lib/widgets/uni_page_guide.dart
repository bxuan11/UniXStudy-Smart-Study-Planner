


import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import '../services/student_local_storage.dart';

enum UniGuide { exam, courses, gpa, timetable, smartPlan }

class _SpotStep {
  final String id;
  final String title;
  final String description;
  const _SpotStep(this.id, this.title, this.description);
}

List<_SpotStep> _steps(UniGuide guide, int stage) => switch (guide) {
  UniGuide.exam => const [
    _SpotStep(
      'hero',
      'Upcoming exams',
      'See your next exam and how many days you have left. Swipe or use the arrows to see other exams.',
    ),
    _SpotStep(
      'stats',
      'At a glance',
      'See how many exams are scheduled, assessment reminders and courses with no exam date.',
    ),
    _SpotStep(
      'tabs',
      'Choose what to see',
      'Switch between All, Exams and Assessments.',
    ),
    _SpotStep(
      'search',
      'Find a course',
      'Search by course name or use the filter and sort button.',
    ),
    _SpotStep(
      'assessment',
      'Assessment reminders',
      'Check the assessment date and time. Use the pencil to edit or the bin to delete.',
    ),
    _SpotStep(
      'examCard',
      'Set dates and reminders',
      'Tap a course to set its exam date, enable the exam-day reminder, add assessments or manage scores. Exam-day alerts are at 8 AM Malaysia time.',
    ),
  ],
  UniGuide.courses => const [
    _SpotStep(
      'hero',
      'Your programme',
      'Check your programme and semester. Change them in Academic Setup if needed.',
    ),
    _SpotStep(
      'tabs',
      'Choose your courses',
      'My Courses shows your enrolments. Available lists programme courses. Use Custom when a course is missing.',
    ),
    _SpotStep(
      'search',
      'Search and filter',
      'Find a course by name, filter the list or change the sort order.',
    ),
    _SpotStep(
      'add',
      'Add a course',
      'Browse available courses or add a missing custom course with its correct credits.',
    ),
    _SpotStep(
      'courseCard',
      'Manage a course',
      'Tap a course to view its details and scores, or select it if it is available to enrol.',
    ),
  ],
  UniGuide.gpa => const [
    _SpotStep(
      'hero',
      'Estimated results',
      'These are simulated grades, not official results. Your estimated GPA or CGPA may differ from your goal.',
    ),
    _SpotStep(
      'add',
      'Select semester courses',
      'Add courses from My Courses so the correct enrolled credit hours are used.',
    ),
    _SpotStep(
      'grade',
      'Try a predicted grade',
      'Choose the grade you hope to achieve. The estimate updates automatically.',
    ),
    _SpotStep(
      'history',
      'Previous results',
      'Select first semester if you have no previous results. Otherwise enter your official previous CGPA and completed credits.',
    ),
    _SpotStep(
      'goal',
      'Set your goal',
      'Enter your target CGPA and compare it with your estimate and required GPA.',
    ),
    _SpotStep(
      'apply',
      'Review your study goal',
      'Preview and confirm to save a new goal. Editing a simulation alone does not change the saved study plan.',
    ),
  ],
  UniGuide.timetable => const [
    _SpotStep(
      'goal',
      'Your saved study goal',
      'Tap the flag icon to view or change your goal. A goal is optional when creating a timetable.',
    ),
    _SpotStep(
      'weeklyTargets',
      'Weekly study targets',
      'Tap the target icon to check which courses need more scheduled study time.',
    ),
    _SpotStep(
      'tabs',
      'Change calendar view',
      'Switch between Day, Week and Month.',
    ),
    _SpotStep(
      'dates',
      'Move between dates',
      'Use the arrows to browse your schedule. In Week view, the slider changes the zoom.',
    ),
    _SpotStep(
      'calendar',
      'Your study sessions',
      'Tap a session for details and available actions. Start Focus when the session is available. Missed sessions may need recovery.',
    ),
    _SpotStep(
      'actions',
      'Manage your timetable',
      'Add a session manually or use Auto Adjust All to review and recover missed study time. Confirm suggested changes before they are saved.',
    ),
    _SpotStep(
      'generate',
      'Generate a timetable',
      'Choose courses, set available times and study preferences. Preview the timetable before confirming.',
    ),
  ],
  UniGuide.smartPlan => switch (stage) {
    1 => const [
      _SpotStep(
        'progress1',
        'Step 1 of 3',
        'First choose courses. Next you will set availability and study preferences.',
      ),
      _SpotStep(
        'selectAll',
        'Select all courses',
        'Tick this box to include all eligible courses, or untick it to choose individually.',
      ),
      _SpotStep(
        'courseCard',
        'Choose individual courses',
        'Tick the courses you want. Recommended hours help you plan. Risk pending means more academic data is needed.',
      ),
      _SpotStep(
        'next1',
        'Continue to availability',
        'After choosing your courses, tap the real Next button to set when you are free.',
      ),
    ],
    2 => const [
      _SpotStep(
        'progress2',
        'Step 2 of 3',
        'Set your available study times for the selected week.',
      ),
      _SpotStep(
        'days',
        'Choose a day',
        'Tap a day to enter its free time. You can leave days empty.',
      ),
      _SpotStep(
        'slot',
        'Add free time',
        'Add a time slot and choose a start and end time. Avoid overlaps and past times.',
      ),
      _SpotStep(
        'next2',
        'Check your availability',
        'When your available times are ready, tap the real Next button to continue.',
      ),
    ],
    _ => const [
      _SpotStep(
        'progress3',
        'Step 3 of 3',
        'Choose study preferences and review your weekly target.',
      ),
      _SpotStep(
        'weekly',
        'Weekly study target',
        'Compare recommended study time with the time you have available.',
      ),
      _SpotStep(
        'duration',
        'Session duration',
        'Choose how long each study session should last.',
      ),
      _SpotStep(
        'break',
        'Break time',
        'Choose a break between study sessions.',
      ),
      _SpotStep(
        'insights',
        'Academic insights',
        'Review academic risk and the recommended study hours if you want more detail.',
      ),
      _SpotStep(
        'next3',
        'Generate your preview',
        'Tap the real Generate Preview button to review the timetable. It is not saved until you confirm it.',
      ),
    ],
  },
};

class _PageTour {
  final String scope;
  final Map<String, GlobalKey<State<StatefulWidget>>> keys = {};
  late final ShowcaseView view;
  Completer<bool>? completion;
  bool disposed = false;

  _PageTour(this.scope) {
    view = ShowcaseView.register(
      scope: scope,
      enableAutoScroll: true,
      skipIfTargetNotPresent: true,
      disableBarrierInteraction: true,
      disableMovingAnimation: true,
      blurValue: 1.2,
      onFinish: () => finish(true),
      onDismiss: (_) => finish(true),
    );
  }

  GlobalKey<State<StatefulWidget>> key(String id) =>
      keys.putIfAbsent(id, () => GlobalKey<State<StatefulWidget>>());

  void finish(bool value) {
    final task = completion;
    if (task != null && !task.isCompleted) {
      task.complete(value);
    }
  }

  void dispose() {
    if (disposed) {
      return;
    }
    disposed = true;
    finish(false);
    view.unregister();
  }
}

class UniGuideStep {
  final IconData icon;
  final String title;
  final String detail;
  const UniGuideStep(this.icon, this.title, this.detail);
}

extension _GuideContent on UniGuide {
  String get title => switch (this) {
    UniGuide.exam => 'Exam & Reminders',
    UniGuide.courses => 'Course Selection',
    UniGuide.gpa => 'GPA & CGPA What-if',
    UniGuide.timetable => 'Timetable',
    UniGuide.smartPlan => 'Generate Study Plan',
  };

  List<UniGuideStep> get steps => switch (this) {
    UniGuide.exam => const [
      UniGuideStep(
        Icons.calendar_month_outlined,
        'Set your exam dates',
        'Open a course under Exam Schedule. Tap Set exam date or the edit icon, then choose the date.',
      ),
      UniGuideStep(
        Icons.notifications_active_outlined,
        'Turn on exam reminders',
        'Enable the exam-day reminder for the course. It is scheduled for 8:00 AM Malaysia time on the exam day.',
      ),
      UniGuideStep(
        Icons.assignment_outlined,
        'Add an assessment reminder',
        'Open a course and tap Add under Assessment Reminders. Choose the type, name, date, time and when to be reminded. Tap Save Reminder.',
      ),
      UniGuideStep(
        Icons.edit_note_outlined,
        'Record your marks',
        'Open a course and tap Manage Assessment Scores. Add your actual assessment results to help the system assess academic risk.',
      ),
      UniGuideStep(
        Icons.search_rounded,
        'Find and manage reminders',
        'Use All, Exams or Assessments, search by course name, or tap the filter icon. Edit or delete reminders when your plans change.',
      ),
    ],
    UniGuide.courses => const [
      UniGuideStep(
        Icons.school_outlined,
        'Check your programme',
        'The top card shows your programme and semester. Update your academic profile in Academic Setup if these details are incorrect.',
      ),
      UniGuideStep(
        Icons.library_books_outlined,
        'Choose your courses',
        'Open Available to browse courses for your programme. Select the courses you are taking this semester. Review the selected courses in My Courses.',
      ),
      UniGuideStep(
        Icons.add_circle_outline,
        'Add a missing course',
        'If a course is not listed, use Custom to add it. Enter its correct name, credits and course details, then save it. Select it if needed and check My Courses.',
      ),
      UniGuideStep(
        Icons.search_rounded,
        'Search and filter',
        'Use the search box or filter icon to find courses. My Courses shows your enrolled courses; Available and Custom help you find or add others.',
      ),
      UniGuideStep(
        Icons.edit_note_outlined,
        'Manage your courses',
        'Tap a course in My Courses to view its details and scores. Check that the enrolled courses and credit hours are correct before generating a study plan.',
      ),
    ],
    UniGuide.gpa => const [
      UniGuideStep(
        Icons.library_books_outlined,
        'Add your semester courses',
        'Tap Add from My Courses and select the courses you want to simulate. The system uses their enrolled credit hours.',
      ),
      UniGuideStep(
        Icons.grade_outlined,
        'Choose predicted grades',
        'Select the grade you hope to achieve for each course. The estimated results update as you change your choices. These are not official grades.',
      ),
      UniGuideStep(
        Icons.history_rounded,
        'Enter previous results',
        'For a first semester, select This is my first semester. Otherwise enter your previous CGPA and completed credits using your official results.',
      ),
      UniGuideStep(
        Icons.flag_outlined,
        'Set your CGPA goal',
        'Enter your target and check the required GPA. Your estimated result and your goal can be different. Try other grades to see whether your goal is achievable.',
      ),
      UniGuideStep(
        Icons.event_available_outlined,
        'Review and apply your goal',
        'Tap the preview and apply button. Review the suggested study time and confirm to save the goal. Editing a simulation alone does not change your saved study goal.',
      ),
      UniGuideStep(
        Icons.calendar_month_outlined,
        'Use your saved goal',
        'Open Timetable to view the saved goal and generate a study plan using the current recommendations. Review the new goal again before applying any changes.',
      ),
    ],
    UniGuide.timetable => const [
      UniGuideStep(
        Icons.flag_outlined,
        'Check your study goal',
        'Tap the flag icon beside the help icon to view or change your saved goal. A goal is optional; your study timetable can use the available recommendations.',
      ),
      UniGuideStep(
        Icons.track_changes_outlined,
        'Check weekly study targets',
        'Tap the target icon in the header to see which courses need more scheduled study time. Covered time includes saved sessions; recorded study shows actual progress.',
      ),
      UniGuideStep(
        Icons.calendar_view_week_outlined,
        'Choose your calendar view',
        'Switch between Day, Week and Month. Use the arrows to move through dates and the calendar icon to jump to a date. Adjust the zoom slider when available.',
      ),
      UniGuideStep(
        Icons.auto_awesome,
        'Generate a study timetable',
        'Tap Generate Timetable. Select courses, enter your available time and study preferences, then review the preview before confirming.',
      ),
      UniGuideStep(
        Icons.add_circle_outline,
        'Manage study sessions',
        'Tap Add Session to create one manually, or tap a session to see its details and available actions. Only editable sessions can be moved or changed.',
      ),
      UniGuideStep(
        Icons.timer_outlined,
        'Start a Focus Session',
        'Open a scheduled session when it is available and start the timer. Pause or end early if needed. Your recorded progress is saved; unfinished time may require recovery.',
      ),
      UniGuideStep(
        Icons.update_rounded,
        'Recover missed study time',
        'Use Auto Adjust for an individual missed session or Auto Adjust All for several. Review the suggested times, select the sessions and confirm. If no suitable time is found, review your availability. Recovery has a 48-hour grace period before automatic processing.',
      ),
      UniGuideStep(
        Icons.check_circle_outline,
        'Understand session status',
        'Planned and Rescheduled sessions are upcoming or scheduled; Completed means the study requirement was met. Missed means unfinished study time. Processing indicates ongoing recovery processing.',
      ),
    ],
    UniGuide.smartPlan => const [
      UniGuideStep(
        Icons.checklist_rounded,
        'Step 1: Select courses',
        'Tick the courses to include, or tap Select All Courses. Check their weekly study recommendations. Risk pending means more results are needed for a risk assessment. Tap Next.',
      ),
      UniGuideStep(
        Icons.schedule_outlined,
        'Step 2: Set your availability',
        'Choose the days you can study. Add start and end times using Add Time Slot. Add more slots as needed and avoid past times or conflicts with saved sessions. Tap Next.',
      ),
      UniGuideStep(
        Icons.tune_rounded,
        'Step 3: Set study preferences',
        'Choose a preferred session duration (30, 60, 90 or 120 minutes) and a break of 15 or 30 minutes. Review the recommended hours and available study time.',
      ),
      UniGuideStep(
        Icons.analytics_outlined,
        'Review academic insights',
        'Use View Insights to understand academic risk and study recommendations. Initial plans can use credits and available academic information before assessment results are recorded.',
      ),
      UniGuideStep(
        Icons.event_available_outlined,
        'Preview and confirm',
        'Tap Generate Preview. Review the proposed timetable and any limitations. Confirm only when the suggested sessions fit your schedule; a preview is not a saved timetable.',
      ),
    ],
  };
}

class UniPageGuide {
  static final _tours = Expando<_PageTour>();
  static int _scopeId = 0;
  static _PageTour? _active;

  static _PageTour _tour(BuildContext context) =>
      _tours[context] ??= _PageTour('unixstudy_spotlight_${_scopeId++}');

  static void dispose(BuildContext context) {
    final tour = _tours[context];
    if (tour == null) {
      return;
    }
    if (identical(_active, tour)) {
      _active = null;
    }
    tour.dispose();
    _tours[context] = null;
  }

  static Widget target(
    BuildContext page,
    UniGuide guide,
    String id,
    Widget child, {
    int stage = 0,
    bool enabled = true,
  }) {
    if (!enabled) {
      return child;
    }
    final steps = _steps(guide, stage);
    final item = steps.firstWhere((step) => step.id == id);
    final tour = _tour(page);
    final colors = Theme.of(page).colorScheme;
    return Showcase(
      key: tour.key(id),
      scope: tour.scope,
      title: item.title,
      description: item.description,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontWeight: FontWeight.w800,
        fontSize: 16,
      ),
      descTextStyle: TextStyle(
        color: colors.onSurfaceVariant,
        fontSize: 13,
        height: 1.4,
      ),
      tooltipBackgroundColor: colors.surface,
      tooltipBorderRadius: BorderRadius.circular(16),
      tooltipPadding: const EdgeInsets.all(14),
      targetBorderRadius: BorderRadius.circular(12),
      targetPadding: const EdgeInsets.all(4),
      overlayColor: Colors.black,
      overlayOpacity: 0.64,
      blurValue: 1.2,
      disableBarrierInteraction: true,
      disableDefaultTargetGestures: true,
      showArrow: true,
      targetTooltipGap: 10,
      tooltipActionConfig: const TooltipActionConfig(
        position: TooltipActionPosition.inside,
        alignment: MainAxisAlignment.spaceBetween,
        actionGap: 12,
      ),
      tooltipActions: [
        TooltipActionButton(
          type: TooltipDefaultActionType.skip,
          name: 'Skip',
          backgroundColor: colors.surfaceContainerHighest,
          textStyle: TextStyle(color: colors.onSurface),
        ),
        TooltipActionButton(
          type: TooltipDefaultActionType.next,
          name: id == steps.last.id ? 'Done' : 'Next',
          backgroundColor: colors.primary,
          textStyle: TextStyle(color: colors.onPrimary),
        ),
      ],
      child: child,
    );
  }

  static Widget button(BuildContext context, UniGuide guide) => IconButton(
    tooltip: 'How to use',
    icon: Icon(
      Icons.help_outline_rounded,
      size: 22,
      color: Theme.of(context).colorScheme.primary,
    ),
    onPressed: () async {
      await show(context, guide);
    },
  );

  static bool _current(BuildContext context) =>
      context.mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  static Future<void> first(
    BuildContext context,
    UniGuide guide, {
    int stage = 0,
  }) async {
    if (!context.mounted) {
      return;
    }
    if (!_current(context) || _manualOpen) {
      return;
    }
    try {
      final preference = 'unixstudy_spotlight_v1_${guide.name}_$stage';
      final key = await StudentLocalStorage.scopedKey(preference);
      final legacyKey = await StudentLocalStorage.scopedKey(
        'unixstudy_guide_v1_${guide.name}',
      );
      final prefs = await SharedPreferences.getInstance();
      if (!context.mounted) {
        return;
      }
      if (!_current(context) ||
          _manualOpen ||
          prefs.getBool(key) == true ||
          prefs.getBool(legacyKey) == true) {
        return;
      }
      final completed = await _display(context, guide, stage);
      if (completed && await StudentLocalStorage.scopedKey(preference) == key) {
        await prefs.setBool(key, true);
      }
    } catch (error) {
      debugPrint('UniXStudy first guide: $error');
    }
  }

  // normal help is independent of showcase targets.
  static bool _manualOpen = false;

  static Future<void> show(
    BuildContext context,
    UniGuide guide, {
    int stage = 0,
  }) async {
    if (!context.mounted || _manualOpen) {
      return;
    }
    _manualOpen = true;
    try {
      // A manual request must never be blocked by a pending first-visit tour.
      final active = _active;
      if (active != null && !active.disposed) {
        active.finish(false);
        try {
          active.view.dismiss();
        } catch (error) {
          debugPrint('UniXStudy spotlight dismissal: $error');
        }
      }
      if (!context.mounted) {
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) {
          final theme = Theme.of(sheetContext);
          final colors = theme.colorScheme;
          final items = guide.steps;
          return SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * 0.72,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.help_outline_rounded,
                          color: colors.primary,
                          size: 24,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'How to use',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close instructions',
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    Text(
                      guide.title,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, index) {
                          final item = items[index];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest.withValues(
                                alpha: 0.42,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(
                                    item.icon,
                                    size: 20,
                                    color: colors.onPrimaryContainer,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        item.detail,
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.45,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('Got it'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } finally {
      _manualOpen = false;
    }
  }

  static Future<bool> _display(
    BuildContext context,
    UniGuide guide,
    int stage,
  ) async {
    if (!context.mounted) {
      return false;
    }
    if (!_current(context) || _manualOpen || _active != null) {
      return false;
    }
    final steps = _steps(guide, stage);
    // Wait for real page content, not the loading skeleton.
    _PageTour? tour;
    for (var i = 0; i < 80; i++) {
      if (!context.mounted) {
        return false;
      }
      if (!_current(context) || _manualOpen || _active != null) {
        return false;
      }
      tour = _tours[context];
      if (tour != null &&
          !tour.disposed &&
          steps.any((step) => tour!.keys[step.id]?.currentContext != null)) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    if (!context.mounted) {
      return false;
    }
    if (!_current(context) ||
        _manualOpen ||
        _active != null ||
        tour == null ||
        tour.disposed) {
      return false;
    }
    final current = tour;
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted) {
      return false;
    }
    if (!_current(context) ||
        _manualOpen ||
        _active != null ||
        current.disposed) {
      return false;
    }
    final keys = <GlobalKey<State<StatefulWidget>>>[
      for (final step in steps)
        if (current.keys[step.id]?.currentContext != null)
          current.keys[step.id]!,
    ];
    if (keys.isEmpty) {
      return false;
    }
    _active = current;
    final completion = Completer<bool>();
    current.completion = completion;
    // System Back exits the guide rather than leaving the page unexpectedly.
    final route = ModalRoute.of(context);
    final history = LocalHistoryEntry(
      onRemove: () {
        if (!completion.isCompleted) {
          current.finish(false);
          if (!current.disposed) {
            current.view.dismiss();
          }
        }
      },
    );
    route?.addLocalHistoryEntry(history);
    final watcher = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!completion.isCompleted &&
          (!context.mounted || !_current(context) || current.disposed)) {
        current.finish(false);
        if (!current.disposed) {
          current.view.dismiss();
        }
      }
    });
    try {
      current.view.startShowCase(keys);
      return await completion.future;
    } finally {
      watcher.cancel();
      current.finish(false);
      history.remove();
      current.completion = null;
      if (identical(_active, current)) {
        _active = null;
      }
    }
  }
}
