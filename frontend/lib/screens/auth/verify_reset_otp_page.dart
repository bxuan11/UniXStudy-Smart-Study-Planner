import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'reset_password_page.dart';

class VerifyResetOtpPage extends StatefulWidget {
  final String email;

  const VerifyResetOtpPage({super.key, required this.email});

  @override
  State<VerifyResetOtpPage> createState() => _VerifyResetOtpPageState();
}

class _VerifyResetOtpPageState extends State<VerifyResetOtpPage>
    with SingleTickerProviderStateMixin {
  final _otpController = TextEditingController();
  // UNIXSTUDY_SIX_BOX_OTP_V1
  final _otpFocus = FocusNode();
  late final AnimationController _caretAnimation;

  bool _isLoading = false;
  bool _isResending = false;

  // UNIXSTUDY_OTP_INLINE_ERROR_V1
  bool _otpInvalid = false;

  @override
  void initState() {
    super.initState();

    _caretAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);

    _otpFocus.addListener(_refreshOtpFocus);
  }

  void _refreshOtpFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _otpFocus.removeListener(_refreshOtpFocus);
    _otpFocus.dispose();
    _caretAnimation.dispose();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _verifyCode() async {
    if (_isLoading) return;

    final code = _otpController.text.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _otpInvalid = true;
      });
      return;
    }

    setState(() => _isLoading = true);

    try {
      final response = await Supabase.instance.client.auth.verifyOTP(
        email: widget.email,
        token: code,
        type: OtpType.recovery,
      );

      if (response.session == null) {
        throw Exception(
          'Verification did not create '
          'a recovery session.',
        );
      }

      if (!mounted) return;

      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ResetPasswordPage()));
    } catch (e) {
      if (!mounted) return;

      // Display an inline red border instead of a Snackbar.
      setState(() {
        _otpInvalid = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // UNIXSTUDY_RESEND_POPUP_V1
  Future<void> _showOtpResendPopup({
    required bool success,
    String? error,
  }) async {
    if (!mounted) return;

    final dark = Theme.of(context).brightness == Brightness.dark;

    final accent = success ? const Color(0xFF35A47A) : const Color(0xFFDF6068);

    final match = success
        ? null
        : RegExp(
            r'after\s+(\d+)\s+seconds?',
            caseSensitive: false,
          ).firstMatch(error ?? '');

    final seconds = match == null ? 0 : int.tryParse(match.group(1)!) ?? 0;

    final deadline = DateTime.now().add(Duration(seconds: seconds));

    final remaining = ValueNotifier<int>(seconds);
    Timer? timer;

    if (seconds > 0) {
      timer = Timer.periodic(const Duration(milliseconds: 250), (t) {
        final ms = deadline.difference(DateTime.now()).inMilliseconds;

        final next = ms <= 0 ? 0 : (ms + 999) ~/ 1000;

        if (remaining.value != next) {
          remaining.value = next;
        }

        if (next == 0) t.cancel();
      });
    }

    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'Resend notification',
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 380),
        pageBuilder: (dialogContext, animation, secondary) {
          return SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 30),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 370),
                  child: Material(
                    color: dark ? const Color(0xFF252538) : Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    elevation: 16,
                    child: Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 76,
                                height: 76,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  success
                                      ? Icons.mark_email_read_rounded
                                      : seconds > 0
                                      ? Icons.timer_outlined
                                      : Icons.error_outline_rounded,
                                  size: 40,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                success
                                    ? 'Check your email'
                                    : seconds > 0
                                    ? 'Please wait a moment'
                                    : 'Unable to resend code',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  color: dark
                                      ? Colors.white
                                      : const Color(0xFF1C2035),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                success
                                    ? 'If this email is registered, '
                                          'a new verification code '
                                          'will be sent.'
                                    : seconds > 0
                                    ? 'For security, please wait '
                                          'before requesting another code.'
                                    : 'Please try again later.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: dark
                                      ? const Color(0xFFBEC0D2)
                                      : const Color(0xFF69748C),
                                ),
                              ),
                              if (seconds > 0) ...[
                                const SizedBox(height: 18),
                                ValueListenableBuilder<int>(
                                  valueListenable: remaining,
                                  builder: (context, value, _) {
                                    return Text(
                                      value > 0
                                          ? '${value}s'
                                          : 'Ready to try again',
                                      style: TextStyle(
                                        fontSize: value > 0 ? 30 : 16,
                                        fontWeight: FontWeight.w800,
                                        color: value > 0
                                            ? accent
                                            : const Color(0xFF35A47A),
                                      ),
                                    );
                                  },
                                ),
                              ],
                              const SizedBox(height: 26),
                              SizedBox(
                                height: 50,
                                width: double.infinity,
                                child: ValueListenableBuilder<int>(
                                  valueListenable: remaining,
                                  builder: (context, value, _) {
                                    final locked = !success && value > 0;

                                    return FilledButton(
                                      onPressed: locked
                                          ? null
                                          : () => Navigator.of(
                                              dialogContext,
                                            ).pop(),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFF6259B8,
                                        ),
                                        disabledBackgroundColor: const Color(
                                          0xFFB9B6C8,
                                        ),
                                        foregroundColor: Colors.white,
                                        disabledForegroundColor: Colors.white,
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Text(
                                        success
                                            ? 'Continue'
                                            : locked
                                            ? 'Try Again in ${value}s'
                                            : 'Try Again',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              color: dark
                                  ? const Color(0xFFD0CEE0)
                                  : const Color(0xFF7C8195),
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
        },
        transitionBuilder: (context, animation, secondaryAnimation, child) {
          final curve = CurvedAnimation(
            parent: animation,
            curve: Curves.elasticOut,
            reverseCurve: Curves.easeIn,
          );

          return FadeTransition(
            opacity: animation,
            child: Transform.scale(
              scale: Tween<double>(begin: 0.78, end: 1.0).evaluate(curve),
              child: child,
            ),
          );
        },
      );
    } finally {
      timer?.cancel();
      remaining.dispose();
    }
  }

  Future<void> _resendCode() async {
    if (_isResending || _isLoading) return;

    setState(() => _isResending = true);

    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(widget.email);

      if (!mounted) return;

      _otpController.clear();
      setState(() {
        _otpInvalid = false;
      });

      await _showOtpResendPopup(success: true);
    } catch (e) {
      if (!mounted) return;

      await _showOtpResendPopup(success: false, error: e.toString());
    } finally {
      if (mounted) {
        setState(() => _isResending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    final primary = dark ? const Color(0xFF827BD4) : const Color(0xFF6259B8);

    final textColor = dark ? const Color(0xFFF6F5FF) : const Color(0xFF191E30);

    final secondaryColor = dark
        ? const Color(0xFFBABBD0)
        : const Color(0xFF65728D);

    final boxColor = dark ? const Color(0xFF29293E) : Colors.white;

    final normalBorder = dark
        ? const Color(0xFF504D6A)
        : const Color(0xFFD6DDF0);

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF141526) : const Color(0xFFF3F6FE),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [
                    Color(0xFF151729),
                    Color(0xFF211E37),
                    Color(0xFF29203D),
                  ]
                : const [
                    Color(0xFFEAF3FF),
                    Color(0xFFF7F8FE),
                    Color(0xFFF2EAFB),
                  ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 24, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: textColor),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Verify OTP',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 96,
                              height: 96,
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(28),
                              ),
                              child: Icon(
                                Icons.verified_user_outlined,
                                size: 52,
                                color: primary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'Email Verification',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: textColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Enter the 6-digit verification code '
                            'sent to',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              color: secondaryColor,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.email,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                          const SizedBox(height: 36),

                          // Six visual boxes, powered by ONE
                          // actual TextField for native paste,
                          // backspace, keyboard and OTP autofill.
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _otpController,
                            builder: (context, value, _) {
                              final code = value.text;
                              final activeIndex = code.length >= 6
                                  ? 5
                                  : code.length;

                              return Stack(
                                children: [
                                  Row(
                                    children: [
                                      for (int i = 0; i < 6; i++) ...[
                                        Expanded(
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 200,
                                            ),
                                            curve: Curves.easeOut,
                                            height: 62,
                                            decoration: BoxDecoration(
                                              color: boxColor,
                                              borderRadius:
                                                  BorderRadius.circular(13),
                                              border: Border.all(
                                                color: _otpInvalid
                                                    ? const Color(0xFFE0525D)
                                                    : (_otpFocus.hasFocus &&
                                                              i == activeIndex
                                                          ? primary
                                                          : normalBorder),
                                                width: _otpInvalid
                                                    ? 2
                                                    : (_otpFocus.hasFocus &&
                                                              i == activeIndex
                                                          ? 2
                                                          : 1),
                                              ),
                                              boxShadow:
                                                  _otpFocus.hasFocus &&
                                                      i == activeIndex
                                                  ? [
                                                      BoxShadow(
                                                        color: primary
                                                            .withValues(
                                                              alpha: 0.12,
                                                            ),
                                                        blurRadius: 12,
                                                      ),
                                                    ]
                                                  : [],
                                            ),
                                            child: Center(
                                              child: code.length > i
                                                  ? Text(
                                                      code[i],
                                                      style: TextStyle(
                                                        fontSize: 23,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: textColor,
                                                      ),
                                                    )
                                                  : (_otpFocus.hasFocus &&
                                                        i == activeIndex)
                                                  ? AnimatedBuilder(
                                                      animation:
                                                          _caretAnimation,
                                                      builder: (context, child) {
                                                        return Opacity(
                                                          opacity:
                                                              0.25 +
                                                              0.75 *
                                                                  _caretAnimation
                                                                      .value,
                                                          child: child,
                                                        );
                                                      },
                                                      child: Container(
                                                        width: 2,
                                                        height: 24,
                                                        decoration: BoxDecoration(
                                                          color: primary,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                2,
                                                              ),
                                                        ),
                                                      ),
                                                    )
                                                  : const SizedBox.shrink(),
                                            ),
                                          ),
                                        ),
                                        if (i < 5) const SizedBox(width: 8),
                                      ],
                                    ],
                                  ),

                                  // Invisible native input over
                                  // the six visual boxes.
                                  Positioned.fill(
                                    child: TextField(
                                      controller: _otpController,
                                      focusNode: _otpFocus,
                                      autofocus: false,
                                      showCursor: false,
                                      enableSuggestions: false,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.done,
                                      textAlign: TextAlign.center,
                                      maxLength: 6,
                                      autofillHints: const [
                                        AutofillHints.oneTimeCode,
                                      ],
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(6),
                                      ],
                                      style: const TextStyle(
                                        color: Colors.transparent,
                                        fontSize: 1,
                                      ),
                                      decoration: const InputDecoration(
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        counterText: '',
                                        contentPadding: EdgeInsets.zero,
                                        fillColor: Colors.transparent,
                                        filled: false,
                                      ),
                                      onChanged: (code) {
                                        if (_otpInvalid) {
                                          setState(() {
                                            _otpInvalid = false;
                                          });
                                        }

                                        if (code.length == 6 && !_isLoading) {
                                          _verifyCode();
                                        }
                                      },
                                      onSubmitted: (_) {
                                        if (_otpController.text.length == 6) {
                                          _verifyCode();
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),

                          const SizedBox(height: 15),
                          // UNIXSTUDY_OTP_ERROR_TEXT_AND_SPACING_V1
                          Text(
                            _otpInvalid
                                ? 'Invalid or expired code. Please try again.'
                                : 'Enter the six digits from your email.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _otpInvalid
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: _otpInvalid
                                  ? const Color(0xFFE0525D)
                                  : secondaryColor,
                            ),
                          ),
                          const SizedBox(height: 32),

                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _otpController,
                            builder: (context, value, _) {
                              final ready =
                                  value.text.length == 6 && !_isLoading;

                              return Container(
                                height: 56,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: dark
                                        ? const [
                                            Color(0xFF5750AC),
                                            Color(0xFF8179CE),
                                          ]
                                        : const [
                                            Color(0xFF514DAD),
                                            Color(0xFF756AC6),
                                          ],
                                  ),
                                  borderRadius: BorderRadius.circular(30),
                                  boxShadow: [
                                    BoxShadow(
                                      color: primary.withValues(
                                        alpha: ready ? 0.30 : 0.12,
                                      ),
                                      blurRadius: 15,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: FilledButton(
                                  onPressed: ready ? _verifyCode : null,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    disabledBackgroundColor: Colors.transparent,
                                    disabledForegroundColor: Colors.white60,
                                    foregroundColor: Colors.white,
                                    shadowColor: Colors.transparent,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: _isLoading
                                      ? const SizedBox(
                                          height: 21,
                                          width: 21,
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text(
                                          'Verify Code',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                ),
                              );
                            },
                          ),

                          const SizedBox(height: 24),

                          Text(
                            "Didn't receive the code?",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: secondaryColor,
                            ),
                          ),
                          const SizedBox(height: 0),
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 0,
                              ),
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: (_isResending || _isLoading)
                                ? null
                                : _resendCode,
                            child: Text(
                              _isResending
                                  ? 'Sending...'
                                  : 'Resend Verification Code',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
