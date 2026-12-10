import '../../services/auth_service.dart';

import '../../services/notification_history_service.dart';
import '../../services/notification_template_service.dart';
import '../../services/exam_notification_navigation.dart';

import '../../theme/report_ui.dart';
import '../../widgets/app_popup.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../services/study_timetable_service.dart';
import '../../services/focus_progress_store.dart';

class FocusSessionPage extends StatefulWidget {
  final int sessionId;
  final String courseName;
  
  final int durationMinutes;
  final DateTime? entryDeadline;

  const FocusSessionPage({
    super.key,
    required this.sessionId,
    required this.courseName,
    required this.durationMinutes,
    this.entryDeadline,
  });

  @override
  State<FocusSessionPage> createState() => _FocusSessionPageState();
}

class _FocusSessionPageState extends State<FocusSessionPage>
    with WidgetsBindingObserver {
  static const notificationId = 88001;

  double _timerTilt = 0;
  double _timerOffset = 0;

  bool _timerDragging = false;

  final notifications = FlutterLocalNotificationsPlugin();

  Timer? timer;
  DateTime? runningSince;

  Duration accumulated = Duration.zero;

  bool running = false;
  bool started = false;

  bool busy = false;
  bool finished = false;
  bool autoPaused = false;
  bool _progressReady = false;
  bool _lastProgressSyncSucceeded = false;
  bool _autoCompletionAttempted = false;
  Future<void> _progressWrite = Future<void>.value();

  
  void _tryAutoCompletion() {
    if (!mounted ||
        busy ||
        !finished ||
        !started ||
        total.inSeconds <= 0 ||
        _autoCompletionAttempted) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    if (ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _autoCompletionAttempted = true;
    debugPrint(
      'UniXStudy Focus: automatic completion started (${widget.sessionId})',
    );
    unawaited(_complete());
  }

  Duration get total => Duration(minutes: widget.durationMinutes);

  Duration get elapsed {
    final extra = running && runningSince != null
        ? DateTime.now().difference(runningSince!)
        : Duration.zero;
    return accumulated + extra;
  }

  Duration get remaining {
    final result = total - elapsed;
    return result.isNegative ? Duration.zero : result;
  }

  String formatDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  void initState() {
    super.initState();
    
    debugPrint('UniXStudy Focus: V4 active (session ${widget.sessionId})');
    WidgetsBinding.instance.addObserver(this);
    _initialise();

    timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _initialise() async {
    try {
      final progress = await FocusProgressStore.loadRemote(widget.sessionId);

      if (!mounted) return;

      setState(() {
        accumulated = Duration(
          seconds: progress.studiedSeconds.clamp(0, total.inSeconds),
        );
        started = progress.started;
        finished = accumulated >= total;
        _progressReady = true;
      });

      const androidSettings = AndroidInitializationSettings(
        'ic_unixstudy_notification',
      );

      await notifications.initialize(
        const InitializationSettings(android: androidSettings),
        onDidReceiveNotificationResponse: (response) {
          ExamNotificationNavigation.receive(response.payload);
        },
      ); // UX_EXAM_REMINDER_POLISH_V1

      final android = notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      await android?.requestNotificationsPermission();
      if (mounted && finished) {
        _tryAutoCompletion();
      }
    } catch (e) {
      debugPrint('Focus initialisation error: $e');
    }
  }

  void _tick() {
    if (!mounted) return;
    // If a dialog or lifecycle transition deferred the first attempt,
    // try again when the existing focus route becomes active.
    if (finished) {
      _tryAutoCompletion();
      return;
    }
    if (!running) return;
    if (elapsed >= total) {
      accumulated = total;
      runningSince = null;
      running = false;
      finished = true;
      setState(() {});
      _tryAutoCompletion();
      if (!busy) {
        unawaited(_saveFocusProgress());
      }
      return;
    }
    if (elapsed.inSeconds > 0 && elapsed.inSeconds % 5 == 0) {
      unawaited(_saveFocusProgress());
    }
    setState(() {});
  }

  
  int _notificationRevision = 0;
  Future<void> _notify() async {
    final revision = ++_notificationRevision;
    final state = finished
        ? 'FocusFinished'
        : running
        ? 'FocusInProgress'
        : 'FocusPaused';
    try {
      final historyToken = await AuthService.getToken();
      if (historyToken == null || historyToken.isEmpty) {
        return;
      }
      final data = await NotificationTemplateService.get(
        'focus/${widget.sessionId}?state=$state&remaining_seconds=${remaining.inSeconds}',
      );
      if (!mounted || revision != _notificationRevision || busy) {
        return;
      }
      final item = data['Item'];
      if (item is! Map) {
        await notifications.cancel(notificationId);
        return;
      }
      final body = item['Body'].toString();
      await notifications.show(
        notificationId,
        item['Title'].toString(),
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'unixstudy_focus_v2',
            'UniXStudy Focus Session',
            channelDescription: 'Study timer and pause status',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            visibility: NotificationVisibility.public,
            ongoing: true,
            autoCancel: false,
            playSound: false,
            enableVibration: false,
            showWhen: false,
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
      );
      await NotificationHistoryService.shown(
        id: notificationId,
        title: item['Title'].toString(),
        body: body,
        payload: 'session:${widget.sessionId}',
        type: state,
        expectedToken: historyToken,
      );
      if (!mounted || revision != _notificationRevision || busy) {
        // A newer state or page exit must not be overwritten by an old response.
        if (!mounted || busy) {
          await notifications.cancel(notificationId);
        }
      }
    } catch (error) {
      debugPrint('Focus notification template unavailable: $error');
      if (mounted && revision == _notificationRevision) {
        await notifications.cancel(notificationId);
      }
    }
  }

  Future<void> _showFinishedNotification() async {
    try {
      final historyToken = await AuthService.getToken();
      if (historyToken == null || historyToken.isEmpty) {
        return;
      }
      final data = await NotificationTemplateService.get(
        'focus/${widget.sessionId}?state=FocusFinished&remaining_seconds=0',
      );
      if (!mounted) {
        return;
      }
      final item = data['Item'];
      if (item is! Map) {
        return;
      }
      final body = item['Body'].toString();
      await notifications.show(
        88002,
        item['Title'].toString(),
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'unixstudy_focus_finished_v1',
            'Completed Focus Sessions',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            visibility: NotificationVisibility.public,
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
      );
      await NotificationHistoryService.shown(
        id: 88002,
        title: item['Title'].toString(),
        body: body,
        payload: 'session:${widget.sessionId}',
        type: 'FocusFinished',
        expectedToken: historyToken,
      );
    } catch (error) {
      debugPrint('Focus completion notification unavailable: $error');
    }
  }

  Future<void> _saveFocusProgress() {
    final seconds = elapsed.inSeconds.clamp(0, total.inSeconds);
    final hasStarted = started;
    _progressWrite = _progressWrite.then((_) async {
      _lastProgressSyncSucceeded = false;
      try {
        await FocusProgressStore.save(
          sessionId: widget.sessionId,
          studiedSeconds: seconds,
          started: hasStarted,
        );
        await FocusProgressStore.syncRemote(
          sessionId: widget.sessionId,
          studiedSeconds: seconds,
          started: hasStarted,
        );
        _lastProgressSyncSucceeded = true;
      } catch (e) {
        debugPrint('Unable to save focus progress: $e');
      }
    });
    return _progressWrite;
  }

  void _startOrResume() {
    if (running || finished || busy || !_progressReady) return;
    final deadline = widget.entryDeadline;
    if (deadline != null && !DateTime.now().isBefore(deadline)) {
      _message(
        'This study time has ended. Return to the timetable to reschedule.',
      );
      return;
    }

    setState(() {
      started = true;
      autoPaused = false;

      running = true;
      runningSince = DateTime.now();
    });

    unawaited(_saveFocusProgress());
    unawaited(_notify());
  }

  void _pause({bool automatic = false}) {
    if (!running) return;

    accumulated += DateTime.now().difference(runningSince!);

    if (accumulated >= total) {
      accumulated = total;
      finished = true;
    }

    runningSince = null;
    running = false;
    autoPaused = automatic;

    if (mounted) setState(() {});

    unawaited(_saveFocusProgress());
    unawaited(_notify());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _pause(automatic: true);
    }

    if (state == AppLifecycleState.resumed && mounted) {
      if (autoPaused) {
        setState(() {});
      }
      if (finished) {
        _tryAutoCompletion();
      }
    }
  }

  Future<void> _endEarly() async {
    if (busy || !_progressReady) return;
    _pause();
    if (finished) {
      _tryAutoCompletion();
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
          title: Row(
            children: [
              const Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'End Session Early?',
                    maxLines: 1,
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pause_circle_outline, size: 40, color: colors.error),
              const SizedBox(height: 12),
              Text(
                'You have studied for ${formatDuration(accumulated)}.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Remaining: ${formatDuration(remaining)}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Your progress will be saved. You can resume until the end minute has passed.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Continue Later'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Stop'),
            ),
          ],
        );
      },
    );

    if (confirm == null || !mounted) return;
    setState(() => busy = true);
    try {
      await _saveFocusProgress();
      // Verify the local save before returning, even if the network failed.
      final seconds = elapsed.inSeconds.clamp(0, total.inSeconds);
      final saved = await FocusProgressStore.load(widget.sessionId);
      if (saved.studiedSeconds < seconds || (started && !saved.started)) {
        await FocusProgressStore.save(
          sessionId: widget.sessionId,
          studiedSeconds: seconds,
          started: started,
        );
      }
      if (!mounted) return;
      if (!_lastProgressSyncSucceeded) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Progress saved on device'),
            content: const Text(
              'Server sync could not be confirmed. Your local study time is saved and will be retried when Focus is reopened.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      try {
        await notifications.cancel(notificationId);
      } catch (e) {
        debugPrint('Focus notification cleanup: $e');
      }
      if (!mounted) return;
      Navigator.pop(context, false);
    } catch (e) {
      _message('Unable to save study progress. Please retry End Early.');
      debugPrint('End Early save: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _complete() async {
    if (!mounted || busy) return;
    if (!started || total.inSeconds <= 0 || elapsed < total) {
      _message('Complete the planned study duration first.');
      return;
    }
    _autoCompletionAttempted = true;
    setState(() => busy = true);
    try {
      await _progressWrite;
      try {
        await FocusProgressStore.save(
          sessionId: widget.sessionId,
          studiedSeconds: total.inSeconds,
          started: true,
        );
      } catch (e) {
        debugPrint('Local completion cache: $e');
      }
      await FocusProgressStore.syncRemote(
        sessionId: widget.sessionId,
        studiedSeconds: total.inSeconds,
        started: true,
      );
      final result = await StudyTimetableService.updateSessionStatus(
        sessionId: widget.sessionId,
        status: 'Completed',
      );
      if (result['Status'] != 'Completed') {
        throw StateError('Completion was not confirmed by the server.');
      }
      debugPrint('UniXStudy Focus: Completed confirmed by server');
      unawaited(_showFinishedNotification());
      // A local cleanup error must not turn a saved completion into a failure.
      try {
        await FocusProgressStore.clear(widget.sessionId);
        await notifications.cancel(notificationId);
      } catch (e) {
        debugPrint('Completion cleanup: $e');
      }
      if (!mounted) return;
      unawaited(
        HapticFeedback.mediumImpact().catchError((Object e) {
          debugPrint('Completion haptic: $e');
        }),
      );
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _FocusSuccessPage(
            courseName: widget.courseName,
            studyTime: formatDuration(total),
          ),
        ),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Completion save error: $e');
      _message(
        'Unable to save completion. Tap Confirm Completion to try again.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _message(String message) {
    if (!mounted) return;

    AppPopup.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationRevision++;
    unawaited(notifications.cancel(notificationId));
    timer?.cancel();
    if (running && runningSince != null) {
      accumulated += DateTime.now().difference(runningSince!);
      runningSince = null;
      running = false;
      unawaited(_saveFocusProgress());
    }
    running = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final progress = widget.durationMinutes <= 0
        ? 0.0
        : (elapsed.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

    final sessionLabel = busy
        ? 'Saving your progress...'
        : finished
        ? 'Session timer finished'
        : running
        ? (progress >= .75
              ? 'Almost there!'
              : progress >= .5
              ? 'Halfway there!'
              : progress >= .25
              ? 'Keep growing!'
              : 'Stay focused!')
        : started
        ? 'Session paused'
        : 'Ready to study?';

    Widget metric(String label, String value) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(9),

          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),

          child: Column(
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),

              const SizedBox(height: 7),

              Text(
                value,
                style: TextStyle(
                  color: colors.primary,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: !running && !busy,

      child: Scaffold(
        backgroundColor: colors.surface,

        body: UniReportPageBody(
          title: const Text('Focus Study Session'),
          allowBack: true,
          controls: [],
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final diameter =
                    (constraints.maxWidth - 110 < constraints.maxHeight * 0.36
                            ? constraints.maxWidth - 110
                            : constraints.maxHeight * 0.36)
                        .clamp(140.0, 245.0)
                        .toDouble();

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),

                  child: Column(
                    children: [
                      Container(
                        height: 44,
                        width: 44,

                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),

                        child: Icon(
                          Icons.menu_book_rounded,
                          color: colors.onPrimaryContainer,
                          size: 25,
                        ),
                      ),

                      const SizedBox(height: 7),

                      Text(
                        widget.courseName,
                        textAlign: TextAlign.center,

                        style: TextStyle(
                          fontSize: 19,
                          color: colors.onSurface,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),

                        decoration: BoxDecoration(
                          color: colors.primary.withAlpha(22),
                          borderRadius: BorderRadius.circular(30),
                        ),

                        child: Text(
                          sessionLabel,
                          style: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),

                      const SizedBox(height: 6),

                      GestureDetector(
                        onPanStart: (_) {
                          setState(() => _timerDragging = true);
                        },

                        onPanUpdate: (details) {
                          setState(() {
                            _timerTilt = (_timerTilt + details.delta.dx / 180)
                                .clamp(-0.22, 0.22)
                                .toDouble();

                            _timerOffset =
                                (_timerOffset + details.delta.dx * 0.25)
                                    .clamp(-18.0, 18.0)
                                    .toDouble();
                          });
                        },

                        onPanEnd: (_) {
                          setState(() {
                            _timerDragging = false;
                            _timerTilt = 0;
                            _timerOffset = 0;
                          });
                        },

                        onPanCancel: () {
                          setState(() {
                            _timerDragging = false;
                            _timerTilt = 0;
                            _timerOffset = 0;
                          });
                        },

                        child: AnimatedContainer(
                          duration: _timerDragging
                              ? Duration.zero
                              : const Duration(milliseconds: 750),

                          curve: Curves.elasticOut,

                          transformAlignment: Alignment.center,

                          transform: Matrix4.identity()
                            ..translateByDouble(_timerOffset, 0, 0, 1)
                            ..rotateZ(_timerTilt),

                          width: diameter,
                          height: diameter,

                          padding: const EdgeInsets.all(12),

                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.primary.withAlpha(12),
                          ),

                          child: Stack(
                            alignment: Alignment.center,

                            children: [
                              SizedBox.expand(
                                child: CircularProgressIndicator(
                                  value: progress,
                                  strokeWidth: 11,
                                  strokeCap: StrokeCap.round,
                                  backgroundColor: colors.primary.withAlpha(35),
                                  color: colors.primary,
                                ),
                              ),

                              Column(
                                mainAxisSize: MainAxisSize.min,

                                children: [
                                  _FocusPlant(
                                    progress: progress,
                                    size: diameter < 180 ? 32 : diameter * .30,
                                  ),

                                  const SizedBox(height: 6),

                                  Text(
                                    formatDuration(remaining),

                                    style: TextStyle(
                                      fontSize: 37,
                                      fontWeight: FontWeight.bold,
                                      color: colors.onSurface,
                                      letterSpacing: -1.5,
                                    ),
                                  ),

                                  Text(
                                    'Remaining Time',
                                    style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),

                                  const SizedBox(height: 7),

                                  SizedBox(
                                    width: diameter * 0.40,

                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),

                                      child: LinearProgressIndicator(
                                        value: progress,
                                        minHeight: 5,
                                        color: colors.primary,
                                        backgroundColor: colors.primary
                                            .withAlpha(25),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 6),

                      Text(
                        'Gently drag the timer',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),

                      const SizedBox(height: 6),

                      Row(
                        children: [
                          metric('Active Study Time', formatDuration(elapsed)),

                          const SizedBox(width: 12),

                          metric(
                            'Session Goal',
                            '${widget.durationMinutes} min',
                          ),
                        ],
                      ),

                      const SizedBox(height: 6),

                      SizedBox(
                        width: double.infinity,

                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,

                            padding: const EdgeInsets.symmetric(vertical: 17),

                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),

                          onPressed: busy || !_progressReady
                              ? null
                              : finished
                              ? _complete
                              : running
                              ? () => _pause()
                              : _startOrResume,

                          icon: Icon(
                            finished
                                ? Icons.check_circle_outline
                                : running
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),

                          label: Text(
                            busy
                                ? 'Saving progress...'
                                : finished
                                ? 'Confirm Completion'
                                : running
                                ? 'Pause Session'
                                : started
                                ? 'Resume Session'
                                : 'Start Session',
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: busy || finished || !_progressReady
                              ? null
                              : _endEarly,

                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.error,
                            side: BorderSide(color: colors.error),

                            padding: const EdgeInsets.symmetric(vertical: 15),

                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),

                          icon: const Icon(Icons.stop_circle_outlined),

                          label: const Text('End Early'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}


class _FocusSuccessPage extends StatelessWidget {
  final String courseName;
  final String studyTime;

  const _FocusSuccessPage({required this.courseName, required this.studyTime});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    final green = dark ? const Color(0xFF72D6A0) : const Color(0xFF218B54);

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _FocusPlant(progress: 1, size: 154, celebrate: true),
                  const SizedBox(height: 16),
                  Text(
                    'You did it!',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Your focus has paid off. Keep growing!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Course',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          courseName,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Divider(),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _stat(
                                context,
                                'Study Time',
                                studyTime,
                                colors.onSurface,
                              ),
                            ),
                            Expanded(
                              child: _stat(
                                context,
                                'Completion',
                                '100%',
                                green,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        LinearProgressIndicator(
                          value: 1,
                          minHeight: 8,
                          borderRadius: BorderRadius.circular(10),
                          color: green,
                          backgroundColor: green.withAlpha(30),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Icon(
                              Icons.cloud_done_outlined,
                              color: green,
                              size: 21,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Progress saved successfully',
                                style: TextStyle(
                                  color: green,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: const Text('Back to Timetable'),
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            fontSize: 25,
            color: color,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}



class _FocusPlant extends StatelessWidget {
  final double progress;
  final double size;
  final bool celebrate;
  const _FocusPlant({
    required this.progress,
    required this.size,
    this.celebrate = false,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final colors = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress.clamp(0.0, 1.0).toDouble()),
      duration: reduceMotion
          ? Duration.zero
          : Duration(milliseconds: celebrate ? 1000 : 300),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _FocusPlantPainter(
            progress: value,
            celebrate: celebrate,
            accent: colors.primary,
            dark: Theme.of(context).brightness == Brightness.dark,
          ),
        ),
      ),
    );
  }
}

class _FocusPlantPainter extends CustomPainter {
  final double progress;
  final bool celebrate;
  final Color accent;
  final bool dark;
  const _FocusPlantPainter({
    required this.progress,
    required this.celebrate,
    required this.accent,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final paint = Paint()..isAntiAlias = true;
    final green = dark ? const Color(0xFF8DD6A4) : const Color(0xFF4E9265);
    final leaf = dark ? const Color(0xFFA6E2B5) : const Color(0xFF91C79B);
    if (celebrate) {
      canvas.drawCircle(
        const Offset(50, 50),
        36,
        paint..color = green.withAlpha(32),
      );
      for (var i = 0; i < 18; i++) {
        final a = i * 2.399963;
        final radius = (23 + (i % 4) * 6) * progress;
        final point = Offset(
          50 + math.cos(a) * radius,
          50 + math.sin(a) * radius,
        );
        canvas.save();
        canvas.translate(point.dx, point.dy);
        canvas.rotate(a + progress);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 2.4, height: 5),
            const Radius.circular(0.8),
          ),
          paint
            ..color = [
              accent,
              leaf,
              const Color(0xFFEAC875),
              const Color(0xFFD8ADD0),
            ][i % 4],
        );
        canvas.restore();
      }
    }
    canvas.drawOval(
      const Rect.fromLTWH(31, 84, 38, 7),
      paint..color = green.withAlpha(45),
    );
    final top = 55 - 22 * progress;
    final stem = Path()
      ..moveTo(50, 86)
      ..quadraticBezierTo(47, (86 + top) / 2, 50, top);
    canvas.drawPath(
      stem,
      Paint()
        ..color = green
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
    void drawLeaf(double y, bool left, double growth) {
      final dx = (left ? -1.0 : 1.0) * 23 * growth;
      final path = Path()
        ..moveTo(50, y)
        ..quadraticBezierTo(50 + dx, y + 3, 50 + dx, y - 15 * growth)
        ..quadraticBezierTo(50 + dx * 0.25, y - 17 * growth, 50, y)
        ..close();
      canvas.drawPath(path, paint..color = left ? leaf : green);
    }

    drawLeaf(75, true, (.72 + progress * .28).clamp(0.0, 1.0).toDouble());
    drawLeaf(62, false, (.65 + progress * .35).clamp(0.0, 1.0).toDouble());
    if (progress > .48) {
      drawLeaf(55, true, ((progress - .48) * 4).clamp(0.0, 1.0).toDouble());
    }
    if (progress > .65) {
      final bloom = ((progress - .65) / .35).clamp(0.0, 1.0).toDouble();
      for (var i = 0; i < 6; i++) {
        canvas.save();
        canvas.translate(50, top);
        canvas.rotate(i * math.pi / 3);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(0, -10 * bloom),
            width: 13 * bloom,
            height: 22 * bloom,
          ),
          paint..color = const Color(0xFFE8B8CC),
        );
        canvas.restore();
      }
      canvas.drawCircle(
        Offset(50, top),
        6 * bloom,
        paint..color = const Color(0xFFF1CB78),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FocusPlantPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.accent != accent ||
      oldDelegate.dark != dark ||
      oldDelegate.celebrate != celebrate;
}
