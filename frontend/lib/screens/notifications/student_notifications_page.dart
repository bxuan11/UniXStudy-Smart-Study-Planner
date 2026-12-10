import 'dart:async';

import '../../services/notification_history_service.dart';


import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import '../planner/study_planner_page.dart';
import '../academic/academic_dashboard_page.dart';
import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/academic_risk_alert_service.dart';
import '../../services/auth_service.dart';
import '../../services/study_timetable_service.dart';
import '../../services/enrollment_service.dart';
import '../../services/student_notification_service.dart';

class StudentNotificationsPage extends StatefulWidget {
  const StudentNotificationsPage({super.key});

  @override
  State<StudentNotificationsPage> createState() =>
      _StudentNotificationsPageState();
}

class _StudentNotificationsPageState extends State<StudentNotificationsPage> {
  late Future<List<Map<String, dynamic>>> _future;
  bool _unreadOnly = false;
  bool _busy = false;
  Timer? _historyTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _historyTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_busy && ModalRoute.of(context)?.isCurrent == true) {
        setState(_refresh);
      }
    });
  }

  @override
  void dispose() {
    _historyTimer?.cancel();
    super.dispose();
  }

  void _refresh() {
    _future = StudentNotificationService.getNotifications();
  }

  Future<void> _reload() async {
    setState(_refresh);
    await _future;
  }

  Future<void> _markRead(Map<String, dynamic> notification) async {
    if (_busy || notification['ReadStatus'] == true) return;
    final id = notification['NotificationID'];
    final localId = notification['LocalHistoryID'];
    if (id is! int && localId is! String) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (localId is String) {
        await NotificationHistoryService.markRead(localId);
      } else if (id is int) {
        await StudentNotificationService.markRead(id);
      }
      if (mounted) {
        setState(() => notification['ReadStatus'] = true);
      }
    } catch (e) {
      _showError('Unable to mark notification as read.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markAllRead() async {
    if (_busy) return;
    setState(() => _busy = true);

    try {
      await StudentNotificationService.markAllRead();
      if (mounted) setState(_refresh);
    } catch (e) {
      _showError('Unable to update notifications.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    AppPopup.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _eventTitle(String type, String message) {
    if (type == 'RiskAlert') return 'High Risk Alert';
    final value = message.toLowerCase();

    if (value.contains('study time recovered') ||
        value.contains('has been rescheduled')) {
      return 'Study Session Rescheduled';
    }

    if (value.contains('48-hour') &&
        value.contains('ended') &&
        value.contains('rescheduled')) {
      return 'Automatically Rescheduled';
    }

    if (value.contains('unfinished study time')) {
      return 'Missed Study Session';
    }

    if (value.contains('no confirmed free slot') ||
        value.contains('no suitable slot')) {
      return 'Study Recovery Needs Attention';
    }

    return _titleFor(type);
  }

  Future<void> _openNoticeDetails(Map<String, dynamic> notification) async {
    if (notification['LocalHistoryID'] is String) {
      await _openLocalHistory(notification);
      return;
    }
    if (notification['Type']?.toString() == 'RiskAlert') {
      await _markRead(notification);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const AcademicDashboardPage(riskOnly: true),
        ),
      );
      if (mounted) await _reload();
      return;
    }
    final message = notification['Message']?.toString() ?? '';
    final type = notification['Type']?.toString() ?? '';
    
    if (type.toLowerCase().contains('exam') ||
        type.toLowerCase().contains('assessment')) {
      await _markRead(notification);
      if (!mounted) {
        return;
      }
      await Navigator.of(context).pushNamed('/exam-score-entry');
      return;
    }
    
    final title =
        notification['Title']?.toString() ?? _eventTitle(type, message);
    final recoveryId = notification['RecoverySessionID'];
    Map<String, dynamic>? original;
    Map<String, dynamic>? replacement;
    String name = '';
    String? lookupError;
    if (recoveryId != null) {
      try {
        final response = await EnrollmentService.request(
          'GET',
          '/study-recovery/sessions/$recoveryId/replacement',
        );
        if (response['OriginalSession'] is Map) {
          original = Map<String, dynamic>.from(
            response['OriginalSession'] as Map,
          );
        }
        if (response['NewSession'] is Map) {
          replacement = Map<String, dynamic>.from(
            response['NewSession'] as Map,
          );
        }
        name = response['CourseName']?.toString().trim() ?? '';
        if (name.isEmpty || name == 'Course unavailable') {
          final courses = await StudyTimetableService.myPlanningCourses();
          for (final course in courses) {
            if (course['StudentCourseID'].toString() !=
                original?['StudentCourseID'].toString()) {
              continue;
            }
            final nested = course['Course'];
            name =
                (nested is Map ? nested['CourseName']?.toString() : null) ??
                course['CourseName']?.toString() ??
                '';
            break;
          }
        }
      } catch (e) {
        debugPrint('Recovery details: $e');
        lookupError =
            'Could not load the linked session. Refresh and try again.';
      }
    }
    if (!mounted) return;
    final old = original;
    final next = replacement;
    if (name.isEmpty && recoveryId != null) name = 'Course unavailable';
    String timeText(dynamic raw) {
      final parts = raw.toString().split(':');
      if (parts.length < 2) return raw.toString();
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour == null ||
          minute == null ||
          hour < 0 ||
          hour > 23 ||
          minute < 0 ||
          minute > 59) {
        return raw.toString();
      }
      return TimeOfDay(hour: hour, minute: minute).format(context);
    }

    String slotText(Map<String, dynamic> row) {
      final day = DateTime.tryParse(row['ScheduledDate'].toString());
      final dateLabel = day == null
          ? row['ScheduledDate'].toString()
          : MaterialLocalizations.of(context).formatFullDate(day);
      return '$dateLabel\n${timeText(row['StartTime'])} – ${timeText(row['EndTime'])}';
    }

    int duration(Map<String, dynamic> row) {
      int minutes(dynamic raw) {
        final p = raw.toString().split(':');
        return p.length < 2
            ? 0
            : (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
      }

      return minutes(row['EndTime']) - minutes(row['StartTime']);
    }

    final targetId = int.tryParse((next ?? old)?['SessionID'].toString() ?? '');
    final targetDate = DateTime.tryParse(
      (next ?? old)?['ScheduledDate'].toString() ?? '',
    );
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        final dark = Theme.of(ctx).brightness == Brightness.dark;
        final orange = dark ? Colors.amber.shade300 : Colors.orange.shade800;
        final green = dark ? Colors.green.shade300 : Colors.green.shade700;
        Widget slotCard(String label, Map<String, dynamic> row, Color color) =>
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withAlpha(20),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(slotText(row), style: const TextStyle(height: 1.45)),
                ],
              ),
            );
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  'Notification Details',
                  style: TextStyle(fontSize: 20),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(ctx, false),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        next != null
                            ? Icons.event_available
                            : Icons.notifications_outlined,
                        color: next != null ? green : colors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            title,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: next != null ? green : colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (name.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    _timeFor(notification['ScheduledTime']),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (old != null)
                    slotCard('Original Session', old, colors.error),
                  if (next != null) ...[
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Center(
                        child: Icon(
                          Icons.arrow_downward,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    slotCard('Rescheduled Session', next, orange),
                    const SizedBox(height: 8),
                    Text('Recovered duration: ${duration(next)} minutes'),
                  ],
                  const SizedBox(height: 8),
                  Text(message),
                  if (lookupError != null) ...[
                    const SizedBox(height: 8),
                    Text(lookupError, style: TextStyle(color: colors.error)),
                  ],
                  if (targetId != null && targetDate != null) ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('View Session Details'),
                            SizedBox(width: 10),
                            Icon(Icons.arrow_forward_rounded, size: 19),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    await _markRead(notification);
    if (!mounted || open != true || targetId == null || targetDate == null) {
      return;
    }
    debugPrint(
      '[UX_BUGFIX_20261128_V4] Notification opens $targetId on $targetDate',
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudyPlannerPage(
          initialSessionId: targetId,
          initialSessionDate: targetDate,
        ),
      ),
    );
  }

  Future<void> _openLocalHistory(Map<String, dynamic> row) async {
    await _markRead(row);
    if (!mounted) {
      return;
    }
    final payload = row['Payload']?.toString() ?? '';
    final exam =
        payload.startsWith('exam-day:') || payload.startsWith('reminder:');
    final session = payload.startsWith('session:');
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(row['Title']?.toString() ?? 'Notification'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(row['Message']?.toString() ?? ''),
              const SizedBox(height: 12),
              Text(_timeFor(row['ScheduledTime'])),
              if (row['LocalScheduled'] == true) ...[
                const SizedBox(height: 8),
                const Text(
                  'Scheduled reminder. Phone delivery is not verified.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Done'),
          ),
          if (exam || session)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                exam ? 'Open Exam & Reminders' : 'Open Study Planner',
              ),
            ),
        ],
      ),
    );
    if (!mounted || open != true) {
      return;
    }
    if (exam) {
      await Navigator.of(
        context,
      ).pushNamed('/exam-score-entry', arguments: payload);
    } else if (session) {
      await Navigator.of(context).pushNamed('/timetable');
    }
  }

  IconData _iconFor(String type) {
    final value = type.toLowerCase();
    if (value.contains('risk')) return Icons.warning_amber_rounded;
    if (value.contains('exam') || value.contains('assessment')) {
      return Icons.event_note_rounded;
    }
    if (value.contains('study') || value.contains('session')) {
      return Icons.alarm_rounded;
    }
    return Icons.notifications_none_rounded;
  }

  Color _colorFor(String type) {
    final value = type.toLowerCase();
    if (value.contains('risk')) return const Color(0xFFE26974);
    if (value.contains('exam') || value.contains('assessment')) {
      return const Color(0xFFD78A51);
    }
    return const Color(0xFF756AC6);
  }

  String _titleFor(String type) {
    final value = type.toLowerCase();
    if (value.contains('risk')) return 'Academic Risk Alert';
    if (value.contains('exam')) return 'Exam Reminder';
    if (value.contains('assessment')) return 'Assessment Reminder';
    if (value.contains('study') || value.contains('session')) {
      return 'Study Reminder';
    }
    return type.trim().isEmpty ? 'Notification' : type;
  }

  String _timeFor(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final local = date.toLocal();

    String two(int n) => n.toString().padLeft(2, '0');

    return '${local.day}/${local.month}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final primary = dark ? const Color(0xFFAAA0EF) : const Color(0xFF6259B8);

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF151626) : const Color(0xFFF9F8FE),
      body: UniReportPageBody(
        title: const Text(
          'Notifications',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        allowBack: true,
        controls: [],
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done &&
                !snapshot.hasData) {
              return const UniReportSkeleton();
            }

            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unable to load notifications.'),
                    const SizedBox(height: 12),
                    SessionLoginAction(
                      error: snapshot.error,
                      fallback: FilledButton(
                        onPressed: () => setState(_refresh),
                        child: const Text('Retry'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () async {
                        await AcademicRiskAlertService.clear();
                        await AuthService.logout();
                        if (!context.mounted) return;
                        Navigator.of(
                          context,
                        ).pushNamedAndRemoveUntil('/login', (route) => false);
                      },
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: const Text('Back to Login'),
                    ),
                  ],
                ),
              );
            }

            final all = snapshot.data ?? [];
            final unreadCount = all
                .where((n) => n['ReadStatus'] != true)
                .length;
            final visible = _unreadOnly
                ? all.where((n) => n['ReadStatus'] != true).toList()
                : all;

            return UniPullRefresh(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                children: [
                  Row(
                    children: [
                      _filterChip('All', !_unreadOnly, () {
                        setState(() => _unreadOnly = false);
                      }, primary),
                      const SizedBox(width: 8),
                      _filterChip(
                        'Unread ($unreadCount)',
                        _unreadOnly,
                        () => setState(() => _unreadOnly = true),
                        primary,
                      ),
                      const Spacer(),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (unreadCount > 0)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _busy ? null : _markAllRead,
                        icon: const Icon(Icons.done_all_rounded, size: 18),
                        label: const Text('Mark all as read'),
                      ),
                    ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 95),
                      child: Column(
                        children: [
                          Icon(
                            Icons.notifications_none_rounded,
                            size: 64,
                            color: primary.withValues(alpha: 0.55),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _unreadOnly
                                ? 'All caught up!'
                                : 'No notifications yet',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _unreadOnly
                                ? 'You have no unread notifications.'
                                : 'Your saved notifications will appear here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  for (final notification in visible)
                    _notificationCard(notification, dark),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _filterChip(
    String label,
    bool selected,
    VoidCallback onTap,
    Color primary,
  ) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: primary.withValues(alpha: 0.16),
      labelStyle: TextStyle(
        color: selected ? primary : null,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }

  Widget _notificationCard(Map<String, dynamic> notification, bool dark) {
    final type = notification['Type']?.toString() ?? '';
    final message = notification['Message']?.toString() ?? '';
    final unread = notification['ReadStatus'] != true;
    final accent = _colorFor(type);

    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Material(
        color: dark
            ? (unread ? const Color(0xFF302D48) : const Color(0xFF252638))
            : (unread ? const Color(0xFFF0EDFD) : Colors.white),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openNoticeDetails(notification),
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: unread
                    ? accent.withValues(alpha: 0.25)
                    : Theme.of(context).dividerColor.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(_iconFor(type), color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              notification['Title']?.toString() ??
                                  _eventTitle(type, message),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (unread)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF756AC6),
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        message,
                        style: const TextStyle(fontSize: 13, height: 1.45),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _timeFor(notification['ScheduledTime']),
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (notification['LocalScheduled'] == true)
                        Text(
                          'Scheduled reminder',
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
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

Future<void> showEnhancedNoticeDetails(
  BuildContext context,
  String title,
  String message,
) async {
  final colors = Theme.of(context).colorScheme;

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Notification Details')),
          IconButton(
            onPressed: () => Navigator.pop(ctx),
            icon: const Icon(Icons.close),
          ),
        ],
      ),

      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Icon(
                Icons.notifications_active_outlined,
                color: colors.primary,
                size: 42,
              ),
            ),

            const SizedBox(height: 16),

            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),

            const SizedBox(height: 12),

            Text(message),

            const SizedBox(height: 16),

            const Text(
              'Open your timetable to review '
              'the current study schedule.',
            ),
          ],
        ),
      ),

      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
