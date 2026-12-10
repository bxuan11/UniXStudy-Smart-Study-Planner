import 'services/exam_notification_navigation.dart';
import 'package:flutter/services.dart';
import 'theme/report_ui.dart';
import 'package:flutter/material.dart';
import 'screens/profile/uni_profile_page.dart';

// Global Theme
import 'theme/app_theme.dart';

// Services
import 'services/auth_service.dart';

// Authentication Screens
import 'screens/auth/login_page.dart';
import 'screens/auth/register_page.dart';
import 'screens/auth/course_onboarding_gate.dart';

// Dashboard
import 'screens/dashboard/dashboard_page.dart';

// Academic Screens
import 'screens/academic/academic_setup_page.dart';
import 'screens/academic/my_courses_page.dart';

// Scores Screens
import 'screens/scores/exam_score_entry_page.dart';

// Planner Screens
import 'screens/planner/study_planner_page.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await UniAppearance.load();
  await Supabase.initialize(
    url: 'https://lbnlaodccufrtythenhb.supabase.co',
    publishableKey: 'sb_publishable_FQpBCXGudj8BgezcuQ9jKg_t8rGdXYa',
  );
  runApp(const UniXStudyApp());
}

class UniXStudyApp extends StatelessWidget {
  const UniXStudyApp({super.key});

  @override
  Widget build(BuildContext context) {
    
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: UniAppearance.mode,
      builder: (context, selectedMode, _) => MaterialApp(
        
        navigatorKey: ExamNotificationNavigation.navigatorKey,
        title: 'UniXStudy',
        debugShowCheckedModeBanner: false,
        
        builder: (context, child) {
          final theme = Theme.of(context);
          final dark = theme.brightness == Brightness.dark;
          final background = theme.scaffoldBackgroundColor;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: background,
              statusBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: dark ? Brightness.dark : Brightness.light,
              systemStatusBarContrastEnforced: false,
            ),
            child: ColoredBox(
              color: background,
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },

        // Global UI Theme
        theme: uniReportTheme(AppTheme.light),
        themeMode: selectedMode,
        darkTheme: uniReportTheme(
          ThemeData(
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF3157C7),
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          ),
        ),

        // Application Routes
        routes: {
          '/login': (context) => const LoginPage(),
          '/register': (context) => const RegisterPage(),
          '/dashboard': (context) => const DashboardPage(),
          '/course-onboarding': (context) => const CourseOnboardingGate(),
          '/academic-setup': (context) => const AcademicSetupPage(),
          '/my-courses': (context) => const MyCoursesPage(),
          '/exam-score-entry': (context) => const ExamScoreEntryPage(),
          '/timetable': (context) => const StudyPlannerPage(),
        },

        // Check login session before navigating
        home: const StartupPage(),
      ),
    );
  }
}

// Startup Page
class StartupPage extends StatefulWidget {
  const StartupPage({super.key});

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    try {
      final valid = await AuthService.hasValidSession();

      if (!mounted) return;

      Navigator.of(
        context,
      ).pushReplacementNamed(valid ? '/course-onboarding' : '/login');
    } catch (_) {
      if (!mounted) return;

      Navigator.of(context).pushReplacementNamed('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
