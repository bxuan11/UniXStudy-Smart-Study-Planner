
import '../auth/forgot_password_page.dart';
import '../../services/fast_api_cache.dart';
import '../../services/auth_service.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../../widgets/app_popup.dart';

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

    Widget item(
      IconData icon,
      String title,
      String subtitle,
      VoidCallback tap,
    ) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: dark ? 0.18 : 0.09),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 21, color: colors.primary),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: colors.primary,
        size: 20,
      ),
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

    void openEditProfile() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ProfileEditPage(
            name: name,
            email: email,
            onAcademicEdit: onAcademicEdit,
            onRefresh: onRefresh,
          ),
        ),
      );
    }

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
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 27,
                          backgroundColor: colors.primary.withValues(
                            alpha: dark ? 0.24 : 0.12,
                          ),
                          child: Text(
                            name.isEmpty ? 'S' : name[0].toUpperCase(),
                            style: TextStyle(
                              color: colors.primary,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (email.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  email,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit Profile',
                          onPressed: openEditProfile,
                          icon: Icon(
                            Icons.edit_outlined,
                            size: 20,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 13),
                    Divider(
                      height: 1,
                      color: colors.outlineVariant.withValues(alpha: 0.65),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.school_outlined,
                          size: 20,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                programme,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Year ${academic?['YearOfStudy'] ?? '—'} · Semester ${academic?['Semester'] ?? '—'}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              section('Account'),
              panel(
                Column(
                  children: [
                    item(
                      Icons.person_outline,
                      'Edit Profile',
                      'Personal information and security',
                      openEditProfile,
                    ),
                    Divider(
                      height: 1,
                      indent: 62,
                      color: colors.outlineVariant,
                    ),
                    item(
                      Icons.notifications_none_rounded,
                      'Notifications',
                      'View your notifications',
                      onNotifications,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              section('Study'),
              panel(
                Column(
                  children: [
                    item(
                      Icons.school_outlined,
                      'Academic Setup',
                      'University, programme and semester',
                      onAcademicEdit,
                    ),
                    Divider(
                      height: 1,
                      indent: 62,
                      color: colors.outlineVariant,
                    ),
                    item(
                      Icons.menu_book_outlined,
                      'My Courses',
                      'Manage your subjects',
                      () => Navigator.pushNamed(context, '/my-courses'),
                    ),
                    Divider(
                      height: 1,
                      indent: 62,
                      color: colors.outlineVariant.withValues(alpha: 0.5),
                    ),
                    item(
                      Icons.calendar_month_outlined,
                      'Study Planner',
                      'Manage your timetable',
                      () => Navigator.pushNamed(context, '/timetable'),
                    ),
                    Divider(
                      height: 1,
                      indent: 62,
                      color: colors.outlineVariant.withValues(alpha: 0.5),
                    ),
                    item(
                      Icons.event_note_outlined,
                      'Exam Countdown',
                      'Exams, reminders and scores',
                      () => Navigator.pushNamed(context, '/exam-score-entry'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              section('Preferences'),
              panel(
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: UniAppearance.mode,
                  builder: (context, mode, _) => item(
                    Icons.palette_outlined,
                    'Appearance',
                    '${mode.name[0].toUpperCase()}${mode.name.substring(1)} mode',
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const _ProfileAppearancePage(),
                      ),
                    ),
                  ),
                ),
              ),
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
  const _ProfileThemeCard({
    required this.mode,
    required this.selected,
    required this.onTap,
  });
  final ThemeMode mode;
  final ThemeMode selected;
  final VoidCallback onTap;

  Widget preview(bool dark) {
    final background = dark ? const Color(0xFF171C30) : const Color(0xFFF5F7FF);
    final block = dark ? const Color(0xFF353D55) : const Color(0xFFDBE2F2);
    final blue = dark ? const Color(0xFF5576C7) : const Color(0xFF6683C9);
    Widget bar(Color c, double h) => Container(
      height: h,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return Container(
      color: background,
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          bar(block, 5),
          const SizedBox(height: 5),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: blue,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(child: bar(block, 12)),
              const SizedBox(width: 3),
              Expanded(child: bar(block, 12)),
            ],
          ),
          const SizedBox(height: 4),
          bar(block, 4),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = mode == selected;
    final label = switch (mode) {
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
      ThemeMode.system => 'System',
    };
    final icon = switch (mode) {
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
      ThemeMode.system => Icons.settings_brightness_outlined,
    };
    final accent = active ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        color: active ? colors.primary.withValues(alpha: 0.08) : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: active ? colors.primary : colors.outlineVariant,
            width: active ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 9, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: mode == ThemeMode.system
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              preview(false),
                              ClipRect(
                                clipper: _ProfileRightHalf(),
                                child: preview(true),
                              ),
                            ],
                          )
                        : preview(mode == ThemeMode.dark),
                  ),
                ),
                const SizedBox(height: 7),
                Icon(icon, color: accent, size: 21),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: active ? colors.primary : colors.onSurface,
                  ),
                ),
                const SizedBox(height: 5),
                Icon(
                  active
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: accent,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileRightHalf extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height);
  @override
  bool shouldReclip(covariant _ProfileRightHalf oldClipper) => false;
}


class _ProfileAppearancePage extends StatelessWidget {
  const _ProfileAppearancePage();
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _ProfileSettingsScaffold(
      title: 'Appearance',
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Choose your theme',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text('Choose how UniXStudy looks on this device.'),
          const SizedBox(height: 22),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: UniAppearance.mode,
            builder: (context, selected, _) {
              Future<void> choose(ThemeMode mode) async {
                try {
                  await UniAppearance.setMode(mode);
                } catch (_) {
                  if (!context.mounted) {
                    return;
                  }
                  AppPopup.show(
                    context,
                    message: 'Unable to save appearance preference.',
                    type: AppPopupType.error,
                  );
                }
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final mode in const [
                    ThemeMode.light,
                    ThemeMode.dark,
                    ThemeMode.system,
                  ]) ...[
                    if (mode != ThemeMode.light) const SizedBox(width: 8),
                    Expanded(
                      child: _ProfileThemeCard(
                        mode: mode,
                        selected: selected,
                        onTap: () => choose(mode),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'System follows your device settings. Your preference is saved on this device.',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileEditPage extends StatefulWidget {
  const _ProfileEditPage({
    required this.name,
    required this.email,
    required this.onAcademicEdit,
    required this.onRefresh,
  });
  final String name;
  final String email;
  final VoidCallback onAcademicEdit;
  final Future<void> Function() onRefresh;
  @override
  State<_ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<_ProfileEditPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) {
      return;
    }
    setState(() => _saving = true);
    try {
      final token = await AuthService.getToken();
      if (token == null) {
        throw Exception('Please sign in again.');
      }
      final response = await http
          .patch(
            Uri.parse('${AuthService.baseUrl}/students/me/name'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'full_name': _name.text.trim()}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        if (response.statusCode == 401) {
          throw Exception('Session expired. Please sign in again.');
        }
        throw Exception(
          'Unable to save your name. Please check your connection or account permissions.',
        );
      }
      FastApiCache.clear();
      try {
        await widget.onRefresh();
      } catch (_) {
        /* Saved on server; next refresh will reload it. */
      }
      if (!mounted) {
        return;
      }
      AppPopup.show(
        context,
        message: 'Profile saved.',
        type: AppPopupType.success,
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      AppPopup.show(
        context,
        message: e.toString().replaceFirst('Exception: ', ''),
        type: AppPopupType.error,
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return _ProfileSettingsScaffold(
      title: 'Edit Profile',
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Center(
              child: CircleAvatar(
                radius: 35,
                backgroundColor: colors.primaryContainer,
                child: Text(
                  widget.name.isEmpty ? 'S' : widget.name[0].toUpperCase(),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Personal Information',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              enabled: !_saving,
              maxLength: 100,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Full Name',
                border: OutlineInputBorder(),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter your full name'
                  : null,
            ),
            const SizedBox(height: 8),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Email Address',
                border: OutlineInputBorder(),
                suffixIcon: Icon(Icons.lock_outline),
              ),
              child: Text(widget.email),
            ),
            const SizedBox(height: 8),
            Text(
              'Your registered email is used to sign in.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Save Changes'),
            ),
            const SizedBox(height: 24),
            Text(
              'Security',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: Icon(Icons.lock_outline, color: colors.primary),
                title: const Text('Change Password'),
                subtitle: const Text(
                  'Verify your email to reset your password',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _saving
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ForgotPasswordPage(),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Academic Information',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.school_outlined, color: colors.primary),
                    title: const Text('Academic Setup'),
                    subtitle: const Text(
                      'University, programme, year and semester',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving ? null : widget.onAcademicEdit,
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: Icon(
                      Icons.menu_book_outlined,
                      color: colors.primary,
                    ),
                    title: const Text('My Courses'),
                    subtitle: const Text('Manage your enrolled courses'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving
                        ? null
                        : () => Navigator.pushNamed(context, '/my-courses'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _ProfileSettingsScaffold extends StatelessWidget {
  const _ProfileSettingsScaffold({required this.title, required this.body});
  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: UniReportPageBody(
      title: Text(
        title,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      ),
      child: SafeArea(top: false, child: body),
    ),
  );
}
