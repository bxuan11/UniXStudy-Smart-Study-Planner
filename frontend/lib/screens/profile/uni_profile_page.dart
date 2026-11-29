// UX_PAGE_ALIGNMENT_V1
import '../../widgets/app_popup.dart';
// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/unixstudy_ui.dart';

class UniAppearance {
  static final mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('unixstudy_theme_mode') ?? 'system';

    mode.value = switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  static Future<void> setMode(ThemeMode value) async {
    mode.value = value;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('unixstudy_theme_mode', value.name);
  }
}

class UniProfilePage extends StatelessWidget {
  final bool embedded;
  final Map<String, dynamic> student;
  final Map<String, dynamic>? academic;
  final String programme;
  final VoidCallback onLogout;
  final VoidCallback onBack;
  final VoidCallback onAcademicEdit;
  final Future<void> Function() onRefresh;
  final VoidCallback onNotifications;

  const UniProfilePage({
    super.key,
    this.embedded = false,
    required this.student,
    required this.academic,
    required this.programme,
    required this.onLogout,
    required this.onBack,
    required this.onAcademicEdit,
    required this.onRefresh,
    required this.onNotifications,
  });

  // UX_PROFILE_PREVIEWS_V1
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = student['FullName']?.toString() ?? 'Student';
    final email = student['Email']?.toString() ?? '';
    final dark = theme.brightness == Brightness.dark;

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 9),
      child: UniSectionHeader(title: title),
    );

    Widget item(IconData icon, String title, String subtitle, VoidCallback tap) =>
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          leading: Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: dark ? 0.18 : 0.09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 21, color: colors.primary),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          trailing: Icon(Icons.chevron_right_rounded, color: colors.primary, size: 20),
          onTap: tap,
        );

    Widget panel(Widget child) => Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: child,
    );

    return Scaffold(
      body: UniReportPageBody(
        title: const Text('My Profile'),
        allowBack: !embedded,
        onBack: onBack,
        child: UniPullRefresh(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
            children: [
              // UX_PROFILE_STATUS_V3
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.primary.withValues(alpha: dark ? 0.18 : 0.09),
                      colors.surface,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    CircleAvatar(
                      radius: 27,
                      backgroundColor: colors.primary.withValues(alpha: dark ? 0.24 : 0.12),
                      child: Text(name.isEmpty ? 'S' : name[0].toUpperCase(),
                        style: TextStyle(color: colors.primary, fontSize: 24, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(email, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                      ],
                    ])),
                    IconButton(
                      tooltip: 'Edit Academic Profile',
                      onPressed: onAcademicEdit,
                      icon: Icon(Icons.edit_outlined, size: 20, color: colors.primary),
                    ),
                  ]),
                  const SizedBox(height: 13),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.school_outlined, size: 20, color: colors.primary),
                    const SizedBox(width: 9),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(programme, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      Text('Year ${academic?['YearOfStudy'] ?? '—'} · Semester ${academic?['Semester'] ?? '—'}',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                    ])),
                  ]),
                ]),
              ),
              const SizedBox(height: 16),
              section('Account'),
              panel(item(Icons.notifications_none_rounded, 'Notifications', 'Alerts and study reminders', onNotifications)),
              const SizedBox(height: 16),
              section('Appearance'),
              ValueListenableBuilder<ThemeMode>(
                valueListenable: UniAppearance.mode,
                builder: (context, selected, _) {
                  Future<void> choose(ThemeMode mode) async {
                    if (selected == mode) return;
                    try {
                      await UniAppearance.setMode(mode);
                      if (!context.mounted) return;
                      AppPopup.show(context, message: 'Appearance saved.', type: AppPopupType.success);
                    } catch (_) {
                      if (!context.mounted) return;
                      AppPopup.show(context, message: 'Unable to save appearance preference.', type: AppPopupType.error);
                    }
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _ProfileThemeCard(mode: ThemeMode.light, selected: selected, onTap: () => choose(ThemeMode.light))),
                      const SizedBox(width: 8),
                      Expanded(child: _ProfileThemeCard(mode: ThemeMode.dark, selected: selected, onTap: () => choose(ThemeMode.dark))),
                      const SizedBox(width: 8),
                      Expanded(child: _ProfileThemeCard(mode: ThemeMode.system, selected: selected, onTap: () => choose(ThemeMode.system))),
                    ]),
                    const SizedBox(height: 10),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.info_outline_rounded, size: 15, color: colors.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(child: Text(
                        'Currently using ${Theme.of(context).brightness == Brightness.dark ? 'dark' : 'light'} mode. Saved on this device.',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      )),
                    ]),
                  ]);
                },
              ),
              const SizedBox(height: 16),
              section('Study'),
              panel(Column(children: [
                item(Icons.menu_book_outlined, 'My Courses', 'Manage your subjects', () => Navigator.pushNamed(context, '/my-courses')),
                Divider(height: 1, indent: 62, color: colors.outlineVariant.withValues(alpha: 0.5)),
                item(Icons.calendar_month_outlined, 'Study Planner', 'Manage your timetable', () => Navigator.pushNamed(context, '/timetable')),
                Divider(height: 1, indent: 62, color: colors.outlineVariant.withValues(alpha: 0.5)),
                item(Icons.event_note_outlined, 'Exam Countdown', 'Exams, reminders and scores', () => Navigator.pushNamed(context, '/exam-score-entry')),
              ])),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onLogout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Log Out'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.error,
                  side: BorderSide(color: colors.error.withValues(alpha: 0.35)),
                  minimumSize: const Size.fromHeight(46),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileThemeCard extends StatelessWidget {
  const _ProfileThemeCard({required this.mode, required this.selected, required this.onTap});
  final ThemeMode mode;
  final ThemeMode selected;
  final VoidCallback onTap;

  Widget preview(bool dark) {
    final background = dark ? const Color(0xFF171C30) : const Color(0xFFF5F7FF);
    final block = dark ? const Color(0xFF353D55) : const Color(0xFFDBE2F2);
    final blue = dark ? const Color(0xFF5576C7) : const Color(0xFF6683C9);
    Widget bar(Color c, double h) => Container(height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)));
    return Container(
      color: background,
      padding: const EdgeInsets.all(6),
      child: Column(children: [
        bar(block, 5), const SizedBox(height: 5),
        Expanded(child: Container(decoration: BoxDecoration(color: blue, borderRadius: BorderRadius.circular(5)))),
        const SizedBox(height: 5),
        Row(children: [Expanded(child: bar(block, 12)), const SizedBox(width: 3), Expanded(child: bar(block, 12))]),
        const SizedBox(height: 4), bar(block, 4),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = mode == selected;
    final label = switch (mode) { ThemeMode.light => 'Light', ThemeMode.dark => 'Dark', ThemeMode.system => 'System' };
    final icon = switch (mode) { ThemeMode.light => Icons.light_mode_outlined, ThemeMode.dark => Icons.dark_mode_outlined, ThemeMode.system => Icons.settings_brightness_outlined };
    final accent = active ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      button: true, selected: active,
      child: Material(
        color: active ? colors.primary.withValues(alpha: 0.08) : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: active ? colors.primary : colors.outlineVariant, width: active ? 1.6 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 9, 8, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  height: 52, width: double.infinity,
                  child: mode == ThemeMode.system
                    ? Stack(fit: StackFit.expand, children: [preview(false), ClipRect(clipper: _ProfileRightHalf(), child: preview(true))])
                    : preview(mode == ThemeMode.dark),
                ),
              ),
              const SizedBox(height: 7),
              Icon(icon, color: accent, size: 21),
              const SizedBox(height: 5),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: active ? colors.primary : colors.onSurface)),
              const SizedBox(height: 5),
              Icon(active ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: accent, size: 18),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ProfileRightHalf extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) => Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height);
  @override
  bool shouldReclip(covariant _ProfileRightHalf oldClipper) => false;
}
