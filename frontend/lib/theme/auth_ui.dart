import 'package:flutter/material.dart';

// AUTH_REDESIGN_V1
const authNavy = Color(0xFF101B3D);

ThemeData authTheme(BuildContext context) {
  final base = Theme.of(context);
  final dark = base.brightness == Brightness.dark;
  final border = dark ? const Color(0xFF414865) : const Color(0xFFDCE2F1);
  final fill = dark ? const Color(0xFF22273A) : Colors.white;

  return base.copyWith(
    scaffoldBackgroundColor: dark
        ? const Color(0xFF10121D)
        : const Color(0xFFF5F7FE),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 19, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(23),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(23),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(23),
        borderSide: const BorderSide(color: Color(0xFF668CFF), width: 2),
      ),
    ),
  );
}

BoxDecoration authBackground(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;

  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? [
              const Color(0xFF111522),
              const Color(0xFF191B34),
              const Color(0xFF211A38),
            ]
          : [
              const Color(0xFFE5F0FF),
              const Color(0xFFF9FAFF),
              const Color(0xFFF1E6FC),
            ],
    ),
  );
}

// AUTH_TABS_DARK_CONTRAST_V2

// AUTH_SLIDING_TOGGLE_V1
class AuthTabs extends StatefulWidget {
  final bool loginSelected;

  const AuthTabs({super.key, required this.loginSelected});

  @override
  State<AuthTabs> createState() => _AuthTabsState();
}

class _AuthTabsState extends State<AuthTabs> {
  late bool _selectedLogin;
  bool _switching = false;
  double _dragDistance = 0;

  @override
  void initState() {
    super.initState();
    _selectedLogin = widget.loginSelected;
  }

  @override
  void didUpdateWidget(covariant AuthTabs oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.loginSelected != widget.loginSelected) {
      _selectedLogin = widget.loginSelected;
    }
  }

  Future<void> _select(bool login) async {
    if (_switching || _selectedLogin == login) return;

    setState(() {
      _switching = true;
      _selectedLogin = login;
    });

    // Show the sliding animation before opening the next page.
    await Future<void>.delayed(const Duration(milliseconds: 150));

    if (!mounted) return;

    Navigator.of(context).pushReplacementNamed(login ? '/login' : '/register');
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    final outer = dark ? const Color(0xFF24283C) : const Color(0xFFE9EAF5);

    final outline = dark ? const Color(0xFF626784) : const Color(0xFFCBD0E7);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        _dragDistance = 0;
      },
      onHorizontalDragUpdate: (details) {
        _dragDistance += details.delta.dx;
      },
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;

        if (_dragDistance < -25 || velocity < -350) {
          _select(false);
        } else if (_dragDistance > 25 || velocity > 350) {
          _select(true);
        }
      },
      child: Container(
        height: 44,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: outer,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: outline, width: 1),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedAlign(
              alignment: _selectedLogin
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeInOutCubic,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: dark
                          ? [const Color(0xFF676CB8), const Color(0xFF9582D4)]
                          : [const Color(0xFF494D91), const Color(0xFF7770BC)],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: dark
                          ? const Color(0xFFB5ABEC)
                          : const Color(0xFF8F87CD),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(
                          0xFF8174CD,
                        ).withValues(alpha: dark ? 0.24 : 0.14),
                        blurRadius: 9,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(28),
                    onTap: () => _select(true),
                    child: Center(
                      child: Text(
                        'Login',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _selectedLogin
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _selectedLogin
                              ? Colors.white
                              : dark
                              ? const Color(0xFFE2E5F6)
                              : const Color(0xFF535B76),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(28),
                    onTap: () => _select(false),
                    child: Center(
                      child: Text(
                        'Register',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: !_selectedLogin
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: !_selectedLogin
                              ? Colors.white
                              : dark
                              ? const Color(0xFFE2E5F6)
                              : const Color(0xFF535B76),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AuthBrand extends StatelessWidget {
  const AuthBrand({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Image.asset(
        // UNIXSTUDY_DUAL_LOGO_V1
        Theme.of(context).brightness == Brightness.dark
            ? 'assets/images/unixstudy_logo.png'
            : 'assets/images/unixstudy_logo_light.png',
        width: 265,
        height: 145,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (context, error, stackTrace) {
          return Text(
            'UniXStudy',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          );
        },
      ),
    );
  }
}

// UNIXSTUDY_PASSWORD_GOOD_V1
// The registration validator and strength bar use the same rule.
int unixstudyPasswordLevel(String password) {
  if (password.isEmpty) return 0;

  var score = 0;

  if (password.length >= 8) score++;
  if (RegExp(r'[a-z]').hasMatch(password) &&
      RegExp(r'[A-Z]').hasMatch(password)) {
    score++;
  }
  if (RegExp(r'[0-9]').hasMatch(password)) score++;
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;

  return score;
}

class AuthPasswordStrength extends StatelessWidget {
  final TextEditingController controller;

  const AuthPasswordStrength({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final level = unixstudyPasswordLevel(value.text);

        final color = level <= 1
            ? const Color(0xFFE35B60)
            : level == 2
            ? const Color(0xFFE5A246)
            : level == 3
            ? const Color(0xFF4995DD)
            : const Color(0xFF2CB88C);

        final label = value.text.isEmpty
            ? 'Enter a password'
            : level <= 1
            ? 'Weak'
            : level == 2
            ? 'Fair'
            : level == 3
            ? 'Good'
            : 'Strong';

        return Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    Expanded(
                      child: Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: i < level
                              ? color
                              : Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    if (i < 3) const SizedBox(width: 5),
                  ],
                  const SizedBox(width: 10),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: value.text.isEmpty
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Use uppercase, lowercase, numbers & symbols.',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
