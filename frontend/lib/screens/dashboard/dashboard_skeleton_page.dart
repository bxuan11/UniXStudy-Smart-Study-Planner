import 'dart:async';
import 'package:flutter/material.dart';

class DashboardSkeletonPage extends StatefulWidget {
  const DashboardSkeletonPage({super.key});

  @override
  State<DashboardSkeletonPage> createState() => _DashboardSkeletonPageState();
}

class _DashboardSkeletonPageState extends State<DashboardSkeletonPage>
    with SingleTickerProviderStateMixin {
  bool _visible = false;
  Timer? _timer;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();

    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
      lowerBound: 0.45,
      upperBound: 1.0,
    )..repeat(reverse: true);

    _timer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Widget _block(double height, {double? width, double radius = 10}) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF55516F) : const Color(0xFFDCD9EB),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  Widget _metric() {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Expanded(
      child: Container(
        height: 122,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF302D47) : const Color(0xFFF0EDFC),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _block(26, width: 26),
            const Spacer(),
            _block(19, width: 45),
            const SizedBox(height: 9),
            _block(10, width: 65),
          ],
        ),
      ),
    );
  }

  Widget _panel({required double height, bool title = true}) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title) ...[_block(17, width: 145), const SizedBox(height: 14)],
        Container(
          height: height,
          width: double.infinity,
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF29283D) : Colors.white,
            border: Border.all(
              color: dark ? const Color(0xFF3D3A53) : const Color(0xFFEAE7F2),
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _block(13, width: 190),
              const SizedBox(height: 16),
              _block(9, radius: 20),
              const SizedBox(height: 12),
              _block(10, width: 130),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF141526) : const Color(0xFFF9F8FD),
      body: SafeArea(
        child: !_visible
            ? const SizedBox.expand()
            : AnimatedBuilder(
                animation: _pulse,
                builder: (context, child) =>
                    Opacity(opacity: _pulse.value, child: child),
                child: ListView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    Container(
                      height: 192,
                      padding: const EdgeInsets.all(19),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: dark
                              ? const [Color(0xFF292642), Color(0xFF353052)]
                              : const [Color(0xFFEDEAFF), Color(0xFFFFF0F3)],
                        ),
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _block(10, width: 140),
                          const SizedBox(height: 23),
                          _block(28, width: 175),
                          const SizedBox(height: 13),
                          _block(11, width: 230),
                          const Spacer(),
                          _block(11, width: 170),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _metric(),
                        const SizedBox(width: 9),
                        _metric(),
                        const SizedBox(width: 9),
                        _metric(),
                      ],
                    ),
                    const SizedBox(height: 29),
                    _panel(height: 105),
                    const SizedBox(height: 27),
                    _panel(height: 112),
                    const SizedBox(height: 27),
                    _panel(height: 112),
                    const SizedBox(height: 27),
                    _block(17, width: 130),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _metric(),
                        const SizedBox(width: 12),
                        _metric(),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
