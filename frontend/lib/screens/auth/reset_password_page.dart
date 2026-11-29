import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../theme/auth_ui.dart';

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();

  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  bool _submitted = false;
  bool _isSaving = false;

  @override
  void dispose() {
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  String? _passwordError(String value) {
    final text = value.trim();

    if (text.isEmpty) {
      return 'Please enter a new password.';
    }

    if (unixstudyPasswordLevel(text) < 3) {
      return 'Reach Good (3 bars) to continue.';
    }

    return null;
  }

  String? _confirmPasswordError(String value) {
    final text = value.trim();

    if (text.isEmpty) {
      return 'Please confirm your new password.';
    }

    if (text != _password.text.trim()) {
      return 'Passwords do not match.';
    }

    return null;
  }

  Future<void> _showPopup({
    required String title,
    required String message,
    required bool success,
  }) async {
    if (!mounted) return;

    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = success ? const Color(0xFF5DBB84) : const Color(0xFFE45B67);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'auth-popup',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, _) {
        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xFF161C35) : Colors.white,
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 26,
                        offset: Offset(0, 16),
                      ),
                    ],
                  ),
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
                          success ? Icons.check_rounded : Icons.error_outline,
                          color: accent,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: dark ? Colors.white : const Color(0xFF18213C),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: dark
                              ? const Color(0xFFD8DCF1)
                              : const Color(0xFF66708B),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        height: 56,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF5A54C8), Color(0xFF7E72E8)],
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x365A54C8),
                              blurRadius: 18,
                              offset: Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                          child: const Text(
                            'OK',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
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
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeIn,
        );

        return Opacity(
          opacity: animation.value,
          child: Transform.scale(
            scale: Tween<double>(begin: 0.92, end: 1.0).evaluate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _resetPassword() async {
    FocusScope.of(context).unfocus();

    setState(() {
      _submitted = true;
    });

    final passwordError = _passwordError(_password.text);
    final confirmError = _confirmPasswordError(_confirmPassword.text);

    if (passwordError != null || confirmError != null) {
      setState(() {});
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: _password.text.trim()),
      );

      if (!mounted) return;

      await _showPopup(
        title: 'Password Updated',
        message:
            'Your password has been changed successfully. You can now log in with your new password.',
        success: true,
      );

      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on AuthException catch (e) {
      await _showPopup(
        title: 'Unable to reset password',
        message: e.message,
        success: false,
      );
    } catch (_) {
      await _showPopup(
        title: 'Unable to reset password',
        message: 'Please try again in a moment.',
        success: false,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  InputDecoration _decoration({
    required String label,
    required IconData icon,
    required bool dark,
    required VoidCallback onToggle,
    required bool hidden,
  }) {
    final normalBorder = dark
        ? const Color(0xFF46507A)
        : const Color(0xFFD4DAEE);

    final focusBorder = dark
        ? const Color(0xFF8E88F7)
        : const Color(0xFF6E65D8);

    final errorBorder = const Color(0xFFE0525D);

    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(
        icon,
        size: 22,
        color: dark ? const Color(0xFFE6E9F8) : const Color(0xFF525A78),
      ),
      suffixIcon: IconButton(
        onPressed: onToggle,
        splashRadius: 20,
        icon: Icon(
          hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          color: dark ? const Color(0xFFE6E9F8) : const Color(0xFF525A78),
        ),
      ),
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      filled: true,
      fillColor: dark ? const Color(0xFF1D2542) : const Color(0xFFFFFFFF),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: normalBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: normalBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: focusBorder, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: errorBorder, width: 1.4),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: errorBorder, width: 1.8),
      ),
      labelStyle: TextStyle(
        color: dark ? const Color(0xFFC9CEE6) : const Color(0xFF68708A),
        fontSize: 16,
      ),
      hintStyle: TextStyle(
        color: dark ? const Color(0xFF9EA6C8) : const Color(0xFF9AA3BF),
      ),
      errorStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Theme(
      data: authTheme(context),
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: Colors.transparent,
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? const [
                      Color(0xFF0A1027),
                      Color(0xFF121738),
                      Color(0xFF1B1840),
                    ]
                  : const [
                      Color(0xFFF7F9FF),
                      Color(0xFFF7F5FF),
                      Color(0xFFF3EEFF),
                    ],
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: EdgeInsets.only(
                    left: 24,
                    right: 24,
                    top: 10,
                    bottom: 24 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 34,
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => Navigator.of(context).pop(),
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.arrow_back_ios_new_rounded,
                                    color: dark
                                        ? Colors.white
                                        : const Color(0xFF1A213B),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Reset Password',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: dark
                                      ? Colors.white
                                      : const Color(0xFF1A213B),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 34),
                          Center(
                            child: Container(
                              width: 96,
                              height: 96,
                              decoration: BoxDecoration(
                                color: dark
                                    ? const Color(0x14FFFFFF)
                                    : const Color(0xFFECEBFA),
                                borderRadius: BorderRadius.circular(28),
                              ),
                              child: const Icon(
                                Icons.lock_reset_rounded,
                                size: 48,
                                color: Color(0xFF5F57CB),
                              ),
                            ),
                          ),
                          const SizedBox(height: 28),
                          Center(
                            child: Text(
                              'Create New Password',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: dark
                                    ? Colors.white
                                    : const Color(0xFF18213C),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Center(
                            child: Text(
                              'Enter and confirm your new password.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                color: dark
                                    ? const Color(0xFFD5D9EB)
                                    : const Color(0xFF6C7591),
                              ),
                            ),
                          ),
                          const SizedBox(height: 30),
                          TextFormField(
                            controller: _password,
                            obscureText: _hidePassword,
                            autovalidateMode: _submitted
                                ? AutovalidateMode.always
                                : AutovalidateMode.disabled,
                            validator: (value) => _passwordError(value ?? ''),
                            decoration: _decoration(
                              label: 'New Password',
                              icon: Icons.lock_outline_rounded,
                              dark: dark,
                              hidden: _hidePassword,
                              onToggle: () {
                                setState(() {
                                  _hidePassword = !_hidePassword;
                                });
                              },
                            ),
                          ),
                          const SizedBox(height: 10),
                          AuthPasswordStrength(controller: _password),
                          const SizedBox(height: 6),

                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _confirmPassword,
                            obscureText: _hideConfirmPassword,
                            autovalidateMode: _submitted
                                ? AutovalidateMode.always
                                : AutovalidateMode.disabled,
                            validator: (value) =>
                                _confirmPasswordError(value ?? ''),
                            decoration: _decoration(
                              label: 'Confirm New Password',
                              icon: Icons.lock_outline_rounded,
                              dark: dark,
                              hidden: _hideConfirmPassword,
                              onToggle: () {
                                setState(() {
                                  _hideConfirmPassword = !_hideConfirmPassword;
                                });
                              },
                            ),
                          ),
                          const SizedBox(height: 28),
                          Container(
                            width: double.infinity,
                            height: 58,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(30),
                              gradient: const LinearGradient(
                                colors: [Color(0xFF5A54C8), Color(0xFF7E72E8)],
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x365A54C8),
                                  blurRadius: 18,
                                  offset: Offset(0, 9),
                                ),
                              ],
                            ),
                            child: ElevatedButton(
                              onPressed: _isSaving ? null : _resetPassword,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                disabledBackgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(30),
                                ),
                              ),
                              child: _isSaving
                                  ? const SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      ),
                                    )
                                  : const Text(
                                      'Reset Password',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                      ),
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
      ),
    );
  }
}
