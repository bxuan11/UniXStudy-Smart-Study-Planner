
import 'package:flutter/material.dart';
import '../services/auth_service.dart';

class SessionLoginAction extends StatelessWidget {
  const SessionLoginAction({super.key, required this.error, this.fallback});
  final Object? error;
  final Widget? fallback;
  static bool _navigating = false;

  static bool requiredFor(Object? error) {
    final text = error?.toString().toLowerCase() ?? '';
    return RegExp(
      r'please (?:log\s*in|sign\s*in) again|'
      r'(?:login |auth(?:entication)? )?session (?:has )?(?:expired|is no longer valid)|'
      r'\bunauthori[sz]ed\b|\b401\b|'
      r'jwt (?:has )?expired|expired jwt|invalid jwt|'
      r'(?:access |refresh )?token (?:has )?expired|'
      r'invalid (?:access |refresh )?token|login session missing|'
      r'(?:missing|no) (?:access |refresh |auth )?token',
    ).hasMatch(text);
  }

  static Future<void> go(BuildContext context) async {
    if (!context.mounted || _navigating) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    _navigating = true;
    try {
      await AuthService.logout();
      if (!navigator.mounted) return;
      messenger?.clearSnackBars();
      navigator.pushNamedAndRemoveUntil('/login', (route) => false);
    } catch (_) {
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to clear your login session. Please try again.',
            ),
          ),
        );
      }
    } finally {
      _navigating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!requiredFor(error)) return fallback ?? const SizedBox.shrink();
    return FilledButton(
      onPressed: () => go(context),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text('Back to Login')),
          SizedBox(width: 8),
          Icon(Icons.arrow_forward_rounded, size: 18),
        ],
      ),
    );
  }
}
