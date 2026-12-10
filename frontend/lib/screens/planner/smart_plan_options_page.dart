


import '../../widgets/uni_page_guide.dart';


import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import '../../services/enrollment_service.dart';
import '../../widgets/app_popup.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'study_insights_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/auth_service.dart';

class SmartPlanOptions {
  final DateTime weekStart;
  final List<Map<String, dynamic>> freeSlots;
  final int durationMinutes;
  final int breakMinutes;
  final double? capacityHours;
  final Set<int>? selectedCourseIds;

  const SmartPlanOptions({
    required this.weekStart,
    required this.freeSlots,
    required this.durationMinutes,
    required this.breakMinutes,
    required this.capacityHours,
    this.selectedCourseIds,
  });
}

class SmartPlanOptionsPage extends StatefulWidget {
  final DateTime weekStart;
  final List<Map<String, dynamic>> summaries;

  const SmartPlanOptionsPage({
    super.key,
    required this.weekStart,
    required this.summaries,
  });

  @override
  State<SmartPlanOptionsPage> createState() => _SmartPlanOptionsPageState();
}

class _SmartPlanOptionsPageState extends State<SmartPlanOptionsPage> {
  BuildContext get _spotlightContext => context;

  late DateTime _planningWeekStart;

  

  double get _targetRecommendedHours {
    double total = 0;

    for (final course in widget.summaries) {
      if (!_selectedCourseIds.contains(course['id'])) {
        continue;
      }

      final hours = double.tryParse(course['hours']?.toString() ?? '');

      if (hours != null && hours.isFinite && hours > 0) {
        total += hours;
      }
    }

    return total;
  }

  double get _targetAvailableHours {
    int totalMinutes = 0;

    for (int day = 1; day <= 7; day++) {
      if (_isPastDay(day)) continue;

      final intervals = <List<int>>[];

      for (final slot in slots[day] ?? <List<int>>[]) {
        if (slot.length < 2 ||
            slot[0] < 0 ||
            slot[1] <= slot[0] ||
            slot[1] > 1440) {
          continue;
        }

        if (_overlapsOccupied(day, slot[0], slot[1])) {
          continue;
        }

        intervals.add([slot[0], slot[1]]);
      }

      intervals.sort((a, b) => a[0].compareTo(b[0]));

      int lastEnd = -1;

      for (final interval in intervals) {
        final start = interval[0] > lastEnd ? interval[0] : lastEnd;

        if (interval[1] > start) {
          totalMinutes += interval[1] - start;
        }

        if (interval[1] > lastEnd) {
          lastEnd = interval[1];
        }
      }
    }

    return totalMinutes / 60.0;
  }

  String _targetHoursLabel(double value) {
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }

  Widget _weeklyTargetCard() {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final available = _targetAvailableHours;
    final recommended = _targetRecommendedHours;

    final remaining = recommended > available ? recommended - available : 0.0;

    final reached = recommended > 0 && remaining == 0;

    final statusColor = reached
        ? (dark ? Colors.green.shade300 : Colors.green.shade700)
        : (dark ? Colors.amber.shade300 : Colors.orange.shade800);

    final progress = recommended > 0
        ? (available / recommended).clamp(0.0, 1.0).toDouble()
        : 0.0;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),

      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            children: [
              Icon(
                Icons.track_changes_outlined,
                size: 16,
                color: colors.primary,
              ),

              const SizedBox(width: 6),

              const Expanded(
                child: Text(
                  'Weekly Study Target',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),

          const SizedBox(height: 6),

          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${_targetHoursLabel(available)}h',
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                TextSpan(
                  text: ' / ${_targetHoursLabel(recommended)}h recommended',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 7),

          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              color: reached ? statusColor : colors.primary,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),

          const SizedBox(height: 7),

          Row(
            children: [
              Icon(
                reached ? Icons.check_circle_outline : Icons.access_time,
                size: 14,
                color: statusColor,
              ),

              const SizedBox(width: 5),

              Expanded(
                child: Text(
                  recommended <= 0
                      ? 'Recommended hours unavailable'
                      : reached
                      ? 'Availability target reached'
                      : '${_targetHoursLabel(remaining)}h more availability recommended',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 4),

          Text(
            'Before breaks. You can still generate a plan.',
            style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  

  final Map<String, List<List<int>>> _excludedStudyDays = {};

  String _studyDayKey(int day) {
    return '${_planningWeekStart.toIso8601String()}-$day';
  }

  int _configuredSlotCount(int day) {
    final active = slots[day] ?? <List<int>>[];

    final excluded = _excludedStudyDays[_studyDayKey(day)] ?? <List<int>>[];

    bool validSlot(List<int> slot) {
      return slot.length >= 2 && slot[0] >= 0 && slot[1] > slot[0];
    }

    final activeCount = active.where(validSlot).length;

    final excludedCount = excluded.where(validSlot).length;

    return activeCount > 0 ? activeCount : excludedCount;
  }

  bool _hasConfiguredStudyDay(int day) {
    return (slots[day] ?? <List<int>>[]).any(
      (slot) => slot.length >= 2 && slot[0] >= 0 && slot[1] > slot[0],
    );
  }

  bool _hasExcludedStudyDay(int day) {
    return _excludedStudyDays.containsKey(_studyDayKey(day));
  }

  void _toggleSelectedStudyDay(int day) {
    if (_isPastDay(day)) return;

    final key = _studyDayKey(day);

    setState(() {
      if (_hasConfiguredStudyDay(day)) {
        _excludedStudyDays[key] = [
          for (final slot in slots[day]!) List<int>.from(slot),
        ];

        slots[day]!.clear();
      } else if (_hasExcludedStudyDay(day)) {
        slots[day] = _excludedStudyDays.remove(key)!;
      }

      _availabilityError = null;
    });
  }

  Widget _selectedStudyDaysChips() {
    final colors = Theme.of(context).colorScheme;

    final configuredDays = [
      for (int day = 1; day <= 7; day++)
        if (!_isPastDay(day) &&
            (_hasConfiguredStudyDay(day) || _hasExcludedStudyDay(day)))
          day,
    ];

    if (configuredDays.isEmpty) {
      return const Text(
        'No study days configured yet.',
        style: TextStyle(fontSize: 13),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,

          children: [
            for (final day in configuredDays)
              FilterChip(
                visualDensity: VisualDensity.compact,

                selected: _hasConfiguredStudyDay(day),

                showCheckmark: true,

                checkmarkColor: colors.primary,

                selectedColor: colors.primaryContainer,

                onSelected: (_) {
                  _toggleSelectedStudyDay(day);
                },

                label: Text(
                  '${days[day - 1]} '
                  '${_planningWeekStart.add(Duration(days: day - 1)).day}/'
                  '${_planningWeekStart.add(Duration(days: day - 1)).month}',
                ),
              ),
          ],
        ),

        const SizedBox(height: 8),

        Text(
          'Tap a day to select or unselect it.',
          style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }

  

  bool _choosingCourses = true;
  
  bool _submittingPreview = false;

  late final Set<int> _selectedCourseIds = widget.summaries
      .where((row) => row['id'] is int)
      .map((row) => row['id'] as int)
      .toSet();

  Set<int> get _allCourseIds => widget.summaries
      .where((row) => row['id'] is int)
      .map((row) => row['id'] as int)
      .toSet();

  int get _displayStep => _choosingCourses ? 1 : step + 2;

  Widget courseSelectionStep() {
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Text(
          'Select Courses',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
            color: colors.onSurface,
          ),
        ),

        const SizedBox(height: 8),

        Text(
          'Choose the courses to include '
          'in your study plan.',
          style: TextStyle(color: colors.onSurfaceVariant, height: 1.5),
        ),

        const SizedBox(height: 20),

        UniPageGuide.target(
          _spotlightContext,
          UniGuide.smartPlan,
          'selectAll',
          Container(
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),

            child: CheckboxListTile(
              title: Text(
                'Select All Courses',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: colors.onPrimaryContainer,
                ),
              ),

              subtitle: Text(
                '${_selectedCourseIds.length} '
                'of ${_allCourseIds.length} selected',
                style: TextStyle(color: colors.onPrimaryContainer),
              ),

              value:
                  _allCourseIds.isNotEmpty &&
                  _selectedCourseIds.length == _allCourseIds.length,

              onChanged: (value) {
                setState(() {
                  _selectedCourseIds.clear();

                  if (value == true) {
                    _selectedCourseIds.addAll(_allCourseIds);
                  }
                });
              },
            ),
          ),
          stage: 1,
        ),

        const SizedBox(height: 12),

        for (final course in widget.summaries)
          if (course['id'] is int)
            Builder(
              builder: (context) {
                final id = course['id'] as int;

                final risk = course['risk']?.toString() ?? 'Unknown';

                final lowerRisk = risk.toLowerCase();

                final dark = Theme.of(context).brightness == Brightness.dark;

                final riskColor = lowerRisk == 'pending'
                    ? colors.onSurfaceVariant
                    : lowerRisk.contains('high')
                    ? colors.error
                    : lowerRisk.contains('medium')
                    ? (dark ? Colors.amber.shade300 : Colors.orange.shade800)
                    : (dark ? Colors.green.shade300 : Colors.green.shade700);

                final hours = double.tryParse(
                  course['hours']?.toString() ?? '',
                );

                return UniPageGuide.target(
                  _spotlightContext,
                  UniGuide.smartPlan,
                  'courseCard',
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),

                    elevation: 0,

                    color: colors.surface,

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: _selectedCourseIds.contains(id)
                            ? colors.primary.withAlpha(110)
                            : colors.outlineVariant,
                      ),
                    ),

                    child: CheckboxListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),

                      title: Text(
                        course['name']?.toString() ?? 'Course',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),

                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),

                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [
                            Text(
                              risk == 'Pending' ? 'Risk pending' : '$risk Risk',
                              style: TextStyle(
                                color: riskColor,
                                fontWeight: FontWeight.w500,
                              ),
                            ),

                            if (hours != null)
                              Text(
                                '${hours.toStringAsFixed(1)} '
                                'recommended hours/week',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),

                      value: _selectedCourseIds.contains(id),

                      onChanged: (value) {
                        setState(() {
                          if (value == true) {
                            _selectedCourseIds.add(id);
                          } else {
                            _selectedCourseIds.remove(id);
                          }
                        });
                      },
                    ),
                  ),
                  stage: 1,
                  enabled: identical(
                    course,
                    widget.summaries.firstWhere((row) => row['id'] is int),
                  ),
                );
              },
            ),
      ],
    );
  }

  DateTime _monday(DateTime value) {
    final date = DateUtils.dateOnly(value);
    return date.subtract(Duration(days: date.weekday - 1));
  }

  String _weekText(DateTime date) {
    final end = date.add(const Duration(days: 6));

    String label(DateTime value) =>
        '${value.day.toString().padLeft(2, '0')}/'
        '${value.month.toString().padLeft(2, '0')}/'
        '${value.year}';

    return '${label(date)} - ${label(end)}';
  }

  Future<void> _changePlanningWeek(int direction) async {
    final target = _planningWeekStart.add(Duration(days: direction * 7));

    if (target.isBefore(_monday(DateTime.now()))) return;

    // Finish saving the old week's draft before switching.
    await _pendingDraftWrite;
    if (!mounted) return;

    _restoringDraft = true;

    setState(() {
      _draftReady = false;
      _planningWeekStart = target;
      step = 0;
      selectedDay = 1;
      _availabilityError = null;

      for (int day = 1; day <= 7; day++) {
        slots[day] = [];
      }
    });

    await _restoreDraft();
  }

  Map<int, List<List<int>>> _occupied = {};
  bool _occupiedReady = false;
  String? _occupiedError;

  int? _timeMinutes(dynamic value) {
    final parts = value.toString().split(':');
    if (parts.length < 2) return null;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);

    if (hour == null || minute == null) return null;
    return hour * 60 + minute;
  }

  bool _overlapsOccupied(int day, int start, int end) {
    for (final busy in _occupied[day] ?? <List<int>>[]) {
      if (start < busy[1] && end > busy[0]) return true;
    }
    return false;
  }

  Future<void> _loadOccupiedSlots() async {
    if (!mounted) return;

    final requestedWeek = _planningWeekStart;
    setState(() {
      _occupiedReady = false;
      _occupiedError = null;
    });

    try {
      String key(DateTime date) =>
          '${date.year}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';

      final response = await EnrollmentService.request(
        'GET',
        '/session-progress/history',
        query: {
          'start_date': key(requestedWeek),
          'end_date': key(requestedWeek.add(const Duration(days: 6))),
        },
      );

      final fetched = <int, List<List<int>>>{
        for (int day = 1; day <= 7; day++) day: [],
      };

      final rows = response['Sessions'];
      if (rows is! List) {
        throw const FormatException('Invalid saved sessions response.');
      }

      for (final raw in rows) {
        if (raw is! Map) continue;

        final status = raw['Status']?.toString() ?? '';
        if (status == 'Missed') continue;

        final date = DateTime.tryParse(raw['ScheduledDate']?.toString() ?? '');
        final start = _timeMinutes(raw['StartTime']);
        final end = _timeMinutes(raw['EndTime']);

        if (date == null || start == null || end == null) continue;

        final day = date.difference(requestedWeek).inDays + 1;

        if (day >= 1 && day <= 7 && end > start) {
          fetched[day]!.add([start, end]);
        }
      }

      if (!mounted || !DateUtils.isSameDay(_planningWeekStart, requestedWeek)) {
        return;
      }

      setState(() {
        _occupied = fetched;
        _occupiedReady = true;
        _availabilityError = null;
        _occupiedError = null;

        // Keep the student's draft. Validation explains conflicts instead of deleting input.
      });
    } catch (e) {
      debugPrint("Availability lookup failed: $e");
      if (!mounted || !DateUtils.isSameDay(_planningWeekStart, requestedWeek)) {
        return;
      }

      setState(() {
        _occupiedReady = false;
        _occupiedError = 'Could not check existing sessions.';
      });
    }
  }

  
  int? _validEndForStart(int index, int start) {
    final old = slots[selectedDay]![index];
    final preferredEnd = start + (old[1] - old[0]);
    if (canUse(selectedDay, index, start, preferredEnd)) return preferredEnd;
    if (canUse(selectedDay, index, start, start + 30)) return start + 30;
    return null;
  }

  bool _timeChoiceAllowed(int value, int? index, bool isEnd) {
    if (!_occupiedReady ||
        index == null ||
        index < 0 ||
        index >= (slots[selectedDay]?.length ?? 0)) {
      return false;
    }
    final current = slots[selectedDay]![index];
    return isEnd
        ? canUse(selectedDay, index, current[0], value)
        : _validEndForStart(index, value) != null;
  }

  
  bool _draftReady = false;
  bool _restoringDraft = false;
  Future<void> _pendingDraftWrite = Future<void>.value();

  Future<String?> _draftStorageKey() async {
    final token = await AuthService.getToken();
    if (token == null) return null;

    final parts = token.split('.');
    if (parts.length != 3) return null;

    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );

    if (payload is! Map) return null;

    final student = payload['sub']?.toString();
    if (student == null || student.isEmpty) return null;

    final monday = _planningWeekStart;
    final week =
        '${monday.year}-'
        '${monday.month.toString().padLeft(2, '0')}-'
        '${monday.day.toString().padLeft(2, '0')}';

    return 'unixstudy_smart_plan_draft_${student}_$week';
  }

  String _draftSnapshot() {
    return jsonEncode({
      'slots': {
        for (final entry in slots.entries) entry.key.toString(): entry.value,
      },
      'selectedDay': selectedDay,
      'step': step,
      'duration': duration,
      'rest': rest,
      'customCapacity': customCapacity,
      'weeklyHours': weeklyHours,
    });
  }

  void _queueDraftSave() {
    final snapshot = _draftSnapshot();

    // Keep writes in order, even when the user edits quickly.
    _pendingDraftWrite = _pendingDraftWrite
        .then((_) async {
          final key = await _draftStorageKey();
          if (key == null) return;

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, snapshot);
        })
        .catchError((Object error) {
          debugPrint('Smart Plan draft save: $error');
        });
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);

    if (_draftReady && !_restoringDraft) {
      _queueDraftSave();
    }
  }

  @override
  void initState() {
    super.initState();
    _planningWeekStart = _monday(widget.weekStart);
    unawaited(_restoreDraft());
  }

  Future<void> _restoreDraft() async {
    _restoringDraft = true;

    try {
      final key = await _draftStorageKey();

      if (key != null) {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(key);

        if (raw != null) {
          final decoded = jsonDecode(raw);

          if (decoded is Map && mounted) {
            final savedSlots = decoded['slots'];

            final restored = <int, List<List<int>>>{};

            if (savedSlots is Map) {
              for (int day = 1; day <= 7; day++) {
                final rawDay = savedSlots[day.toString()];

                if (rawDay is List) {
                  restored[day] = [
                    for (final item in rawDay)
                      if (item is List &&
                          item.length == 2 &&
                          item[0] is int &&
                          item[1] is int)
                        [item[0] as int, item[1] as int],
                  ];
                } else {
                  restored[day] = [];
                }
              }
            }

            final today = DateUtils.dateOnly(DateTime.now());

            for (int day = 1; day <= 7; day++) {
              final date = _dateForDay(day);

              if (date.isBefore(today)) {
                restored[day] = [];
              } else if (DateUtils.isSameDay(date, today)) {
                final earliest = _earliestStart(day);
                restored[day]?.removeWhere((slot) => slot[0] < earliest);
              }
            }

            setState(() {
              if (restored.length == 7) {
                slots
                  ..clear()
                  ..addAll(restored);
              }

              final savedDay = decoded['selectedDay'];
              if (savedDay is int && savedDay >= 1 && savedDay <= 7) {
                selectedDay = savedDay;
              }

              step = 0;

              final savedDuration = decoded['duration'];
              if ([30, 60, 90, 120].contains(savedDuration)) {
                duration = savedDuration as int;
              }

              final savedRest = decoded['rest'];
              if ([15, 30].contains(savedRest)) {
                rest = savedRest as int;
              }

              if (decoded['customCapacity'] is bool) {
                customCapacity = decoded['customCapacity'] as bool;
              }

              final savedHours = decoded['weeklyHours'];
              if (savedHours is num && savedHours >= 1 && savedHours <= 40) {
                weeklyHours = savedHours.toDouble();
              }
            });
          }
        }
      }
    } catch (error) {
      debugPrint('Smart Plan draft restore: $error');
    } finally {
      _restoringDraft = false;

      if (mounted) {
        setState(() {
          final today = DateUtils.dateOnly(DateTime.now());
          if (!_dateForDay(7).isBefore(today) && _isPastDay(selectedDay)) {
            selectedDay = _dateForDay(1).isAfter(today) ? 1 : today.weekday;
          }
          _draftReady = true;
        });
        unawaited(_loadOccupiedSlots());
        _scheduleTutorial();
      }
    }
  }

  
  final GlobalKey _daysGuideKey = GlobalKey();
  final GlobalKey _addGuideKey = GlobalKey();
  final GlobalKey _nextGuideKey = GlobalKey();
  final GlobalKey _durationGuideKey = GlobalKey();
  final GlobalKey _breakGuideKey = GlobalKey();
  Future<void> _maybeShowTutorial({bool force = false}) async {
    if (!mounted || (!force && !_draftReady)) {
      return;
    }
    if (force) {
      await UniPageGuide.show(context, UniGuide.smartPlan, stage: _displayStep);
    } else {
      await UniPageGuide.first(
        context,
        UniGuide.smartPlan,
        stage: _displayStep,
      );
    }
  }

  void _scheduleTutorial() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_maybeShowTutorial());
      }
    });
  }

  static const blue = Color(0xFF3157C7);

  int step = 0;
  int selectedDay = 1;
  int duration = 90;
  int rest = 30;
  bool customCapacity = false;
  double weeklyHours = 12;

  final Map<int, List<List<int>>> slots = {
    1: [],
    2: [],
    3: [],
    4: [],
    5: [],
    6: [],
    7: [],
  };

  static const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String clock(int value) =>
      '${(value ~/ 60).toString().padLeft(2, '0')}:'
      '${(value % 60).toString().padLeft(2, '0')}';

  DateTime _dateForDay(int day) =>
      DateUtils.dateOnly(_planningWeekStart.add(Duration(days: day - 1)));

  bool _isPastDay(int day) =>
      _dateForDay(day).isBefore(DateUtils.dateOnly(DateTime.now()));

  int _earliestStart(int day) {
    if (!DateUtils.isSameDay(_dateForDay(day), DateTime.now())) {
      return 480;
    }

    final now = DateTime.now();
    final minutes = now.hour * 60 + now.minute;
    return (((minutes + 29) ~/ 30) * 30).clamp(480, 1320).toInt();
  }

  bool canUse(int day, int index, int start, int end) {
    if (_isPastDay(day) || start < _earliestStart(day)) {
      return false;
    }

    if (start < 480 || end > 1320 || end - start < 30) {
      return false;
    }

    if (!_occupiedReady || _overlapsOccupied(day, start, end)) {
      return false;
    }

    final items = slots[day]!;
    for (int i = 0; i < items.length; i++) {
      if (i == index) continue;
      if (start < items[i][1] && end > items[i][0]) {
        return false;
      }
    }
    return true;
  }

  void updateSlot(int index, int start, int end) {
    if (!canUse(selectedDay, index, start, end)) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid or overlapping time slot.')),
      );
      return;
    }

    setState(() {
      slots[selectedDay]![index] = [start, end];
      _availabilityError = null;
    });
  }

  Future<void> addSlot() async {
    // Do not treat loading as a fully occupied timetable.
    if (!_occupiedReady) {
      await _loadOccupiedSlots();

      if (!mounted) return;

      if (!_occupiedReady) {
        setState(() {
          _availabilityError =
              'Unable to check saved study sessions. Tap Retry.';
        });
        return;
      }
    }

    if (_isPastDay(selectedDay)) {
      setState(() {
        _availabilityError = 'This date has already passed.';
      });
      return;
    }

    // Search for the first free 60-minute interval.
    // Occupied intervals are skipped, not used to block the day.
    final earliest = _earliestStart(selectedDay);

    for (int start = earliest; start <= 1290; start += 30) {
      final end = canUse(selectedDay, -1, start, start + 60)
          ? start + 60
          : start + 30;

      if (!canUse(selectedDay, -1, start, end)) {
        continue;
      }

      if (!mounted) return;

      setState(() {
        slots[selectedDay]!.add([start, end]);
        _availabilityError = null;
      });

      return;
    }

    if (!mounted) return;

    setState(() {
      _availabilityError = 'No available study time remains for this day.';
    });
  }

  Widget timeDropdown(
    int value,
    ValueChanged<int> onChange, {
    int minimum = 480,
    int maximum = 1320,
    int? slotIndex,
    bool isEnd = false,
  }) {
    final earliest = _earliestStart(selectedDay);
    final lower = minimum > earliest ? minimum : earliest;

    final availableTimes = <int>[
      for (int m = lower; m <= maximum; m += 30)
        if (_timeChoiceAllowed(m, slotIndex, isEnd)) m,
    ];

    return DropdownButton<int>(
      isExpanded: true,
      value: availableTimes.contains(value) ? value : null,
      hint: const Text('Select time'),
      items: [
        for (final m in availableTimes)
          DropdownMenuItem<int>(value: m, child: Text(clock(m))),
      ],
      onChanged: (selected) {
        if (selected != null) {
          onChange(selected);
        }
      },
    );
  }

  Widget availabilityStep() {
    final current = slots[selectedDay]!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'When are you free to study?',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Tap Mon to Sun to set study time for each day. '
          'All seven days are optional. Tap Next only after '
          'you have finished setting your availability.',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous week',
              onPressed: _planningWeekStart.isAfter(_monday(DateTime.now()))
                  ? () => _changePlanningWeek(-1)
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                'Planning week: ${_weekText(_planningWeekStart)}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: blue,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next week',
              onPressed: () => _changePlanningWeek(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (_availabilityError != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _availabilityError!,
              style: const TextStyle(
                color: Colors.red,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (!_occupiedReady)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _occupiedError == null
                ? const Text(
                    'Checking existing study sessions...',
                    style: TextStyle(fontSize: 12),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Text(
                          _occupiedError!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      SessionLoginAction(
                        error: _occupiedError,
                        fallback: TextButton(
                          onPressed: _loadOccupiedSlots,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  ),
          ),
        const SizedBox(height: 20),
        UniPageGuide.target(
          _spotlightContext,
          UniGuide.smartPlan,
          'days',
          Wrap(
            key: _daysGuideKey,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (int day = 1; day <= 7; day++)
                ChoiceChip(
                  showCheckmark: false,

                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!_isPastDay(day) &&
                          slots[day]!.any(
                            (slot) =>
                                slot.length >= 2 &&
                                slot[0] >= 0 &&
                                slot[1] > slot[0],
                          ))
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.check_circle_outline,
                            size: 15,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.green.shade300
                                : Colors.green.shade700,
                          ),
                        ),
                      Text('${days[day - 1]} (${_configuredSlotCount(day)})'),
                    ],
                  ),
                  selected: selectedDay == day && !_isPastDay(day),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(
                      color: selectedDay == day
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  labelStyle: TextStyle(
                    color: _isPastDay(day) ? Colors.grey : null,
                  ),
                  onSelected: _isPastDay(day)
                      ? null
                      : (_) => setState(() {
                          selectedDay = day;
                          _availabilityError = null;
                        }),
                ),
            ],
          ),
          stage: 2,
        ),
        const SizedBox(height: 10),
        Text(
          'Total available time: ${_availableMinutes ~/ 60}h ${_availableMinutes % 60}m',
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),

        const SizedBox(height: 12),

        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),

          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Selected Study Days',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 6),

              _selectedStudyDaysChips(),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Text(
          '${days[selectedDay - 1]} availability',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (int i = 0; i < current.length; i++)
          Card(
            key: ValueKey('$selectedDay-$i'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Expanded(
                    child: timeDropdown(
                      current[i][0],
                      (v) {
                        final end = _validEndForStart(i, v);
                        if (end != null) updateSlot(i, v, end);
                      },
                      maximum: 1290,
                      slotIndex: i,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('to'),
                  ),
                  Expanded(
                    child: timeDropdown(
                      current[i][1],
                      (v) => updateSlot(i, current[i][0], v),
                      minimum: current[i][0] + 30,
                      slotIndex: i,
                      isEnd: true,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove slot',
                    onPressed: () => setState(() {
                      current.removeAt(i);
                      _availabilityError = null;
                    }),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        UniPageGuide.target(
          _spotlightContext,
          UniGuide.smartPlan,
          'slot',
          OutlinedButton.icon(
            key: _addGuideKey,
            onPressed: addSlot,
            icon: const Icon(Icons.add),
            label: const Text('Add Time Slot'),
          ),
          stage: 2,
        ),
        if (current.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('No availability added for this day.'),
          ),
      ],
    );
  }

  
  Widget preferencesStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UniPageGuide.target(
          _spotlightContext,
          UniGuide.smartPlan,
          'weekly',
          _weeklyTargetCard(),
          stage: 3,
        ),

        const Text(
          'Study Preferences',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose your preferred study duration and break time.',
          style: TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 22),

        const Text(
          'Preferred session duration',
          style: TextStyle(fontWeight: FontWeight.w500),
        ),
        UniPageGuide.target(
          _spotlightContext,
          UniGuide.smartPlan,
          'duration',
          DropdownButton<int>(
            key: _durationGuideKey,
            isExpanded: true,
            value: duration,
            items: [
              for (final minutes in [30, 60, 90, 120])
                DropdownMenuItem(
                  value: minutes,
                  child: Text('$minutes minutes'),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() => duration = value);
              }
            },
          ),
          stage: 3,
        ),

        const SizedBox(height: 18),
        const Text(
          'Break between study sessions',
          style: TextStyle(fontWeight: FontWeight.w500),
        ),
        UniPageGuide.target(
          _spotlightContext,
          UniGuide.smartPlan,
          'break',
          DropdownButton<int>(
            key: _breakGuideKey,
            isExpanded: true,
            value: rest,
            items: const [
              DropdownMenuItem(value: 15, child: Text('15 minutes')),
              DropdownMenuItem(value: 30, child: Text('30 minutes')),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() => rest = value);
              }
            },
          ),
          stage: 3,
        ),

        const SizedBox(height: 18),

        const Divider(),
        const SizedBox(height: 12),

        Row(
          children: [
            const Expanded(
              child: Text(
                'Academic Assessment',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            UniPageGuide.target(
              _spotlightContext,
              UniGuide.smartPlan,
              'insights',
              TextButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          StudyInsightsPage(summaries: widget.summaries),
                    ),
                  );
                },
                icon: const Icon(Icons.auto_awesome, size: 17),
                label: const Text('View Insights'),
              ),
              stage: 3,
            ),
          ],
        ),

        const SizedBox(height: 6),

        for (final item in widget.summaries)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F6FC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE1E6F0)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item['name']}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${studyTimeLabel(item['hours'])} / week',
                        style: const TextStyle(
                          color: Color(0xFF3157C7),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${item['risk']}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: insightRiskColor(item['risk']),
                  ),
                ),
              ],
            ),
          ),

        const SizedBox(height: 8),
        const Text(
          'Initial plans use credit hours and available academic information. '
          'Risk-based recommendations become available when results are recorded.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    );
  }

  String? _availabilityProblem() {
    if (!_occupiedReady) {
      return 'Please wait until existing sessions are checked.';
    }

    final today = DateUtils.dateOnly(DateTime.now());
    final end = DateUtils.dateOnly(
      _planningWeekStart.add(const Duration(days: 6)),
    );

    if (end.isBefore(today)) {
      return 'This week is in the past. Choose the current or a future week.';
    }

    var selected = 0;

    for (int day = 1; day <= 7; day++) {
      final date = DateUtils.dateOnly(
        _planningWeekStart.add(Duration(days: day - 1)),
      );

      final daySlots = slots[day] ?? [];
      selected += daySlots.length;

      if (date.isBefore(today) && daySlots.isNotEmpty) {
        return '${days[day - 1]} is already in the past. '
            'Remove the past time slots. You can plan from today onwards.';
      }
    }

    for (int day = 1; day <= 7; day++) {
      final daySlots = slots[day] ?? [];
      if (daySlots.isEmpty) continue;
      if (daySlots.any((slot) => _overlapsOccupied(day, slot[0], slot[1]))) {
        return '${days[day - 1]} contains a conflicting saved session. Adjust that time slot.';
      }

      if (_isPastDay(day) ||
          daySlots.any((slot) => slot[0] < _earliestStart(day))) {
        return 'One or more selected study times have passed.';
      }
    }

    if (selected == 0) {
      return 'Add at least one study time slot.';
    }

    return null;
  }

  String? _availabilityError;

  void _nextWithValidation() {
    final problem = _availabilityProblem();

    if (problem != null) {
      setState(() {
        step = 0;
        _availabilityError = problem;
      });
      return;
    }

    setState(() {
      _availabilityError = null;
      step = 1;
    });
    _scheduleTutorial();
  }

  int get _availableMinutes {
    if (!_occupiedReady) return 0;
    var total = 0;
    for (int day = 1; day <= 7; day++) {
      final items = slots[day]!;
      for (int i = 0; i < items.length; i++) {
        final slot = items[i];
        if (canUse(day, i, slot[0], slot[1])) total += slot[1] - slot[0];
      }
    }
    return total;
  }

  void finish() {
    final route = ModalRoute.of(context);
    if (_submittingPreview || route == null || !route.isCurrent) {
      return;
    }
    final problem = _availabilityProblem();
    if (problem != null) {
      setState(() {
        step = 0;
        _availabilityError = problem;
      });
      return;
    }

    final result = <Map<String, dynamic>>[];

    for (int day = 1; day <= 7; day++) {
      final date = _planningWeekStart.add(Duration(days: day - 1));
      final dateText =
          '${date.year}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';

      for (final slot in slots[day]!) {
        result.add({
          'start': '${dateText}T${clock(slot[0])}:00',
          'end': '${dateText}T${clock(slot[1])}:00',
        });
      }
    }

    if (result.isEmpty) {
      AppPopup.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one available study slot.')),
      );
      return;
    }

    _submittingPreview = true;
    final navigator = Navigator.of(context);
    if (route.willHandlePopInternally) {
      navigator.pop();
      if (!route.isCurrent || route.willHandlePopInternally) {
        _submittingPreview = false;
        return;
      }
    }
    navigator.pop(
      SmartPlanOptions(
        weekStart: _planningWeekStart,
        freeSlots: result,
        durationMinutes: duration,
        breakMinutes: rest,
        capacityHours: null,
        selectedCourseIds: Set<int>.from(_selectedCourseIds),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_draftReady) {
      return Scaffold(
        body: UniReportPageBody(
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Generate Study Plan',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(fontSize: 20),
            ),
          ),
          allowBack: true,
          controls: [],
          child: const UniReportSkeleton(),
        ),
      );
    }

    return Scaffold(
      body: UniReportPageBody(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'Generate Study Plan',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: 20),
          ),
        ),
        allowBack: true,
        headerActions: [
          IconButton(
            tooltip: 'Study plan guide',
            onPressed: () {
              unawaited(_maybeShowTutorial(force: true));
            },
            icon: Icon(
              Icons.help_outline_rounded,
              size: 22,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: UniPageGuide.target(
                  _spotlightContext,
                  UniGuide.smartPlan,
                  'progress$_displayStep',
                  Row(
                    children: [
                      Text(
                        'Step $_displayStep of 3',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: LinearProgressIndicator(
                          value: _displayStep / 3,
                          color: blue,
                        ),
                      ),
                    ],
                  ),
                  stage: _displayStep,
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    if (_choosingCourses)
                      courseSelectionStep()
                    else if (step == 0)
                      availabilityStep()
                    else
                      preferencesStep(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        if (_choosingCourses) {
                          Navigator.pop(context);
                          return;
                        }

                        setState(() {
                          if (step == 1) {
                            step = 0;
                          } else {
                            _choosingCourses = true;
                          }
                        });
                      },

                      child: Text(_choosingCourses ? 'Cancel' : 'Back'),
                    ),

                    const Spacer(),

                    UniPageGuide.target(
                      _spotlightContext,
                      UniGuide.smartPlan,
                      'next$_displayStep',
                      FilledButton.icon(
                        key: _nextGuideKey,

                        onPressed: _choosingCourses
                            ? (_selectedCourseIds.isEmpty
                                  ? null
                                  : () {
                                      setState(() {
                                        _choosingCourses = false;
                                        step = 0;
                                      });

                                      _scheduleTutorial();
                                    })
                            : step == 0
                            ? _nextWithValidation
                            : finish,

                        icon: Icon(
                          !_choosingCourses && step == 1
                              ? Icons.auto_awesome
                              : Icons.arrow_forward,
                        ),

                        label: Text(
                          _choosingCourses
                              ? 'Next (${_selectedCourseIds.length})'
                              : step == 0
                              ? 'Next'
                              : 'Generate Preview',
                        ),
                      ),
                      stage: _displayStep,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    UniPageGuide.dispose(context);
    super.dispose();
  }
}
