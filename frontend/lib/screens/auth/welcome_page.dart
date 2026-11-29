import 'package:flutter/material.dart';

// UNIXSTUDY_WELCOME_V1
class WelcomePage extends StatelessWidget {
  final VoidCallback onGetStarted;

  const WelcomePage({super.key, required this.onGetStarted});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF111422) : const Color(0xFFF8F9FD),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Column(
              children: [
                Expanded(
                  flex: 5,
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: dark
                            ? [
                                const Color(0xFF15192D),
                                const Color(0xFF27264B),
                                const Color(0xFF171829),
                              ]
                            : [
                                const Color(0xFFE7F0FF),
                                const Color(0xFFF5F3FF),
                                const Color(0xFFECE5FA),
                              ],
                      ),
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(52),
                        bottomRight: Radius.circular(52),
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Image.asset(
                          dark
                              ? 'assets/images/unixstudy_logo.png'
                              : 'assets/images/unixstudy_logo_light.png',
                          width: 285,
                          height: 180,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (context, error, stackTrace) {
                            return Text(
                              'UniXStudy',
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: scheme.onSurface,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 20,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Column(
                          children: [
                            Text(
                              'Plan smarter.\nStudy better.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 27,
                                height: 1.3,
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Your study schedule, academic goals '
                              'and progress, all in one place.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            onPressed: onGetStarted,
                            style: FilledButton.styleFrom(
                              backgroundColor: dark
                                  ? const Color(0xFF7873C8)
                                  : const Color(0xFF5753A5),
                              foregroundColor: Colors.white,
                              elevation: 3,
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.arrow_forward_rounded),
                            label: const Text(
                              'Get Started',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
