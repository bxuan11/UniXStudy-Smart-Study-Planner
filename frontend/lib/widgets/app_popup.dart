
import 'dart:async';
import 'session_login_action.dart';

import 'package:flutter/material.dart';

enum AppPopupType { success, error, warning, info }

class AppPopup {
  final BuildContext context;

  AppPopup._(this.context);

  static AppPopup of(BuildContext context) {
    return AppPopup._(context);
  }

  static OverlayEntry? _entry;
  static Timer? _timer;

  static void dismiss() {
    _timer?.cancel();
    _timer = null;

    final entry = _entry;
    _entry = null;

    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }

  void hideCurrentSnackBar({
    SnackBarClosedReason reason = SnackBarClosedReason.hide,
  }) {
    dismiss();
  }

  void removeCurrentSnackBar({
    SnackBarClosedReason reason = SnackBarClosedReason.remove,
  }) {
    dismiss();
  }

  void clearSnackBars() {
    dismiss();
  }

  static AppPopupType detectType(String message, Color? background) {
    final text = message.toLowerCase();

    
    if (text.contains(
          'complete academic assessment before automatic rescheduling',
        ) ||
        text.contains('exam date has passed') ||
        text.contains('please enter the exam date first')) {
      return AppPopupType.warning;
    }

    if (RegExp(
      r'deactivated|failed|failure|error|invalid|'
      r'unable|incorrect|denied|not allowed|'
      r'unsuccessful|expired|exception',
    ).hasMatch(text)) {
      return AppPopupType.error;
    }

    if (RegExp(
      r'overlap|conflict|warning|please select|'
      r'please enter|no available|no free|'
      r'cannot|must|not enough|required|'
      r'not achievable|already exists',
    ).hasMatch(text)) {
      return AppPopupType.warning;
    }

    if (background != null) {
      final color = HSLColor.fromColor(background);

      if (color.saturation > 0.25) {
        if (color.hue < 20 || color.hue > 330) {
          return AppPopupType.error;
        }

        if (color.hue >= 20 && color.hue < 65) {
          return AppPopupType.warning;
        }

        if (color.hue >= 65 && color.hue < 170) {
          return AppPopupType.success;
        }
      }
    }

    if (RegExp(
      r'success|saved|updated|completed|'
      r'added|deleted|restored|generated|'
      r'rescheduled|enrolled|removed|applied',
    ).hasMatch(text)) {
      return AppPopupType.success;
    }

    return AppPopupType.info;
  }

  void showSnackBar(SnackBar snackbar) {
    final content = snackbar.content;

    final message = content is Text
        ? content.data ?? content.textSpan?.toPlainText() ?? ''
        : '';

    show(
      context,
      message: message,
      customContent: content is Text ? null : content,
      type: detectType(message, snackbar.backgroundColor),
      duration: snackbar.duration,
      action: snackbar.action,
      onVisible: snackbar.onVisible,
    );
  }

  static void show(
    BuildContext context, {
    required String message,
    AppPopupType type = AppPopupType.info,
    String? title,
    Duration duration = const Duration(seconds: 4),
    Widget? customContent,
    SnackBarAction? action,
    VoidCallback? onVisible,
  }) {
    if (!context.mounted) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);

    if (overlay == null) return;

    dismiss();

    final dark = Theme.of(context).brightness == Brightness.dark;

    late Color accent;
    late Color background;
    late Color border;
    late IconData icon;
    late String defaultTitle;

    switch (type) {
      case AppPopupType.success:
        accent = dark ? const Color(0xFF80D9AA) : const Color(0xFF198451);
        background = dark ? const Color(0xFF17382A) : const Color(0xFFE4F7EC);
        border = dark ? const Color(0xFF326B4D) : const Color(0xFFA6DFC0);
        icon = Icons.check_circle_rounded;
        defaultTitle = 'Success';
        break;

      case AppPopupType.error:
        accent = dark ? const Color(0xFFFFA0AA) : const Color(0xFFC63448);
        background = dark ? const Color(0xFF40232C) : const Color(0xFFFDEBEC);
        border = dark ? const Color(0xFF81414D) : const Color(0xFFF0B8BF);
        icon = Icons.error_rounded;
        defaultTitle = 'Unable to complete';
        break;

      case AppPopupType.warning:
        accent = dark ? const Color(0xFFFFD084) : const Color(0xFFAC7423);
        background = dark ? const Color(0xFF403321) : const Color(0xFFFFF4E2);
        border = dark ? const Color(0xFF806333) : const Color(0xFFEBCB91);
        icon = Icons.warning_amber_rounded;
        defaultTitle = 'Warning';
        break;

      case AppPopupType.info:
        accent = dark ? const Color(0xFFB5C6FF) : const Color(0xFF5069AC);
        background = dark ? const Color(0xFF252E4A) : const Color(0xFFEAF0FC);
        border = dark ? const Color(0xFF485B91) : const Color(0xFFC6D4F1);
        icon = Icons.info_rounded;
        defaultTitle = 'Information';
        break;
    }

    if (message.toLowerCase().contains('deactivated')) {
      defaultTitle = 'Account deactivated';
    }

    final titleText = title ?? defaultTitle;
    final loginContext = context;
    final routeName = ModalRoute.of(context)?.settings.name;
    final needsLogin =
        SessionLoginAction.requiredFor(message) &&
        type != AppPopupType.success &&
        routeName != '/login' &&
        routeName != '/register';
    final hasLoginAction =
        action?.label.toLowerCase().contains('back to login') ?? false;
    final showLoginAction = needsLogin && !hasLoginAction;

    final theme = Theme.of(context);

    final textStyle =
        theme.textTheme.bodyMedium?.copyWith(
          color: accent,
          fontSize: 13,
          height: 1.45,
        ) ??
        TextStyle(color: accent, fontSize: 13, height: 1.45);

    late final OverlayEntry entry;

    entry = OverlayEntry(
      builder: (overlayContext) {
        final media = MediaQuery.of(overlayContext);

        return Positioned(
          top: media.viewPadding.top + 12,
          left: 14,
          right: 14,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value.clamp(0.0, 1.0).toDouble(),
                    child: Transform.translate(
                      offset: Offset(0, -70 * (1 - value)),
                      child: child,
                    ),
                  );
                },
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: Material(
                    color: background,
                    elevation: 7,
                    shadowColor: Colors.black26,
                    borderRadius: BorderRadius.circular(17),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: accent.withAlpha(25),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(icon, color: accent, size: 25),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  titleText,
                                  style: textStyle.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                DefaultTextStyle(
                                  style: textStyle,
                                  child: customContent ?? Text(message),
                                ),
                                if (showLoginAction)
                                  TextButton(
                                    onPressed: () {
                                      dismiss();
                                      SessionLoginAction.go(loginContext);
                                    },
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'Back to Login',
                                            style: TextStyle(
                                              color: accent,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(
                                          Icons.arrow_forward_rounded,
                                          color: accent,
                                          size: 17,
                                        ),
                                      ],
                                    ),
                                  ),
                                if (action != null)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      alignment: Alignment.centerLeft,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      minimumSize: const Size(0, 36),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () {
                                      dismiss();
                                      action.onPressed();
                                    },
                                    child: Text(
                                      action.label,
                                      style: TextStyle(
                                        color: accent,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Dismiss message',
                            onPressed: dismiss,
                            icon: Icon(
                              Icons.close_rounded,
                              size: 19,
                              color: accent,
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
        );
      },
    );

    overlay.insert(entry);
    _entry = entry;

    onVisible?.call();

    final visibleDuration = needsLogin && duration.inSeconds < 20
        ? const Duration(seconds: 20)
        : type == AppPopupType.error && duration.inSeconds < 5
        ? const Duration(seconds: 5)
        : duration;

    if (identical(_entry, entry)) {
      _timer = Timer(visibleDuration, dismiss);
    }
  }
}
