

import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import '../../services/fast_api_cache.dart';
import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/enrollment_service.dart';
import '../academic/my_courses_page.dart';

// use actual server data, not a device-wide flag.
class CourseOnboardingGate extends StatefulWidget {
  const CourseOnboardingGate({super.key});
  @override
  State<CourseOnboardingGate> createState() => _CourseOnboardingGateState();
}

class _CourseOnboardingGateState extends State<CourseOnboardingGate> {
  bool _selectCourses = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => _error = null);
    try {
      
      FastApiCache.clear();
      final courses = await EnrollmentService.myEnrollments();
      debugPrint('[ONBOARDING] Enrolled courses: ${courses.length}');
      if (!mounted) return;
      if (courses.isEmpty) {
        setState(() => _selectCourses = true);
      } else {
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/dashboard', (_) => false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_selectCourses) return const MyCoursesPage(onboarding: true);
    return Scaffold(
      body: UniReportPageBody(
        title: const Text('Academic Setup'),
        allowBack: false,
        controls: [],
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _error == null
                ? const UniReportSkeleton(compact: true)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      SessionLoginAction(
                        error: _error,
                        fallback: FilledButton(
                          onPressed: _check,
                          child: const Text('Retry'),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await AuthService.logout();
                          if (!context.mounted) return;
                          Navigator.of(
                            context,
                          ).pushNamedAndRemoveUntil('/login', (_) => false);
                        },
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
