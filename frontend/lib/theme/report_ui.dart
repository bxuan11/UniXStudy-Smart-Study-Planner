import 'package:flutter/services.dart';
// UX_PAGE_ALIGNMENT_V1
import 'package:flutter/material.dart';

// UX_REPORT_UI_V2 — shared presentation only.
ThemeData uniReportTheme(ThemeData base) {
  final dark = base.brightness == Brightness.dark;
  final c = base.colorScheme;
  return base.copyWith(
    // UX_PROFILE_STATUS_V3
    appBarTheme: base.appBarTheme.copyWith(
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: dark ? const Color(0xFF141526) : const Color(0xFFF9F8FD),
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemStatusBarContrastEnforced: false,
      ),
    ),
    scaffoldBackgroundColor: dark ? const Color(0xFF141526) : const Color(0xFFF9F8FD),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: c.onSurface),
      contentTextStyle: base.textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant, height: 1.45),
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      clipBehavior: Clip.antiAlias,
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    datePickerTheme: base.datePickerTheme.copyWith(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    timePickerTheme: base.timePickerTheme.copyWith(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
  );
}

class UniReportPageBody extends StatelessWidget {
  const UniReportPageBody({this.showTitle = true, super.key, required this.title, required this.child,
    this.allowBack = true, this.onBack, this.controls = const [], this.headerActions = const [],});
  final Widget title;
  final Widget child;
  final bool showTitle;
  final bool allowBack;
  final VoidCallback? onBack;
  final List<Widget> controls;
  final List<Widget> headerActions;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showBack = allowBack && (onBack != null || (ModalRoute.of(context)?.canPop ?? false));
    if (!showTitle) return SafeArea(bottom: false, child: child);
    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
          child: Row(children: [
            if (showBack) ...[
              IconButton(tooltip: 'Back', onPressed: onBack ?? () { Navigator.maybePop(context); }, icon: const Icon(Icons.arrow_back_rounded)),
              const SizedBox(width: 4),
            ],
            Expanded(child: DefaultTextStyle.merge(
              style: theme.textTheme.headlineSmall!.copyWith(fontWeight: FontWeight.w800, color: theme.colorScheme.onSurface),
              child: title,
            )),
            ...headerActions,
          ]),
        ),
        if (controls.isNotEmpty)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Wrap(spacing: 8, children: controls)),
        Expanded(child: child),
      ]),
    );
  }
}

class UniReportSkeleton extends StatelessWidget {
  const UniReportSkeleton({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final fill = dark ? const Color(0xFF48465C) : const Color(0xFFE6E2F0);
    Widget block(double h, [double? w]) => Container(height: h, width: w,
      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(9)));
    if (compact) return Semantics(label: 'Loading', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(18, 150), const SizedBox(height: 12), block(12), const SizedBox(height: 10), block(12, 110)]));
    return Semantics(label: 'Loading', child: ListView(
      physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(18),
      children: [
        for (var i = 0; i < 4; i++)
          Container(margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(20), border: Border.all(color: theme.dividerColor)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              block(20, 150), const SizedBox(height: 14), block(12),
              const SizedBox(height: 10), block(12, 110),
            ])),
      ],
    ));
  }
}

class UniPullRefresh extends StatefulWidget {
  const UniPullRefresh({super.key, required this.onRefresh, required this.child, this.color});
  final Future<void> Function() onRefresh;
  final Widget child;
  final Color? color; // compatibility with existing planner call
  @override
  State<UniPullRefresh> createState() => _UniPullRefreshState();
}
class _UniPullRefreshState extends State<UniPullRefresh> {
  bool _refreshing = false;
  Future<void> _run() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try { await widget.onRefresh(); }
    finally { if (mounted) setState(() => _refreshing = false); }
  }
  @override
  Widget build(BuildContext context) => Stack(children: [
    Positioned.fill(child: RefreshIndicator.noSpinner(onRefresh: _run, child: widget.child)),
    if (_refreshing) Positioned.fill(child: ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: const UniReportSkeleton(),
    )),
  ]);
}
