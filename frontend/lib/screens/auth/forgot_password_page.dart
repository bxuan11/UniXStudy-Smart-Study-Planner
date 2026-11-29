import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'verify_reset_otp_page.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();

  bool _isLoading = false;

  // UNIXSTUDY_BREATHING_SEND_V1
  late final AnimationController _breathController;
  late final AnimationController _arrowController;

  bool _isArrowFlying = false;

  @override
  void initState() {
    super.initState();

    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _arrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
  }

  @override
  void dispose() {
    _breathController.dispose();
    _arrowController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  // UNIXSTUDY_BOUNCY_POPUP_V1

  // UNIXSTUDY_RATE_LIMIT_COUNTDOWN_V2
  Future<void> _showBouncyPopup({
    required bool success,
    required String title,
    required String message,
  }) async {
    final dark = Theme.of(context).brightness == Brightness.dark;

    final accent = success ? const Color(0xFF39A87F) : const Color(0xFFDF6068);

    // Extract the actual wait time from Supabase's error.
    // Example: "You can only request this after 43 seconds."
    final retryMatch = success
        ? null
        : RegExp(
            r'after\s+(\d+)\s+seconds?',
            caseSensitive: false,
          ).firstMatch(message);

    final retrySeconds = retryMatch == null
        ? 0
        : int.tryParse(retryMatch.group(1)!) ?? 0;

    final countdown = ValueNotifier<int>(retrySeconds);
    Timer? timer;

    if (retrySeconds > 0) {
      final deadline = DateTime.now().add(Duration(seconds: retrySeconds));

      timer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
        final milliseconds = deadline.difference(DateTime.now()).inMilliseconds;

        final remaining = milliseconds <= 0 ? 0 : (milliseconds + 999) ~/ 1000;

        if (countdown.value != remaining) {
          countdown.value = remaining;
        }

        if (remaining == 0) {
          timer.cancel();
        }
      });
    }

    final friendlyMessage = retrySeconds > 0
        ? 'For security, please wait before requesting another code.'
        : message;

    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.48),
        barrierLabel: 'Notification',
        transitionDuration: const Duration(milliseconds: 700),
        pageBuilder: (dialogContext, animation, secondary) {
          return SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 30),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 370),

                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Material(
                        color: dark ? const Color(0xFF252538) : Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        elevation: 16,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                height: 76,
                                width: 76,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  success
                                      ? Icons.mark_email_read_rounded
                                      : Icons.timer_outlined,
                                  size: 40,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                retrySeconds > 0
                                    ? 'Please wait a moment'
                                    : title,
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
                                friendlyMessage,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: dark
                                      ? const Color(0xFFBEC0D2)
                                      : const Color(0xFF69748C),
                                ),
                              ),
                              if (retrySeconds > 0) ...[
                                const SizedBox(height: 18),
                                ValueListenableBuilder<int>(
                                  valueListenable: countdown,
                                  builder: (context, remaining, _) {
                                    return Text(
                                      remaining > 0
                                          ? '${remaining}s'
                                          : 'Ready to try again',
                                      style: TextStyle(
                                        fontSize: remaining > 0 ? 32 : 16,
                                        fontWeight: FontWeight.w800,
                                        color: remaining > 0
                                            ? accent
                                            : const Color(0xFF39A87F),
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
                                  valueListenable: countdown,
                                  builder: (context, remaining, _) {
                                    final locked = !success && remaining > 0;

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
                                        disabledBackgroundColor: dark
                                            ? const Color(0xFF49465D)
                                            : const Color(0xFFBBB8CB),
                                        foregroundColor: Colors.white,
                                        disabledForegroundColor: Colors.white,
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Text(
                                        success
                                            ? 'Continue'
                                            : locked
                                            ? 'Try Again in ${remaining}s'
                                            : 'Try Again',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // UNIXSTUDY_POPUP_CLOSE_X_V1
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Material(
                          color: Colors.transparent,
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () {
                              Navigator.of(dialogContext).pop();
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              size: 21,
                              color: dark
                                  ? const Color(0xFFD0CEE0)
                                  : const Color(0xFF7C8195),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (context, animation, secondaryAnimation, child) {
          final bounce = CurvedAnimation(
            parent: animation,
            curve: Curves.elasticOut,
            reverseCurve: const Interval(0.82, 1.0, curve: Curves.easeIn),
          );

          final scale = Tween<double>(begin: 0.68, end: 1.0).evaluate(bounce);

          return Opacity(
            opacity: animation.value,
            child: Transform.scale(scale: scale, child: child),
          );
        },
      );
    } finally {
      timer?.cancel();
      countdown.dispose();
    }
  }

  Future<void> _sendCode() async {
    if (!_formKey.currentState!.validate() || _isLoading) {
      return;
    }

    setState(() => _isLoading = true);

    final email = _emailController.text.trim();

    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);

      if (!mounted) return;

      await _showBouncyPopup(
        success: true,
        title: 'Check your email',
        message:
            'If this email is registered, '
            'a verification code will be sent.',
      );
      if (!mounted) return;

      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => VerifyResetOtpPage(email: email)),
      );
    } catch (e) {
      if (!mounted) return;

      await _showBouncyPopup(
        success: false,
        title: 'Unable to send code',
        message:
            'Please try again. '
            '${e.toString().replaceFirst('Exception: ', '')}',
      );
      if (!mounted) return;
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // UNIXSTUDY_FORGOT_UI_V1

  Future<void> _animateSend() async {
    if (_isLoading || _isArrowFlying) return;

    // Invalid email: show the existing validation error
    // without running the arrow animation.
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isArrowFlying = true);

    try {
      await _arrowController.forward(from: 0).orCancel;
    } on TickerCanceled {
      return;
    }

    if (!mounted) return;

    setState(() => _isArrowFlying = false);

    // Keep the original Supabase request and OTP navigation.
    await _sendCode();
  }

  Widget _animatedSendButton(Color primary, bool dark) {
    return AnimatedBuilder(
      animation: _breathController,
      builder: (context, child) {
        final pulse = Curves.easeInOut.transform(_breathController.value);

        final scale = (_isLoading || _isArrowFlying)
            ? 1.0
            : 1.0 + (pulse * 0.018);

        return Transform.scale(scale: scale, child: child);
      },
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: dark
                ? const [Color(0xFF5750AC), Color(0xFF8179CE)]
                : const [Color(0xFF514DAD), Color(0xFF756AC6)],
          ),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
          boxShadow: [
            BoxShadow(
              color: primary.withValues(alpha: 0.32),
              blurRadius: 16,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: FilledButton(
          onPressed: (_isLoading || _isArrowFlying) ? null : _animateSend,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white,
            shadowColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            shape: const StadiumBorder(),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_isLoading)
                const Center(
                  child: SizedBox(
                    height: 21,
                    width: 21,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                )
              else if (_isArrowFlying)
                AnimatedBuilder(
                  animation: _arrowController,
                  builder: (context, child) {
                    final progress = Curves.easeInOutCubic.transform(
                      _arrowController.value,
                    );

                    return Align(
                      alignment: Alignment(-0.90 + 1.80 * progress, 0),
                      child: child,
                    );
                  },
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                )
              else
                const Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                      SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          'Send Verification Code',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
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
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    final primary = dark ? const Color(0xFF8179D3) : const Color(0xFF5D55B5);

    final textColor = dark ? const Color(0xFFF5F4FF) : const Color(0xFF171C2D);

    final secondaryColor = dark
        ? const Color(0xFFB5B8CC)
        : const Color(0xFF66738E);

    final fieldColor = dark ? const Color(0xFF242639) : Colors.white;

    final fieldBorder = dark
        ? const Color(0xFF494761)
        : const Color(0xFFD5DEF0);

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF111322) : const Color(0xFFF4F7FE),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [
                    Color(0xFF141728),
                    Color(0xFF201D37),
                    Color(0xFF29203C),
                  ]
                : const [
                    Color(0xFFEAF3FF),
                    Color(0xFFF6F8FE),
                    Color(0xFFF4EAFB),
                  ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 26,
                      vertical: 20,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: Icon(
                                Icons.arrow_back_rounded,
                                color: textColor,
                              ),
                              tooltip: 'Back to Login',
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Forgot Password',
                              style: TextStyle(
                                color: textColor,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: Container(
                                    width: 100,
                                    height: 100,
                                    decoration: BoxDecoration(
                                      color: primary.withValues(
                                        alpha: dark ? 0.16 : 0.10,
                                      ),
                                      borderRadius: BorderRadius.circular(30),
                                    ),
                                    child: Icon(
                                      Icons.mark_email_read_outlined,
                                      size: 52,
                                      color: primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 26),
                                Text(
                                  'Reset your password',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 27,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Enter your registered email address '
                                  'to receive a verification code.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: secondaryColor,
                                    fontSize: 14,
                                    height: 1.5,
                                  ),
                                ),
                                const SizedBox(height: 38),
                                TextFormField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) {
                                    if (!_isLoading) {
                                      _sendCode();
                                    }
                                  },
                                  autofillHints: const [AutofillHints.email],
                                  autovalidateMode:
                                      AutovalidateMode.onUserInteraction,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 15,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'Email Address',
                                    prefixIcon: Icon(
                                      Icons.mail_outline_rounded,
                                      color: secondaryColor,
                                    ),
                                    filled: true,
                                    fillColor: fieldColor,
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 19,
                                      horizontal: 18,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(28),
                                      borderSide: BorderSide(
                                        color: fieldBorder,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(28),
                                      borderSide: BorderSide(
                                        color: fieldBorder,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(28),
                                      borderSide: BorderSide(
                                        color: primary,
                                        width: 1.5,
                                      ),
                                    ),
                                    errorBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(28),
                                      borderSide: const BorderSide(
                                        color: Color(0xFFD94047),
                                        width: 1.3,
                                      ),
                                    ),
                                    focusedErrorBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(28),
                                      borderSide: const BorderSide(
                                        color: Color(0xFFD94047),
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                  validator: (value) {
                                    final email = (value ?? '').trim();

                                    if (email.isEmpty) {
                                      return 'Email address is required.';
                                    }
                                    if (RegExp(r'\s').hasMatch(email)) {
                                      return 'Remove spaces from email address.';
                                    }
                                    final atCount = '@'
                                        .allMatches(email)
                                        .length;
                                    if (atCount == 0) {
                                      return "Missing '@' symbol.";
                                    }
                                    if (atCount > 1) {
                                      return "Use only one '@' symbol.";
                                    }
                                    final parts = email.split('@');
                                    if (parts[0].isEmpty) {
                                      return "Enter a username before '@'.";
                                    }
                                    final domain = parts[1];
                                    if (domain.isEmpty) {
                                      return "Enter a domain after '@'.";
                                    }
                                    if (domain.startsWith('.')) {
                                      return 'Enter a domain name before the dot.';
                                    }
                                    if (!domain.contains('.')) {
                                      return 'Add a domain extension (e.g. .com).';
                                    }
                                    if (domain.endsWith('.')) {
                                      return "Enter an extension after '.'.";
                                    }
                                    if (!RegExp(
                                      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$",
                                    ).hasMatch(email)) {
                                      return 'Check your email address format.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 28),
                                _animatedSendButton(primary, dark),
                              ],
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(
                            'Remember your password? Back to Login',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
