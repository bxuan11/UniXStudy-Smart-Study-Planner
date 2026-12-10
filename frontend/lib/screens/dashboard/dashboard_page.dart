import '../../services/notification_history_service.dart';
import '../../services/study_reminder_service.dart';
import '../../services/local_notification_service.dart';
import '../../services/exam_day_notifications.dart';
import '../../services/fast_api_cache.dart';



import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import 'dashboard_skeleton_page.dart';
import '../notifications/student_notifications_page.dart';
import '../../services/student_notification_service.dart';
import '../../services/academic_risk_alert_service.dart';
import 'dart:async';
import '../profile/uni_profile_page.dart';
import '../planner/study_planner_page.dart';
import 'package:flutter/material.dart';
import '../../theme/unixstudy_ui.dart';
import '../../services/study_timetable_service.dart';
import '../../services/auth_service.dart';
import '../../services/academic_service.dart';
import 'package:frontend/screens/academic/academic_dashboard_page.dart';
import 'package:frontend/screens/academic/gpa_what_if_page.dart';
import 'package:frontend/screens/planner/study_progress_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage>
    with WidgetsBindingObserver {
  
  final ValueNotifier<int?> _notificationBadge = ValueNotifier<int?>(null);
  int _notificationBadgeRevision = 0;
  
  int _badgeCloudCount = 0;
  int _badgeLocalCount = 0;
  int _badgeLocalRevision = 0;
  Timer? _badgeLocalTimer;

  void _publishCombinedBadge() {
    if (!mounted || _academicRiskClosing) {
      return;
    }
    final total = _badgeCloudCount + _badgeLocalCount;
    if (_notificationBadge.value != total) {
      debugPrint(
        '[UX BADGE] cloud=$_badgeCloudCount local=$_badgeLocalCount total=$total',
      );
    }
    _notificationBadge.value = total;
  }

  void _onLocalBadgeChanged() {
    unawaited(_refreshLocalBadge());
  }

  Future<void> _refreshLocalBadge() async {
    if (!mounted || _academicRiskClosing) {
      return;
    }
    final revision = ++_badgeLocalRevision;
    try {
      final count = await NotificationHistoryService.unreadCount();
      if (!mounted || _academicRiskClosing || revision != _badgeLocalRevision) {
        return;
      }
      _badgeLocalCount = count;
      _publishCombinedBadge();
    } catch (error) {
      debugPrint('[UX BADGE] Local refresh failed: $error');
    }
  }

  void _onNotificationReadChanged() {
    _onLocalBadgeChanged();
    unawaited(_refreshNotificationBadge());
  }

  Future<void> _refreshNotificationBadge() async {
    if (!mounted || _academicRiskClosing) {
      return;
    }
    final revision = ++_notificationBadgeRevision;
    final localRevision = _badgeLocalRevision;
    try {
      // same records and same read predicate as inbox.
      final rows = await StudentNotificationService.getNotifications(
        syncRisk: false,
      );
      if (!mounted ||
          _academicRiskClosing ||
          revision != _notificationBadgeRevision) {
        return;
      }
      final unread = rows.where((row) => row['ReadStatus'] != true);
      _badgeCloudCount = unread
          .where((row) => row['LocalHistoryID'] == null)
          .length;
      // A local refresh may have started since the request; never overwrite it.
      if (localRevision == _badgeLocalRevision) {
        _badgeLocalCount = unread
            .where((row) => row['LocalHistoryID'] != null)
            .length;
      }
      _publishCombinedBadge();
    } catch (error) {
      debugPrint('[UX BADGE] Inbox refresh failed: $error');
      // A cloud failure must not hide independently verified local unread items.
      _onLocalBadgeChanged();
    }
  }

  int _selectedTab = 0;
  
  bool _showAllTodaySessions = false;
  Timer? _academicRiskTimer;
  Map<String, dynamic>? _academicRiskAlert;
  String? _academicRiskFingerprint;
  bool _academicRiskClosing = false;

  Future<void> _refreshAcademicRiskAlert() async {
    if (_academicRiskClosing || !mounted) return;
    final data = await AcademicRiskAlertService.sync();
    if (!mounted || _academicRiskClosing) {
      return;
    }
    _onNotificationReadChanged();
    if (data == null) {
      return;
    }
    final fingerprint =
        '${data['Enabled']}|${data['Courses']}|${data['Notification']}';
    if (fingerprint == _academicRiskFingerprint) return;
    setState(() {
      _academicRiskFingerprint = fingerprint;
      _academicRiskAlert = data;
    });
  }

  
  bool _templateSyncRunning = false;
  Future<void> _syncTemplateNotifications() async {
    if (_templateSyncRunning || _academicRiskClosing) {
      return;
    }
    _templateSyncRunning = true;
    try {
      await StudyReminderService.syncAll();
    } catch (error) {
      debugPrint('Notification template sync: $error');
    } finally {
      _templateSyncRunning = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onNotificationReadChanged();
      unawaited(ExamDayNotifications.sync());
      unawaited(_syncTemplateNotifications());
      unawaited(_refreshAcademicRiskAlert());
    }
  }

  @override
  void dispose() {
    StudentNotificationService.readRevision.removeListener(
      _onNotificationReadChanged,
    );
    NotificationHistoryService.badgeRevision.removeListener(
      _onLocalBadgeChanged,
    );
    _badgeLocalTimer?.cancel();
    _badgeLocalRevision++;
    _notificationBadgeRevision++;
    _notificationBadge.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _academicRiskTimer?.cancel();
    super.dispose();
  }

  
  Widget _academicRiskBanner() {
    final raw = _academicRiskAlert?['Courses'];
    if (raw is! List || raw.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    final accent = uniStatusColor('High');
    final names = raw
        .whereType<Map>()
        .map((r) => r['CourseName'].toString())
        .join('\n');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const AcademicDashboardPage(riskOnly: true),
            ),
          );
          if (mounted) {
            await _refreshAcademicRiskAlert();
          }
        },
        child: UniCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'High Risk Alert',
                      style: TextStyle(
                        color: accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      names,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Review your study recommendations.',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.primary,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  late Future<Map<String, dynamic>> _profileFuture;
  late Future<Map<String, dynamic>> _extrasFuture;
  Map<String, dynamic> _catalogueNames = {};
  int _profileLoadId = 0;

  @override
  void initState() {
    super.initState();
    StudentNotificationService.readRevision.addListener(
      _onNotificationReadChanged,
    );
    NotificationHistoryService.badgeRevision.addListener(_onLocalBadgeChanged);
    _onLocalBadgeChanged();
    // Scheduled reminders become due even when no new event is written.
    // Poll local storage only; do not add Supabase polling or risk requests.
    _badgeLocalTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _onLocalBadgeChanged();
      }
    });

    // process cold-start notification after login.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(LocalNotificationService.openLaunchNotification());
      }
    });
    
    unawaited(ExamDayNotifications.sync());
    unawaited(_syncTemplateNotifications());
    WidgetsBinding.instance.addObserver(this);
    _reloadProfile();
    unawaited(_refreshAcademicRiskAlert());
    _academicRiskTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refreshAcademicRiskAlert());
        unawaited(_syncTemplateNotifications());
        unawaited(ExamDayNotifications.sync());
      }
    });
  }

  
  Future<Map<String, dynamic>> _smoothProfileLoad(int loadId) async {
    final watch = Stopwatch()..start();

    Future<void> finishLoading() async {
      final elapsed = watch.elapsedMilliseconds;
      if (elapsed > 300 && elapsed < 800) {
        await Future<void>.delayed(Duration(milliseconds: 800 - elapsed));
      }
    }

    try {
      final result = await _loadCombinedProfile(loadId);
      await finishLoading();
      return result;
    } catch (_) {
      await finishLoading();
      rethrow;
    } finally {
      watch.stop();
    }
  }

  void _reloadProfile() {
    _onNotificationReadChanged();
    _extrasFuture = _loadDashboardExtras();
    _profileLoadId++;
    _catalogueNames = {};
    setState(() {
      _profileFuture = _smoothProfileLoad(_profileLoadId);
    });
  }

  // Load the essential profile in parallel. Catalogue names are optional
  // presentation data and must not block the whole Dashboard.
  Future<Map<String, dynamic>> _loadCombinedProfile(int loadId) async {
    final results = await Future.wait<dynamic>([
      AuthService.getStudentProfile(),
      AcademicService.getProfile(),
    ]).timeout(const Duration(seconds: 20));

    final student = Map<String, dynamic>.from(results[0] as Map);
    final academic = results[1] == null
        ? null
        : Map<String, dynamic>.from(results[1] as Map);

    if (academic != null) {
      final programmeId = academic['ProgrammeID'];
      if (programmeId == null) {
        _catalogueNames = {
          'universityName': academic['CustomUniversity']?.toString(),
          'qualification': academic['CustomQualification']?.toString(),
          'programmeName': academic['CustomProgramme']?.toString(),
        };
      } else {
        // Catalogue lookup is intentionally non-blocking.
        unawaited(_loadCatalogueNames(programmeId, loadId));
      }
    }

    return {
      'student': student,
      'academic': academic,
      'universityName': academic?['CustomUniversity']?.toString(),
      'qualification': academic?['CustomQualification']?.toString(),
      'programmeName': academic?['CustomProgramme']?.toString(),
    };
  }

  Future<void> _loadCatalogueNames(dynamic programmeId, int loadId) async {
    try {
      final universities = await AcademicService.universities().timeout(
        const Duration(seconds: 12),
      );
      for (final university in universities) {
        if (!mounted || loadId != _profileLoadId) return;
        final universityId = university['UniversityID'];
        if (universityId is! int) continue;

        final programmes = await AcademicService.programmes(
          universityId,
        ).timeout(const Duration(seconds: 12));
        for (final programme in programmes) {
          if (programme['ProgrammeID'].toString() == programmeId.toString()) {
            if (!mounted || loadId != _profileLoadId) return;
            setState(() {
              _catalogueNames = {
                'universityName': university['UniversityName']?.toString(),
                'qualification': programme['Qualification']?.toString(),
                'programmeName': programme['ProgrammeName']?.toString(),
              };
            });
            return;
          }
        }
      }
    } catch (error) {
      // Optional display names can fail without hiding the student dashboard.
      debugPrint('Dashboard catalogue lookup unavailable: $error');
    }
  }

  Future<void> _openPage(String route) async {
    await Navigator.pushNamed(context, route);

    if (!mounted) return;

    // The dashboard remains mounted; keep its existing profile when returning.
    // Academic setup may change the profile, so refresh only for that route.
    if (route == '/academic-setup') _reloadProfile();
    if (route == '/timetable') {
      FastApiCache.clear();
      setState(() => _extrasFuture = _loadDashboardExtras());
    }
  }

  Future<void> _logout() async {
    _academicRiskClosing = true;
    _badgeLocalTimer?.cancel();
    _badgeLocalRevision++;
    _academicRiskTimer?.cancel();
    await AcademicRiskAlertService.clear();
    await AuthService.logout();

    if (!mounted) return;

    Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
  }

  Future<void> _openGpaCalculator() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const GpaWhatIfPage()),
    );

    // No profile change: do not re-request it.
  }

  Future<void> _openStudyProgress() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const StudyProgressPage()),
    );

    // No profile change: do not re-request it.
  }

  
  // Live data only. Missing information is not invented.

  String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  DateTime get _monday {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.subtract(Duration(days: today.weekday - 1));
  }

  Future<Map<String, dynamic>> _loadDashboardExtras() async {
    final result = <String, dynamic>{
      'sessions': <Map<String, dynamic>>[],
      'recommendations': <Map<String, dynamic>>[],
      'sessionsAvailable': false,
      'recommendationsAvailable': false,
    };

    try {
      final week = await StudyTimetableService.getWeek(
        _date(_monday),
      ).timeout(const Duration(seconds: 15));

      final raw = week['Sessions'];
      if (raw is List) {
        result['sessions'] = [
          for (final item in raw)
            if (item is Map) Map<String, dynamic>.from(item),
        ];
        result['sessionsAvailable'] = true;
      }
    } catch (error) {
      debugPrint('Dashboard timetable unavailable: $error');
    }

    try {
      result['recommendations'] =
          await StudyTimetableService.studyRecommendations().timeout(
            const Duration(seconds: 15),
          );
      result['recommendationsAvailable'] = true;
    } catch (error) {
      debugPrint('Dashboard recommendations unavailable: $error');
    }

    return result;
  }

  int _timeMinutes(dynamic value) {
    final parts = value?.toString().split(':') ?? [];
    if (parts.length < 2) return 0;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return h * 60 + m;
  }

  String _timeText(dynamic value) {
    final minutes = _timeMinutes(value);
    final h = minutes ~/ 60;
    final m = minutes % 60;
    final hour12 = h % 12 == 0 ? 12 : h % 12;
    return '$hour12:${m.toString().padLeft(2, '0')} '
        '${h < 12 ? 'AM' : 'PM'}';
  }

  String _hoursLabel(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  Widget _section(String title, {String? action, VoidCallback? onAction}) {
    return UniSectionHeader(
      title: title,
      actionLabel: action,
      onAction: onAction,
    );
  }

  Widget _scheduleRow(Map<String, dynamic> session) {
    final status = session['Status']?.toString() ?? 'Planned';
    final color = uniStatusColor(status);
    final course =
        session['CourseName'] ??
        session['Course']?['CourseName'] ??
        'Study Session';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _openPage('/timetable'),
        borderRadius: BorderRadius.circular(14),
        child: UniCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$course',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_timeText(session['StartTime'])} – '
                      '${_timeText(session['EndTime'])}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                status,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              const Icon(Icons.chevron_right, size: 17),
            ],
          ),
        ),
      ),
    );
  }

  
  Widget _pastelMetric({
    required IconData icon,
    required String value,
    required String label,
    required Color lightColor,
    required Color darkColor,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(20);
    return Material(
      color: dark ? darkColor : lightColor,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: accent.withValues(alpha: dark ? 0.32 : 0.12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          constraints: BoxConstraints(
            minHeight:
                108.0 +
                (MediaQuery.textScalerOf(context).scale(14) - 14)
                        .clamp(0.0, 40.0)
                        .toDouble() *
                    3,
          ),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, size: 23, color: accent),
                  Icon(Icons.arrow_outward_rounded, size: 16, color: accent),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: dark ? Colors.white : const Color(0xFF24253E),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: dark ? Colors.white70 : const Color(0xFF6C6D86),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  
  
  Widget _quickPastelCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color lightColor,
    required Color darkColor,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: dark ? darkColor : lightColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height:
              106.0 +
              (MediaQuery.textScalerOf(context).scale(14) - 14)
                      .clamp(0.0, 40.0)
                      .toDouble() *
                  4,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, color: accent, size: 20),
                  ),
                  Icon(Icons.arrow_outward_rounded, color: accent, size: 18),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: dark ? Colors.white : const Color(0xFF29263C),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.25,
                  color: dark ? Colors.white70 : const Color(0xFF716D83),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickAccess() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _quickPastelCard(
                title: 'Academic Setup',
                subtitle: 'Your academic profile',
                icon: Icons.school_rounded,
                lightColor: const Color(0xFFEEE9FC),
                darkColor: const Color(0xFF332C4B),
                accent: const Color(0xFF715BBB),
                onTap: () => _openPage('/academic-setup'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickPastelCard(
                title: 'My Courses',
                subtitle: 'Manage your subjects',
                icon: Icons.menu_book_rounded,
                lightColor: const Color(0xFFE6F4F0),
                darkColor: const Color(0xFF263D37),
                accent: const Color(0xFF2C977B),
                onTap: () => _openPage('/my-courses'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _quickPastelCard(
                title: 'Exam Countdown',
                subtitle: 'Reminders & scores',
                icon: Icons.edit_calendar_rounded,
                lightColor: const Color(0xFFFFF0E8),
                darkColor: const Color(0xFF46342E),
                accent: const Color(0xFFD67E4C),
                onTap: () => _openPage('/exam-score-entry'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickPastelCard(
                title: 'GPA What-if',
                subtitle: 'Explore your grades',
                icon: Icons.calculate_rounded,
                lightColor: const Color(0xFFE9EEFF),
                darkColor: const Color(0xFF2C3651),
                accent: const Color(0xFF526BC1),
                onTap: _openGpaCalculator,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const DashboardSkeletonPage();
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return Scaffold(
            body: UniReportPageBody(
              title: const Text('UniXStudy'),
              allowBack: true,
              controls: [],
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unable to load student profile.'),
                    const SizedBox(height: 12),
                    SessionLoginAction(
                      error: snapshot.error,
                      fallback: FilledButton(
                        onPressed: _reloadProfile,
                        child: const Text('Retry'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _logout,
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: const Text('Back to Login'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final data = snapshot.data!;
        final student = Map<String, dynamic>.from(data['student'] as Map);
        final academic = data['academic'] == null
            ? null
            : Map<String, dynamic>.from(data['academic'] as Map);
        final programme =
            _catalogueNames['programmeName'] ??
            data['programmeName'] ??
            student['Programme'];
        final year = academic?['YearOfStudy'];

        final name = student['FullName']?.toString().trim() ?? '';
        final firstName = name.isEmpty ? 'Student' : name;

        return FutureBuilder<Map<String, dynamic>>(
          future: _extrasFuture,
          builder: (context, extraSnapshot) {
            final extras = extraSnapshot.data ?? {};
            final sessions =
                (extras['sessions'] as List?)
                    ?.whereType<Map<String, dynamic>>()
                    .toList() ??
                <Map<String, dynamic>>[];
            final recommendations =
                (extras['recommendations'] as List?)
                    ?.whereType<Map<String, dynamic>>()
                    .toList() ??
                <Map<String, dynamic>>[];

            final completed = sessions
                .where((s) => s['Status'] == 'Completed')
                .toList();

            final studiedMinutes =
                sessions.fold<int>(
                  0,
                  (sum, session) => sum + _actualDashboardStudySeconds(session),
                ) ~/
                60;

            final completedRate = sessions.isEmpty
                ? 0.0
                : completed.length / sessions.length;

            final today = _date(DateTime.now());
            // only filter the active schedule, not history.
            final recoveredScheduleIds = sessions
                .map((row) => row['RescheduledFromID'])
                .where((value) => value != null)
                .map((value) => value.toString())
                .toSet();
            final todaySessions =
                sessions.where((s) {
                  if (s['ScheduledDate']?.toString() != today) {
                    return false;
                  }
                  return s['Status'] != 'Missed' ||
                      (s['HasRecoveryReplacement'] != true &&
                          !recoveredScheduleIds.contains(
                            s['SessionID']?.toString(),
                          ));
                }).toList()..sort(
                  (a, b) => _timeMinutes(
                    a['StartTime'],
                  ).compareTo(_timeMinutes(b['StartTime'])),
                );

            final examDays =
                recommendations
                    .map((r) => int.tryParse(r['DaysToExam']?.toString() ?? ''))
                    .whereType<int>()
                    .where((days) => days >= 0)
                    .toList()
                  ..sort();

            final risks =
                recommendations
                    .where(
                      (r) => r['RiskLevel'] != null && r['CourseName'] != null,
                    )
                    .toList()
                  ..sort((a, b) {
                    int rank(dynamic value) {
                      switch (value.toString().trim().toLowerCase()) {
                        case 'high':
                          return 3;
                        case 'medium':
                          return 2;
                        case 'low':
                          return 1;
                        default:
                          return 0;
                      }
                    }

                    final order = rank(
                      b['RiskLevel'],
                    ).compareTo(rank(a['RiskLevel']));
                    if (order != 0) return order;
                    final x =
                        double.tryParse(a['PriorityScore']?.toString() ?? '') ??
                        0;
                    final y =
                        double.tryParse(b['PriorityScore']?.toString() ?? '') ??
                        0;
                    return y.compareTo(x);
                  });

            final loadingExtras =
                extraSnapshot.connectionState != ConnectionState.done;

            final isDark = Theme.of(context).brightness == Brightness.dark;

            return Scaffold(
              backgroundColor: isDark
                  ? const Color(0xFF141526)
                  : const Color(0xFFF9F8FD),
              body: _selectedTab == 1
                  ? const StudyPlannerPage()
                  : _selectedTab == 2
                  ? _CombinedAnalysisPage(
                      onOpenRisk: () {
                        setState(() => _selectedTab = 3);
                      },
                    )
                  : _selectedTab == 3
                  ? const AcademicDashboardPage(embedded: true, riskOnly: true)
                  : _selectedTab == 4
                  ? UniProfilePage(
                      embedded: true,
                      student: student,
                      academic: academic,
                      programme: programme?.toString() ?? '',
                      onBack: () {
                        setState(() => _selectedTab = 0);
                      },
                      onLogout: _logout,
                      onRefresh: () async {
                        _reloadProfile();
                        await _profileFuture;
                        await _extrasFuture;
                      },
                      onAcademicEdit: () {
                        _openPage('/academic-setup');
                      },
                      
                      onNotifications: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const StudentNotificationsPage(),
                          ),
                        );
                        if (mounted) {
                          _onNotificationReadChanged();
                        }
                      },
                    )
                  : SafeArea(
                      child: UniPullRefresh(
                        onRefresh: () async {
                          _reloadProfile();
                          await _profileFuture;
                          await _extrasFuture;
                        },
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            
                            Column(
                              children: [
                                Container(
                                  margin: const EdgeInsets.fromLTRB(
                                    16,
                                    14,
                                    16,
                                    0,
                                  ),
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: isDark
                                          ? const [
                                              Color(0xFF292642),
                                              Color(0xFF353052),
                                              Color(0xFF28243F),
                                            ]
                                          : const [
                                              Color(0xFFEDEAFF),
                                              Color(0xFFF9F7FF),
                                              Color(0xFFFFF0F3),
                                            ],
                                    ),
                                    borderRadius: BorderRadius.circular(26),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF494568)
                                          : const Color(0xFFE5DDF8),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'YOUR STUDY SPACE',
                                              style: TextStyle(
                                                fontSize: 10,
                                                letterSpacing: 1.7,
                                                fontWeight: FontWeight.w800,
                                                color: isDark
                                                    ? const Color(0xFFBBB5F1)
                                                    : const Color(0xFF7267BD),
                                              ),
                                            ),
                                          ),

                                          
                                          ValueListenableBuilder<int?>(
                                            valueListenable: _notificationBadge,
                                            builder: (context, unread, child) {
                                              final count = unread ?? 0;
                                              return IconButton(
                                                tooltip: 'Notifications',
                                                onPressed: () async {
                                                  await Navigator.of(
                                                    context,
                                                  ).push(
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          const StudentNotificationsPage(),
                                                    ),
                                                  );
                                                  if (mounted) {
                                                    _onNotificationReadChanged();
                                                  }
                                                },
                                                icon: SizedBox(
                                                  width: 32,
                                                  height: 32,
                                                  child: Stack(
                                                    alignment: Alignment.center,
                                                    children: [
                                                      Icon(
                                                        Icons
                                                            .notifications_none_rounded,
                                                        color: isDark
                                                            ? Colors.white
                                                            : const Color(
                                                                0xFF514A87,
                                                              ),
                                                      ),
                                                      if (count > 0)
                                                        Positioned(
                                                          top: 2,
                                                          right: 2,
                                                          child: Semantics(
                                                            label:
                                                                '$count unread notifications',
                                                            child: Container(
                                                              width: 9,
                                                              height: 9,
                                                              decoration:
                                                                  const BoxDecoration(
                                                                    color: Color(
                                                                      0xFFE66B74,
                                                                    ),
                                                                    shape: BoxShape
                                                                        .circle,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  firstName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 27,
                                                    fontWeight: FontWeight.w900,
                                                    letterSpacing: -0.7,
                                                    color: isDark
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF22213D,
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  [
                                                    if (year != null)
                                                      'Year $year',
                                                    if (programme != null)
                                                      '$programme',
                                                  ].join(' · '),
                                                  maxLines: 3,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    height: 1.5,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFFD1CDE9,
                                                          )
                                                        : const Color(
                                                            0xFF696B8C,
                                                          ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          const SizedBox.shrink(),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.auto_awesome_rounded,
                                            size: 15,
                                            color: isDark
                                                ? const Color(0xFFF2D49A)
                                                : const Color(0xFFAB83B5),
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              'Small steps, big progress.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: isDark
                                                    ? const Color(0xFFE0D6F1)
                                                    : const Color(0xFF776A9E),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: _academicRiskBanner(),
                                ),
                                const SizedBox(height: 14),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _pastelMetric(
                                          icon: Icons.event_available_outlined,
                                          value: loadingExtras
                                              ? '...'
                                              : examDays.isEmpty
                                              ? '—'
                                              : '${examDays.first}d',
                                          label: 'Next Exam',
                                          onTap: () =>
                                              _openPage('/exam-score-entry'),
                                          lightColor: const Color(0xFFFFEEE8),
                                          darkColor: const Color(0xFF49332F),
                                          accent: const Color(0xFFD87D57),
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: _pastelMetric(
                                          icon: Icons.timer_outlined,
                                          value: loadingExtras
                                              ? '...'
                                              : _hoursLabel(studiedMinutes),
                                          label: 'Studied This Week',
                                          onTap: _openStudyProgress,
                                          lightColor: const Color(0xFFE6F7F1),
                                          darkColor: const Color(0xFF243E3B),
                                          accent: const Color(0xFF329B86),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            Padding(
                              padding: const EdgeInsets.all(
                                UniXStudyUI.pagePadding,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _section(
                                    'Subject Risk',
                                    action: 'Details',
                                    onAction: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const AcademicDashboardPage(
                                                riskOnly: true,
                                              ),
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 8),

                                  if (risks.isEmpty)
                                    UniCard(
                                      child: Text(
                                        loadingExtras
                                            ? 'Loading academic assessment...'
                                            : 'No academic risk assessment available.',
                                        style: TextStyle(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    )
                                  else
                                    for (final risk in risks.take(3))
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        child: UniCard(
                                          padding: const EdgeInsets.all(11),
                                          child: Row(
                                            children: [
                                              CircleAvatar(
                                                radius: 5,
                                                backgroundColor: uniStatusColor(
                                                  '${risk['RiskLevel']}',
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Text(
                                                  '${risk['CourseName']}',
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                '${risk['RiskLevel']}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: uniStatusColor(
                                                    '${risk['RiskLevel']}',
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),

                                  const SizedBox(height: 14),
                                  _section(
                                    'Weekly Progress',
                                    action: 'Details',
                                    onAction: _openStudyProgress,
                                  ),
                                  const SizedBox(height: 10),
                                  UniCard(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                sessions.isEmpty
                                                    ? 'No saved sessions this week'
                                                    : '${completed.length} of '
                                                          '${sessions.length} sessions completed',
                                              ),
                                            ),
                                            Text(
                                              sessions.isEmpty
                                                  ? '—'
                                                  : '${(completedRate * 100).round()}%',
                                              style: const TextStyle(
                                                color: UniXStudyUI.primary,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 12),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: completedRate,
                                            minHeight: 8,
                                            backgroundColor: const Color(
                                              0xFFE7ECF7,
                                            ),
                                            color: UniXStudyUI.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          'Completed study sessions this week',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 14),

                                  _section(
                                    "Today's Schedule",
                                    action: 'View All',
                                    onAction: () => _openPage('/timetable'),
                                  ),
                                  const SizedBox(height: 10),

                                  if (todaySessions.isEmpty)
                                    UniCard(
                                      child: Text(
                                        loadingExtras
                                            ? 'Loading study sessions...'
                                            : 'No saved study sessions for today.',
                                        style: TextStyle(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    )
                                  else
                                    for (final session in todaySessions.take(
                                      _showAllTodaySessions
                                          ? todaySessions.length
                                          : 3,
                                    ))
                                      _scheduleRow(session),
                                  if (todaySessions.length > 3)
                                    Center(
                                      child: TextButton.icon(
                                        onPressed: () => setState(() {
                                          _showAllTodaySessions =
                                              !_showAllTodaySessions;
                                        }),
                                        icon: Icon(
                                          _showAllTodaySessions
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons
                                                    .keyboard_arrow_down_rounded,
                                          size: 21,
                                        ),
                                        label: Text(
                                          _showAllTodaySessions
                                              ? 'Show less'
                                              : 'Show ${todaySessions.length - 3} more',
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 8,
                                          ),
                                        ),
                                      ),
                                    ),

                                  const SizedBox(height: 14),

                                  _section('Quick Access'),
                                  const SizedBox(height: 9),
                                  _quickAccess(),
                                  const SizedBox(height: 18),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

              bottomNavigationBar: NavigationBar(
                
                
                selectedIndex: const [0, 2, 1, 3, 4][_selectedTab],
                height: 72,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (index) {
                  final nextTab = const [0, 2, 1, 3, 4][index];
                  final returningHome = nextTab == 0 && _selectedTab != 0;
                  setState(() {
                    _selectedTab = nextTab;
                    if (returningHome) {
                      FastApiCache.clear();
                      _extrasFuture = _loadDashboardExtras();
                    }
                  });
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.bar_chart_outlined),
                    label: 'Analysis',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.calendar_month_outlined),
                    label: 'Planner',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.shield_outlined),
                    label: 'Risk',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    label: 'Profile',
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

int _actualDashboardStudySeconds(Map session) {
  int minutesOf(dynamic value) {
    final parts = value.toString().split(':');
    if (parts.length < 2) return 0;

    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  final plannedSeconds =
      ((minutesOf(session['EndTime']) - minutesOf(session['StartTime'])) * 60)
          .clamp(0, 86400)
          .toInt();

  final stored = int.tryParse(session['StudiedSeconds']?.toString() ?? '');

  if (stored != null) {
    return stored.clamp(0, plannedSeconds).toInt();
  }

  // Historical completed sessions before progress persistence.
  if (session['Status'] == 'Completed') {
    return plannedSeconds;
  }

  return 0;
}



class _CombinedAnalysisPage extends StatefulWidget {
  const _CombinedAnalysisPage({required this.onOpenRisk});

  
  final VoidCallback onOpenRisk;

  @override
  State<_CombinedAnalysisPage> createState() => _CombinedAnalysisPageState();
}


class _CombinedAnalysisPageState extends State<_CombinedAnalysisPage> {
  int _section = 0;

  Widget _tab(int index, String label, IconData icon) {
    final theme = Theme.of(context);
    final active = _section == index;
    final dark = theme.brightness == Brightness.dark;
    final selectedColor = dark
        ? const Color(0xFF526FB4)
        : const Color(0xFF4863A9);
    final inkColor = active
        ? Colors.white
        : (dark ? theme.colorScheme.onSurface : const Color(0xFF405C96));
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          height: 46,
          decoration: BoxDecoration(
            color: active ? selectedColor : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: selectedColor.withValues(alpha: 0.22),
                      blurRadius: 9,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : const [],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () {
                if (_section != index) setState(() => _section = index);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 18, color: inkColor),
                        const SizedBox(width: 7),
                        Text(
                          label,
                          style: TextStyle(
                            color: inkColor,
                            fontSize: 14,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _section == 0 ? 'Semester Overview' : 'Your study journey',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _section == 0
                      ? 'Track your academic performance.'
                      : 'Track your learning habits and progress.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            margin: const EdgeInsets.fromLTRB(18, 0, 18, 4),
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: dark
                  ? theme.colorScheme.surfaceContainerHighest
                  : const Color(0xFFE5EAF5),
              borderRadius: BorderRadius.circular(32),
            ),
            child: Row(
              children: [
                _tab(0, 'Academic', Icons.school_outlined),
                const SizedBox(width: 5),
                _tab(1, 'Study Progress', Icons.show_chart_rounded),
              ],
            ),
          ),
          Expanded(
            child: _section == 0
                ? AcademicDashboardPage(
                    embedded: true,
                    onOpenRisk: widget.onOpenRisk,
                  )
                : const StudyProgressPage(embedded: true),
          ),
        ],
      ),
    );
  }
}
