

import '../../widgets/uni_page_guide.dart';


import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/academic_service.dart';
import '../../services/auth_service.dart';
import '../../services/enrollment_service.dart';
import '../scores/course_assessment_scores_page.dart';
import '../../theme/app_colors.dart';
import '../../services/fast_api_cache.dart';

class MyCoursesPage extends StatefulWidget {
  const MyCoursesPage({super.key, this.onboarding = false});

  final bool onboarding;

  @override
  State<MyCoursesPage> createState() => _MyCoursesPageState();
}

class _MyCoursesPageState extends State<MyCoursesPage> {
  BuildContext get _spotlightContext => context;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  Map<String, dynamic>? _profile;
  List<Map<String, dynamic>> _officialCourses = [];
  List<Map<String, dynamic>> _customCourses = [];
  List<Map<String, dynamic>> _enrolledCourses = [];
  
  int _tab = 0;
  String _search = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    UniPageGuide.dispose(context);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      await UniPageGuide.first(context, UniGuide.courses);
    });
    if (widget.onboarding) _tab = 1;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      FastApiCache.clear();
      final profile = await AcademicService.getProfile().timeout(
        const Duration(seconds: 12),
      );

      List<Map<String, dynamic>> official = [];
      List<Map<String, dynamic>> custom = [];
      List<Map<String, dynamic>> enrolled = [];

      if (profile != null) {
        final year = (profile['YearOfStudy'] as num).toInt();
        final semester = (profile['Semester'] as num).toInt();
        final results = await Future.wait<dynamic>([
          AcademicService.myCourses(year: year, semester: semester),
          EnrollmentService.myEnrollments(),
          EnrollmentService.availableCourses(includeOutline: true),
        ]).timeout(const Duration(seconds: 20));
        custom = results[0] as List<Map<String, dynamic>>;
        enrolled = results[1] as List<Map<String, dynamic>>;
        official = results[2] as List<Map<String, dynamic>>;
      }

      if (!mounted) return;

      setState(() {
        _profile = profile;
        _officialCourses = official.where((row) => !_isMpuCourse(row)).toList();
        _customCourses = custom;
        _enrolledCourses = enrolled;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;

    final messenger = AppPopup.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.error : null,
      ),
    );
  }

  Future<void> _editCourse([
    Map<String, dynamic>? course,
    String? suggestedName,
  ]) async {
    if (_profile == null || _saving) return;
    if (course == null && _tab != 2) {
      _switchCourseTab(2);
    }

    // The dialog owns its controllers and disposes them
    // only when Flutter removes the dialog widget.
    final values = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CourseFormDialog(
        course: course,
        onboarding: widget.onboarding,
        suggestedName: suggestedName,
      ),
    );

    if (!mounted || values == null) return;

    final profile = _profile;
    if (profile == null) return;

    setState(() => _saving = true);

    try {
      final year = (profile['YearOfStudy'] as num).toInt();
      final semester = (profile['Semester'] as num).toInt();

      if (course == null) {
        await AcademicService.addCourse(
          code: values['code'] as String,
          name: values['name'] as String,
          credits: values['credits'] as int,
          courseType: values['courseType'] as String,
          studyType: values['studyType'] as String,
          year: year,
          semester: semester,
        );
      } else {
        await AcademicService.updateCourse(
          courseId: (course['CustomCourseID'] as num).toInt(),
          code: values['code'] as String,
          name: values['name'] as String,
          credits: values['credits'] as int,
          courseType: values['courseType'] as String,
          studyType: values['studyType'] as String,
          year: year,
          semester: semester,
        );
      }

      if (!mounted) return;

      _showMessage(
        course == null
            ? 'Custom course added successfully'
            : 'Course updated successfully',
      );

      if (course == null && mounted) setState(() => _tab = 2);
      await _load();
      // The saved custom row now carries its real enrolment ID.
      if (course == null &&
          values['enterScores'] == true &&
          mounted &&
          !widget.onboarding) {
        Map<String, dynamic>? created;
        for (final row in _customCourses) {
          if (row['CourseCode']?.toString() == values['code']?.toString()) {
            created = row;
            break;
          }
        }
        final id = int.tryParse(created?['StudentCourseID']?.toString() ?? '');
        if (id != null) {
          final details = [
            values['courseType'],
            values['studyType'],
            'Custom',
          ].join(' · ');
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => CourseAssessmentScoresPage(
                studentCourseId: id,
                courseName: values['name'] as String,
                courseDetails: details,
              ),
            ),
          );
        } else {
          _showMessage(
            'Course saved. Refresh My Courses to open its assessment scores.',
          );
        }
      }
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _deleteCourse(Map<String, dynamic> course) async {
    if (_saving) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Course?'),
        content: Text('Delete ${course['CourseName']} from your courses?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    setState(() => _saving = true);

    try {
      await AcademicService.deleteCourse(
        (course['CustomCourseID'] as num).toInt(),
      );

      if (!mounted) return;

      _showMessage('Course deleted successfully');
      await _load();
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  bool _isMpuCourse(Map<String, dynamic> course) =>
      course['CourseType']?.toString().trim().toUpperCase() == 'MPU' ||
      (course['CourseCode']?.toString() ?? '').trim().toUpperCase().startsWith(
        'MPU',
      );

  
  Future<void> _enrollOfficial(Map<String, dynamic> course) async {
    if (_saving || _profile == null) return;
    final courseId = (course['CourseID'] as num?)?.toInt();
    final needsOutline = courseId == null;
    final year = (_profile!['YearOfStudy'] as num).toInt();
    final semester = (_profile!['Semester'] as num).toInt();
    final semesterLabel = 'Year $year Semester $semester';
    final name = course['CourseName']?.toString() ?? '';
    final officialType = course['CourseType']?.toString();
    String? category = ['Core', 'Elective'].contains(officialType)
        ? officialType
        : null;
    String attempt = 'Normal';
    final knownCode = course['CourseCode']?.toString().trim() ?? '';
    final knownCredits = course['CreditHours'];
    
    
    final code = knownCode;
    String credits = knownCredits?.toString() ?? '';
    final hasCode = code.isNotEmpty;
    final hasCredits = credits.isNotEmpty;
    final canEditCredits = needsOutline && !hasCredits;
    bool validCredits() {
      final value = int.tryParse(credits.trim());
      return value != null && value >= 0 && value <= 30;
    }

    bool canConfirm() => category != null && validCredits();
    final selection = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final theme = Theme.of(ctx);
          final scheme = theme.colorScheme;
          final dark = theme.brightness == Brightness.dark;
          Widget choiceRow(
            List<String> values,
            String? current,
            ValueChanged<String> onSelect,
          ) {
            return Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: dark
                    ? scheme.surfaceContainerHighest
                    : const Color(0xFFE8EDF7),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  for (final value in values)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Semantics(
                          selected: value == current,
                          button: true,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(22),
                              onTap: () => onSelect(value),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                alignment: Alignment.center,
                                constraints: const BoxConstraints(
                                  minHeight: 44,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: current == value
                                      ? const Color(0xFF3157C7)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: Text(
                                  value,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: current == value
                                        ? Colors.white
                                        : scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          }

          void confirm(bool enterScores) => Navigator.pop(ctx, <String, String>{
            'category': category!,
            'attempt': attempt,
            'code': code.trim(),
            'credits': credits.trim(),
            'scores': enterScores ? 'yes' : 'no',
          });
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                0,
                24,
                20 + MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Select Course',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: dark
                          ? const Color(0xFF233E79)
                          : const Color(0xFF284DB7),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.school_outlined,
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    initialValue: credits,
                    readOnly: !canEditCredits,
                    keyboardType: TextInputType.number,
                    onChanged: (value) => update(() => credits = value),
                    decoration: InputDecoration(
                      labelText: 'Credit Hours',
                      hintText: 'Enter credit hours',
                      helperText: canEditCredits
                          ? 'Enter your course credits.'
                          : null,
                      errorText: credits.trim().isNotEmpty && !validCredits()
                          ? 'Enter a whole number from 0 to 30'
                          : null,
                      filled: true,
                      fillColor: dark
                          ? scheme.surfaceContainerHighest
                          : const Color(0xFFF4F7FA),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'Course Type',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  choiceRow(
                    ['Core', 'Elective'],
                    category,
                    (value) => update(() => category = value),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Study Type',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  choiceRow(
                    ['Normal', 'Resit', 'Repeat'],
                    attempt,
                    (value) => update(() => attempt = value),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: const Color(0xFF3157C7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: canConfirm() ? () => confirm(true) : null,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: const Text('Confirm & Enter Scores'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: scheme.secondaryContainer,
                      foregroundColor: scheme.onSecondaryContainer,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: canConfirm() ? () => confirm(false) : null,
                    icon: const Icon(Icons.schedule_outlined),
                    label: const Text('Confirm & Enter Scores Later'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: scheme.error),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (selection == null || !mounted) return;
    setState(() => _saving = true);
    int? newId;

    try {
      final dynamic result;
      if (needsOutline) {
        result = await EnrollmentService.request(
          'POST',
          '/enrollment/official-outline-enrollment',
          body: {
            'course_name': name,
            'course_code': hasCode ? selection['code'] : null,
            'credit_hours': int.tryParse(selection['credits'] ?? ''),
            'enrollment_type': selection['category'],
            'study_type': selection['attempt'],
          },
        );
      } else {
        result = await EnrollmentService.request(
          'POST',
          '/enrollment/my-courses',
          body: {
            'course_id': courseId,
            'semester': semesterLabel,
            'enrollment_type': selection['category'],
            'study_type': selection['attempt'],
          },
        );
      }

      newId = result is Map
          ? int.tryParse(result['StudentCourseID'].toString())
          : null;
      if (!mounted) return;
      _switchCourseTab(0);
      _showMessage('Course enrolled successfully');
      await _load();
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''), error: true);
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted || selection['scores'] != 'yes') return;
    final enrolledId = newId;
    if (enrolledId == null) {
      _showMessage('Open My Courses to manage assessment scores.', error: true);
      return;
    }
    final details = "${selection['category']} · ${selection['attempt']}";
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CourseAssessmentScoresPage(
          studentCourseId: enrolledId,
          courseName: name,
          courseDetails: details,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _removeEnrollment(Map<String, dynamic> enrollment) async {
    final custom = _customForEnrollment(enrollment);
    if (custom != null) {
      await _deleteCourse(custom);
      return;
    }

    if (_saving) return;
    final id = (enrollment['StudentCourseID'] as num?)?.toInt();
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove enrolled course?'),
        content: const Text(
          'This will remove your enrollment. Courses with assessment scores cannot be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await EnrollmentService.deleteEnrollment(id);
      if (!mounted) return;
      _showMessage('Enrollment removed');
      await _load();
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // compact enrolment management only.
  
  
  Future<void> _editEnrolledCourse(
    Map<String, dynamic> enrollment,
    Map<String, dynamic> course,
    String name,
  ) async {
    final id = int.tryParse(enrollment['StudentCourseID']?.toString() ?? '');
    if (id == null || _saving || !mounted) {
      return;
    }
    final custom = _customForEnrollment(enrollment);
    if (custom != null) {
      await _editCourse(custom);
      return;
    }
    final initialCredit =
        enrollment['CreditHoursOverride'] ?? course['CreditHours'];
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _EnrolledMetadataEditor(
        name: name,
        credit: initialCredit?.toString() ?? '',
        category:
            enrollment['CourseType']?.toString() ??
            enrollment['EnrollmentType']?.toString(),
        attempt: enrollment['StudyType']?.toString(),
        onSave: (credit, category, attempt) async {
          await EnrollmentService.request(
            'PATCH',
            '/enrollment/my-courses/$id/details',
            body: {
              'credit_hours': credit,
              'course_type': category,
              'study_type': attempt,
            },
          );
        },
      ),
    );
    if (!mounted || saved != true) {
      return;
    }
    _showMessage('Course updated successfully');
    await _load();
    if (!mounted) {
      return;
    }
    for (final fresh in _enrolledCourses) {
      if (fresh['StudentCourseID']?.toString() == id.toString()) {
        final raw = fresh['Course'];
        final current = raw is Map ? Map<String, dynamic>.from(raw) : course;
        await _showEnrolledCourseDetails(
          fresh,
          current,
          current['CourseName']?.toString() ?? name,
          EnrollmentService.enrollmentLabel(fresh),
        );
        return;
      }
    }
  }

  Future<void> _showEnrolledCourseDetails(
    Map<String, dynamic> enrollment,
    Map<String, dynamic> course,
    String name,
    String details,
  ) async {
    if (_saving || !mounted) return;
    final custom = _customForEnrollment(enrollment);
    final studentCourseId = int.tryParse(
      enrollment['StudentCourseID']?.toString() ?? '',
    );
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      
      showDragHandle: false,
      enableDrag: false,
      isDismissible: false,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        final credit =
            enrollment['CreditHoursOverride'] ?? course['CreditHours'];

        return SafeArea(
          top: false,
          child: FractionallySizedBox(
            heightFactor: 0.92,
            child: CourseDetailsSheetNavigator(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Course Details',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.school_outlined,
                          color: scheme.onPrimaryContainer,
                          size: 26,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                details,
                                style: TextStyle(
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                              if (credit != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '$credit credits',
                                  style: TextStyle(
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (studentCourseId != null)
                          IconButton(
                            
                            alignment: Alignment.topRight,
                            padding: const EdgeInsets.only(top: 2, right: 2),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            tooltip: 'Edit Course',
                            onPressed: () =>
                                Navigator.pop(sheetContext, 'editCourse'),
                            icon: const Icon(Icons.edit_outlined),
                            color: scheme.onPrimaryContainer,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  Text(
                    'Record your quiz, coursework and midterm results when available.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (!widget.onboarding && studentCourseId != null)
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: CourseAssessmentScoresPanel(
                          studentCourseId: studentCourseId,
                          courseName: name,
                          onCloseSheet: () => Navigator.pop(sheetContext),
                        ),
                      ),
                    )
                  else if (widget.onboarding)
                    const Text(
                      'You can enter assessment scores after completing setup.',
                    )
                  else
                    const Text(
                      'Assessment scores are unavailable for this enrolment.',
                    ),
                  const SizedBox(height: 10),
                  if (!widget.onboarding && studentCourseId != null)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(sheetContext, 'scores'),
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Open full assessment scores'),
                    ),
                  const Divider(height: 28),

                  TextButton.icon(
                    onPressed: () => Navigator.pop(sheetContext, 'remove'),
                    icon: Icon(
                      Icons.remove_circle_outline,
                      color: scheme.error,
                    ),
                    label: Text(
                      'Remove enrolment',
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == 'editCourse') {
      if (custom != null) {
        await _editCourse(custom);
      } else {
        await _editEnrolledCourse(enrollment, course, name);
      }
    } else if (action == 'remove') {
      await _removeEnrollment(enrollment);
    } else if (action == 'scores' &&
        !widget.onboarding &&
        studentCourseId != null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => CourseAssessmentScoresPage(
            studentCourseId: studentCourseId,
            courseName: name,
            courseDetails: details,
          ),
        ),
      );
    }
  }

  String _customCardMetadata(Map<String, dynamic> custom) {
    final category = custom['CourseType']?.toString() ?? '';
    final attempt = custom['StudyType']?.toString() ?? '';
    return [
      if (category == 'Core' || category == 'Elective')
        category
      else
        'Unclassified',
      if (attempt == 'Normal' || attempt == 'Resit' || attempt == 'Repeat')
        attempt
      else
        'Not specified',
      'Custom',
    ].join(' · ');
  }

  Future<void> _openCustomCardDetails(Map<String, dynamic> custom) async {
    if (_saving || !mounted) {
      return;
    }
    if (_linkedCustomEnrollment(custom) != null) {
      await _openCustomDetails(custom);
      return;
    }
    // A stale/missing enrolment response must not change the card's appearance.
    // Refresh using the existing loader; do not fabricate a StudentCourseID.
    final key = custom['CustomCourseID']?.toString();
    await _load();
    if (!mounted) {
      return;
    }
    Map<String, dynamic>? fresh;
    for (final row in _customCourses) {
      if (key != null && row['CustomCourseID']?.toString() == key) {
        fresh = row;
        break;
      }
    }
    if (fresh == null) {
      _showMessage(
        'Course could not be refreshed. Please try again.',
        error: true,
      );
      return;
    }
    final current = fresh;
    if (_linkedCustomEnrollment(current) != null) {
      await _openCustomDetails(current);
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Course Details',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                current['CourseName']?.toString() ?? 'Custom course',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
              Text(_customCardMetadata(current)),
              const SizedBox(height: 12),
              const Text(
                'The study enrolment could not be loaded. Refresh your courses to access assessment scores.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(sheetContext, 'edit'),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit Course'),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pop(sheetContext, 'delete'),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete Course'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) {
      return;
    }
    if (action == 'edit') {
      await _editCourse(current);
    } else if (action == 'delete') {
      await _deleteCourse(current);
    }
  }

  Widget _enrolledCard(
    Map<String, dynamic> enrollment, {
    Map<String, dynamic>? customOverride,
  }) {
    
    final custom = customOverride ?? _customForEnrollment(enrollment);
    final raw = enrollment['Course'];
    final course = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final name =
        custom?['CourseName']?.toString() ??
        course['CourseName']?.toString() ??
        'Course ${enrollment['CourseID']}';
    

    final details = custom == null
        ? EnrollmentService.enrollmentLabel(enrollment)
        : _customCardMetadata(custom);
    final hint = widget.onboarding
        ? 'View course details'
        : 'View details & scores';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        dense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFF16A34A).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.check_circle_rounded,
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF86EFAC)
                : const Color(0xFF15803D),
            size: 25,
          ),
        ),
        title: Text(name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(details),
            const SizedBox(height: 4),
            Text(
              hint,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
        onTap: _saving
            ? null
            : () async {
                if (custom != null) {
                  await _openCustomCardDetails(custom);
                } else {
                  await _showEnrolledCourseDetails(
                    enrollment,
                    course,
                    name,
                    details,
                  );
                }
              },
        trailing: Icon(
          Icons.chevron_right,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  int? _masterId(Map<String, dynamic> row) =>
      int.tryParse(row['CourseID']?.toString() ?? '');

  String get _currentSemester =>
      "Year ${_profile?['YearOfStudy']} Semester ${_profile?['Semester']}";

  Set<int> get _enrolledMasterIds => _enrolledCourses
      .where(
        (row) =>
            row['Semester']?.toString().trim().toLowerCase() ==
            _currentSemester.toLowerCase(),
      )
      .map(_masterId)
      .whereType<int>()
      .toSet();

  String _normalName(dynamic value) => (value?.toString() ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '');

  bool _matches(Map<String, dynamic> course) {
    final query = _search.trim().toLowerCase();
    return query.isEmpty ||
        ['CourseName', 'CourseCode'].any(
          (key) =>
              (course[key]?.toString() ?? '').toLowerCase().contains(query),
        );
  }

  bool _matchesEnrollment(Map<String, dynamic> row) {
    final raw = row['Course'];
    return _matches(raw is Map ? Map<String, dynamic>.from(raw) : row);
  }

  
  // 0: not selected, 1: all, 2: selected. Sorting is local only.
  int _availableFilter = 0;
  bool _availableDescending = false;

  List<Map<String, dynamic>> get _visibleAvailable {
    final rows = _officialCourses.where((course) {
      if (_tab == 1 && !_matches(course)) return false;
      if (_availableFilter == 1) return true;
      final selected = _isAvailableCourseSelected(course);
      return _availableFilter == 2 ? selected : !selected;
    }).toList();
    rows.sort((a, b) {
      final byName = (a['CourseName']?.toString() ?? '')
          .toLowerCase()
          .compareTo((b['CourseName']?.toString() ?? '').toLowerCase());
      final byCode = (a['CourseCode']?.toString() ?? '')
          .toLowerCase()
          .compareTo((b['CourseCode']?.toString() ?? '').toLowerCase());
      final result = byName == 0 ? byCode : byName;
      return _availableDescending ? -result : result;
    });
    return rows;
  }

  
  
  final Map<int, int> _personalCourseFilter = {0: 0, 2: 0};
  final Map<int, bool> _personalCourseDescending = {0: false, 2: false};

  
  String? _customEnrolmentKey(Map<String, dynamic> row) =>
      row['StudentCourseID']?.toString();

  Map<String, dynamic>? _linkedCustomEnrollment(Map<String, dynamic> custom) {
    final key = _customEnrolmentKey(custom);
    if (key == null) {
      return null;
    }
    for (final row in _enrolledCourses) {
      if (_customEnrolmentKey(row) == key) {
        return row;
      }
    }
    return null;
  }

  Map<String, dynamic>? _customForEnrollment(Map<String, dynamic> enrollment) {
    final key = _customEnrolmentKey(enrollment);
    if (key == null) {
      return null;
    }
    for (final custom in _customCourses) {
      if (_customEnrolmentKey(custom) == key) {
        return custom;
      }
    }
    return null;
  }

  Future<void> _openCustomDetails(Map<String, dynamic> custom) async {
    final enrollment = _linkedCustomEnrollment(custom);
    if (enrollment == null) {
      await _editCourse(custom);
      return;
    }
    final raw = enrollment['Course'];
    final course = raw is Map ? Map<String, dynamic>.from(raw) : custom;
    final details = [
      custom['CourseType'] ?? 'Unclassified',
      custom['StudyType'] ?? 'Not specified',
      'Custom',
    ].join(' · ');
    await _showEnrolledCourseDetails(
      enrollment,
      course,
      custom['CourseName']?.toString() ?? 'Custom course',
      details,
    );
  }

  String _personalCourseName(Map<String, dynamic> row) {
    final nested = row['Course'];
    return (nested is Map ? nested['CourseName'] : row['CourseName'])
            ?.toString()
            .trim()
            .toLowerCase() ??
        '';
  }

  String _personalCourseCategory(Map<String, dynamic> row) {
    final nested = row['Course'];
    for (final value in [
      row['CourseType'],
      row['EnrollmentType'],
      if (nested is Map) nested['CourseType'],
    ]) {
      final label = value?.toString().trim().toLowerCase();
      if (label == 'core') {
        return 'core';
      }
      if (label == 'elective') {
        return 'elective';
      }
    }
    return 'unclassified';
  }

  List<Map<String, dynamic>> _visiblePersonalCourses(int tab) {
    final filter = _personalCourseFilter[tab] ?? 0;
    final descending = _personalCourseDescending[tab] ?? false;
    final rows =
        <Map<String, dynamic>>[
          if (tab == 0)
            ..._enrolledCourses.where(
              (row) => _customForEnrollment(row) == null,
            ),
          ..._customCourses,
        ].where((row) {
          if (_tab == tab && !_matchesEnrollment(row)) {
            return false;
          }
          return filter == 0 ||
              _personalCourseCategory(row) ==
                  ['all', 'core', 'elective'][filter];
        }).toList();
    rows.sort((a, b) {
      final comparison = _personalCourseName(
        a,
      ).compareTo(_personalCourseName(b));
      return descending ? -comparison : comparison;
    });
    return rows;
  }

  int _courseFilterForTab(int tab) =>
      tab == 1 ? _availableFilter : (_personalCourseFilter[tab] ?? 0);

  bool _courseDescendingForTab(int tab) => tab == 1
      ? _availableDescending
      : (_personalCourseDescending[tab] ?? false);

  int _courseResultCount(int tab) =>
      tab == 1 ? _visibleAvailable.length : _visiblePersonalCourses(tab).length;

  List<String> _courseFilterOptions(int tab) => tab == 1
      ? ['Not selected', 'All', 'Selected']
      : ['All', 'Core', 'Elective'];

  Widget _personalFilterEmpty() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
      child: Column(
        children: [
          Icon(
            Icons.filter_list_off_rounded,
            size: 36,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          const Text('No courses match this filter.'),
          TextButton(
            onPressed: () => setState(() {
              _personalCourseFilter[_tab] = 0;
              _searchController.clear();
              _search = '';
            }),
            child: const Text('Clear filters'),
          ),
        ],
      ),
    );
  }

  
  Future<void> _showCompactCourseFilters() async {
    FocusScope.of(context).unfocus();
    final tab = _tab;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, update) {
          final theme = Theme.of(ctx);
          final scheme = theme.colorScheme;
          final options = _courseFilterOptions(tab);
          void change({int? filter, bool? descending, bool reset = false}) {
            if (!mounted) {
              return;
            }
            setState(() {
              if (tab == 1) {
                _availableFilter = reset ? 0 : (filter ?? _availableFilter);
                _availableDescending = reset
                    ? false
                    : (descending ?? _availableDescending);
              } else {
                _personalCourseFilter[tab] = reset
                    ? 0
                    : (filter ?? _courseFilterForTab(tab));
                _personalCourseDescending[tab] = reset
                    ? false
                    : (descending ?? _courseDescendingForTab(tab));
              }
              if (reset) {
                _searchController.clear();
                _search = '';
              }
            });
            update(() {});
          }

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Filter & Sort',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => change(reset: true),
                        child: const Text('Reset'),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tab == 1 ? 'Show' : 'Course Type',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    children: [
                      for (int i = 0; i < options.length; i++)
                        ChoiceChip(
                          label: Text(options[i]),
                          selected: _courseFilterForTab(tab) == i,
                          onSelected: (_) => change(filter: i),
                          showCheckmark: false,
                          selectedColor: scheme.primaryContainer,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Sort by name', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('A–Z'),
                        selected: !_courseDescendingForTab(tab),
                        onSelected: (_) => change(descending: false),
                        showCheckmark: false,
                        selectedColor: scheme.primaryContainer,
                      ),
                      ChoiceChip(
                        label: const Text('Z–A'),
                        selected: _courseDescendingForTab(tab),
                        onSelected: (_) => change(descending: true),
                        showCheckmark: false,
                        selectedColor: scheme.primaryContainer,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_courseResultCount(tab)} results',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _courseSearchTools() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _search = value),
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  hintText: 'Search courses',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _search.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _search = '');
                          },
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 42,
                    minHeight: 48,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                tooltip: 'Filter & Sort',
                icon: Icon(
                  Icons.tune_rounded,
                  color: scheme.onPrimaryContainer,
                ),
                onPressed: _showCompactCourseFilters,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          "${_courseFilterOptions(_tab)[_courseFilterForTab(_tab)]} · ${_courseDescendingForTab(_tab) ? 'Z–A' : 'A–Z'}",
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  bool _isAvailableCourseSelected(Map<String, dynamic> course) {
    final id = _masterId(course);
    final customAdded =
        id == null &&
        _customCourses.any(
          (row) =>
              _normalName(row['CourseName']) ==
              _normalName(course['CourseName']),
        );
    final enrolled = id != null
        ? _enrolledMasterIds.contains(id)
        : _enrolledCourses.any((row) {
            final nested = row['Course'];
            return row['Semester']?.toString().trim().toLowerCase() ==
                    _currentSemester.toLowerCase() &&
                nested is Map &&
                _normalName(nested['CourseName']) ==
                    _normalName(course['CourseName']);
          });
    return enrolled || customAdded;
  }

  Widget _availableCard(Map<String, dynamic> course) {
    final id = _masterId(course);
    final isSelected = _isAvailableCourseSelected(course);
    final subtitle = id == null
        ? 'Programme course'
        : [
            if (course['CreditHours'] != null)
              "${course['CreditHours']} credits",
            course['CourseType'],
          ].where((v) => v != null && v.toString().isNotEmpty).join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        dense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: _courseSelectionTileIcon(
          Icon(
            Icons.school_outlined,
            size: 21,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        title: Text(
          course['CourseName']?.toString() ?? '',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        subtitle: Text(subtitle),
        trailing: isSelected
            ? Icon(
                Icons.check_circle_outline,
                color: Theme.of(context).colorScheme.primary,
              )
            : TextButton(
                onPressed: _saving ? null : () => _enrollOfficial(course),
                child: const Text('Select'),
              ),
      ),
    );
  }

  Widget _courseCard(Map<String, dynamic> course, {required bool isCustom}) {
    // A linked custom course is an enrolled course: use the same tile.
    // Keep the original fallback (including edit/delete) if the link is absent.
    if (isCustom) {
      final linked = _linkedCustomEnrollment(course);
      return _enrolledCard(
        linked ?? <String, dynamic>{},
        customOverride: course,
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        onTap: !isCustom || _saving ? null : () => _openCustomDetails(course),

        dense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: _courseSelectionTileIcon(
          Icon(isCustom ? Icons.edit_note : Icons.school_outlined),
        ),
        title: Text(course['CourseName']?.toString() ?? ''),
        subtitle: Text(
          [
            "${course['CreditHours'] ?? ''} credits",
            if (isCustom) 'Custom',
            if (isCustom && _customEnrolmentKey(course) != null)
              'View details & scores',
            if (course['CourseType'] != null) course['CourseType'].toString(),
            if (course['StudyType'] != null) course['StudyType'].toString(),
            if (!isCustom && course['CourseType'] == null) 'Official',
          ].join(' · '),
        ),
        trailing: isCustom
            ? PopupMenuButton<String>(
                enabled: !_saving,
                onSelected: (action) {
                  if (action == 'edit') {
                    _editCourse(course);
                  } else if (action == 'delete') {
                    _deleteCourse(course);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar:
          widget.onboarding && MediaQuery.viewInsetsOf(context).bottom == 0
          ? SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed:
                    _loading ||
                        _saving ||
                        _error != null ||
                        _enrolledCourses.isEmpty
                    ? null
                    : () => Navigator.of(
                        context,
                      ).pushNamedAndRemoveUntil('/dashboard', (_) => false),
                child: const Text('Continue to Dashboard'),
              ),
            )
          : null,

      body: UniReportPageBody(
        title: Text(
          widget.onboarding ? 'Select Your Courses' : 'Course Selection',
        ),
        allowBack: !widget.onboarding,
        headerActions: [UniPageGuide.button(context, UniGuide.courses)],
        controls: [
          if (widget.onboarding)
            TextButton.icon(
              onPressed: _saving
                  ? null
                  : () async {
                      await AuthService.logout();
                      if (!context.mounted) return;
                      Navigator.of(
                        context,
                      ).pushNamedAndRemoveUntil('/login', (_) => false);
                    },
              icon: const Icon(Icons.logout, size: 17),
              label: const Text('Sign out'),
            ),
        ],
        child: _saving
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('Saving course...'),
                  ],
                ),
              )
            : _loading
            ? const UniReportSkeleton()
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      SessionLoginAction(
                        error: _error,
                        fallback: FilledButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : _profile == null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Please complete Academic Setup first.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () async {
                        await Navigator.pushNamed(context, '/academic-setup');
                        if (mounted) {
                          await _load();
                        }
                      },
                      child: const Text('Academic Setup'),
                    ),
                  ],
                ),
              )
            : _courseBody(),
      ),
    );
  }

  
  void _switchCourseTab(int index) {
    FocusScope.of(context).unfocus();
    _searchController.clear();
    setState(() {
      _tab = index;
      _search = '';
    });
  }

  
  
  Widget _courseSelectionHero(String university, String programme) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shortMatch = RegExp(
      r'^Information Technology\s*\((.+)\)$',
      caseSensitive: false,
    ).firstMatch(programme);
    final displayProgramme = shortMatch?.group(1) ?? programme;
    // Preserve full official names in an accessible tooltip, not in a tall header.
    return Tooltip(
      message: '$programme\n$university',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF233E79) : const Color(0xFF284DB7),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayProgramme,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    university ==
                            'Tunku Abdul Rahman University of Management and Technology'
                        ? 'TAR UMT'
                        : university,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFE1E9FF),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    "Year ${_profile?['YearOfStudy']} · Semester ${_profile?['Semester']}",
                    style: const TextStyle(
                      color: Color(0xFFE1E9FF),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0x22FFFFFF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.school_outlined,
                color: Colors.white,
                size: 23,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _courseSelectionTabs(List<int> counts) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final activeColor = dark
        ? const Color(0xFF526FB4)
        : const Color(0xFF4863A9);
    const labels = ['My Courses', 'Available', 'Custom'];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: dark
            ? theme.colorScheme.surfaceContainerHighest
            : const Color(0xFFE5EAF5),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Row(
        children: List.generate(3, (i) {
          final active = _tab == i;
          final ink = active
              ? Colors.white
              : (dark ? theme.colorScheme.onSurface : const Color(0xFF405C96));
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                selected: active,
                button: true,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  constraints: const BoxConstraints(minHeight: 46),
                  decoration: BoxDecoration(
                    color: active ? activeColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: activeColor.withValues(alpha: 0.22),
                              blurRadius: 9,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : const [],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () {
                        if (_tab != i) {
                          _switchCourseTab(i);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${labels[i]} (${counts[i]})',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                color: ink,
                                fontSize: 12,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _courseSelectionTileIcon(Widget icon) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.primary.withAlpha(22),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(child: icon),
    );
  }

  Widget _courseBody() {
    final profile = _profile!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final university =
        (profile['UniversityName'] ??
                profile['CustomUniversity'] ??
                'University')
            .toString();
    final programme =
        (profile['ProgrammeName'] ??
                profile['CustomProgramme'] ??
                'Selected programme')
            .toString();
    final items = _tab == 1 ? _visibleAvailable : _visiblePersonalCourses(_tab);
    
    return UniPullRefresh(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.courses,
                    'hero',
                    _courseSelectionHero(university, programme),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.courses,
                    'tabs',
                    _courseSelectionTabs([
                      _visiblePersonalCourses(0).length,
                      _visibleAvailable.length,
                      _visiblePersonalCourses(2).length,
                    ]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.courses,
                    'search',
                    _courseSearchTools(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                  child: UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.courses,
                    'add',
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            [
                              'My Courses',
                              'Available Courses',
                              'Custom Courses',
                            ][_tab],
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        if (_tab == 0)
                          TextButton.icon(
                            onPressed: () => _switchCourseTab(1),
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('Add Courses'),
                          )
                        else
                          TextButton.icon(
                            onPressed: () => _editCourse(),
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('Add Custom Course'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                if (items.isEmpty) {
                  if (_tab != 1 && _courseFilterForTab(_tab) != 0) {
                    return _personalFilterEmpty();
                  }
                  final searching = _search.trim().isNotEmpty;
                  final message = searching
                      ? 'No matching courses.'
                      : [
                          'No courses selected yet. Browse your programme to get started.',
                          _officialCourses.isEmpty
                              ? 'Official course data for this programme is not available in the catalogue yet.'
                              : 'No courses match this filter. Change the filter to see more courses.',
                          'You have not added any custom courses yet.',
                        ][_tab];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 30,
                      horizontal: 12,
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.school_outlined,
                          size: 38,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 10),
                        if (!searching && _tab == 0)
                          FilledButton.icon(
                            onPressed: () => _switchCourseTab(1),
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 18,
                            ),
                            iconAlignment: IconAlignment.end,
                            label: const Text('Browse Available Courses'),
                          ),
                      ],
                    ),
                  );
                }
                final row = items[index];
                if (_tab == 1) {
                  return UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.courses,
                    'courseCard',
                    _availableCard(row),
                    enabled: index == 0,
                  );
                }
                if (_tab == 2 || row['CustomCourseID'] != null) {
                  return UniPageGuide.target(
                    _spotlightContext,
                    UniGuide.courses,
                    'courseCard',
                    _courseCard(row, isCustom: true),
                    enabled: index == 0,
                  );
                }
                return UniPageGuide.target(
                  _spotlightContext,
                  UniGuide.courses,
                  'courseCard',
                  _enrolledCard(row),
                  enabled: index == 0,
                );
              }, childCount: items.isEmpty ? 1 : items.length),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.onboarding &&
                    _enrolledCourses.isEmpty &&
                    _customCourses.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'Refresh your courses or edit a custom course to complete its study enrolment.',
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Separate stateful dialog prevents controllers being disposed
// while the dialog's exit animation is still running.
class _CourseFormDialog extends StatefulWidget {
  final bool onboarding;
  final Map<String, dynamic>? course;

  final String? suggestedName;

  const _CourseFormDialog({
    this.onboarding = false,
    this.course,
    this.suggestedName,
  });

  @override
  State<_CourseFormDialog> createState() => _CourseFormDialogState();
}

class _CourseFormDialogState extends State<_CourseFormDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _credits;

  
  String? _customCategory;
  String _customAttempt = 'Normal';

  Widget _customChoices(
    List<String> values,
    String? selected,
    ValueChanged<String> onSelect,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? scheme.surfaceContainerHighest : const Color(0xFFE8EDF7),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (final value in values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Semantics(
                  selected: value == selected,
                  button: true,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => onSelect(value),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: value == selected
                              ? const Color(0xFF3157C7)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Text(
                          value,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: value == selected
                                    ? Colors.white
                                    : scheme.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final category = widget.course?['CourseType']?.toString();
    _customCategory = ['Core', 'Elective'].contains(category) ? category : null;
    final attempt = widget.course?['StudyType']?.toString();
    _customAttempt = ['Normal', 'Resit', 'Repeat'].contains(attempt)
        ? attempt!
        : 'Normal';

    _code = TextEditingController(
      text: widget.course?['CourseCode']?.toString() ?? '',
    );

    _name = TextEditingController(
      text:
          widget.course?['CourseName']?.toString() ??
          widget.suggestedName ??
          '',
    );

    _credits = TextEditingController(
      text: widget.course?['CreditHours']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _credits.dispose();
    super.dispose();
  }

  void _submit({bool enterScores = false}) {
    if (_customCategory == null) {
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    Navigator.of(context).pop({
      'code': _code.text.trim().isNotEmpty
          ? _code.text.trim()
          : 'UX-CUSTOM-${DateTime.now().microsecondsSinceEpoch}',
      'name': _name.text.trim(),
      'credits': int.parse(_credits.text.trim()),
      'courseType': _customCategory!,
      'studyType': _customAttempt,
      'enterScores': enterScores,
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    InputDecoration field(String label, IconData icon, String hint) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: Icon(icon),
          filled: true,
          fillColor: dark
              ? scheme.surfaceContainerHighest
              : const Color(0xFFF4F7FA),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: scheme.outlineVariant),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.course == null
                            ? 'Add Custom Course'
                            : 'Edit Custom Course',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: field(
                    'Course Name',
                    Icons.school_outlined,
                    'Enter course name',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Enter course name';
                    }
                    if (value.trim().length > 200) {
                      return 'Maximum 200 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _credits,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  decoration: field(
                    'Credit Hours',
                    Icons.numbers,
                    'Enter credit hours',
                  ),
                  validator: (value) {
                    final number = int.tryParse(value?.trim() ?? '');
                    if (number == null || number < 1 || number > 30) {
                      return 'Enter a number from 1 to 30';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 18),
                Text(
                  'Course Type',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                _customChoices(
                  ['Core', 'Elective'],
                  _customCategory,
                  (value) => setState(() => _customCategory = value),
                ),
                const SizedBox(height: 18),
                Text(
                  'Study Type',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                _customChoices(
                  ['Normal', 'Resit', 'Repeat'],
                  _customAttempt,
                  (value) => setState(() => _customAttempt = value),
                ),
                const SizedBox(height: 20),
                if (widget.course == null && !widget.onboarding) ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: const Color(0xFF3157C7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _customCategory == null
                        ? null
                        : () => _submit(enterScores: true),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Confirm & Enter Scores'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: scheme.secondaryContainer,
                      foregroundColor: scheme.onSecondaryContainer,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _customCategory == null ? null : () => _submit(),
                    icon: const Icon(Icons.schedule),
                    label: const Text('Confirm & Enter Scores Later'),
                  ),
                ] else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: const Color(0xFF3157C7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _customCategory == null ? null : () => _submit(),
                    icon: Icon(widget.course == null ? Icons.add : Icons.check),
                    label: Text(
                      widget.course == null ? 'Add Course' : 'Save Changes',
                    ),
                  ),

                TextButton(
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// dedicated editor for personal enrolment metadata.
class _EnrolledMetadataEditor extends StatefulWidget {
  const _EnrolledMetadataEditor({
    required this.name,
    required this.credit,
    required this.category,
    required this.attempt,
    required this.onSave,
  });
  final String name;
  final String credit;
  final String? category;
  final String? attempt;
  final Future<void> Function(int, String, String) onSave;
  @override
  State<_EnrolledMetadataEditor> createState() =>
      _EnrolledMetadataEditorState();
}

class _EnrolledMetadataEditorState extends State<_EnrolledMetadataEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _credit;
  String? _category;
  late String _attempt;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _credit = TextEditingController(text: widget.credit);
    _category = ['Core', 'Elective'].contains(widget.category)
        ? widget.category
        : null;
    _attempt = ['Normal', 'Resit', 'Repeat'].contains(widget.attempt)
        ? widget.attempt!
        : 'Normal';
  }

  @override
  void dispose() {
    _credit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final category = _category;
    if (_busy || category == null || !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(int.parse(_credit.text.trim()), category, _attempt);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget choices(
      List<String> options,
      String? selected,
      ValueChanged<String> change,
    ) {
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(32),
        ),
        child: Row(
          children: [
            for (final option in options)
              Expanded(
                child: Semantics(
                  selected: selected == option,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(28),
                    onTap: _busy ? null : () => change(option),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      alignment: Alignment.center,
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: selected == option
                            ? const Color(0xFF3157C7)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Text(
                        option,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: selected == option
                              ? Colors.white
                              : scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            22,
            0,
            22,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Edit Course',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    widget.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _credit,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Credit Hours',
                    filled: true,
                    fillColor: scheme.surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  validator: (value) {
                    final number = int.tryParse(value?.trim() ?? '');
                    return number == null || number < 1 || number > 30
                        ? 'Enter 1 to 30 credit hours'
                        : null;
                  },
                ),
                const SizedBox(height: 20),
                Text('Course Type', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                choices(
                  ['Core', 'Elective'],
                  _category,
                  (value) => setState(() => _category = value),
                ),
                const SizedBox(height: 20),
                Text('Study Type', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                choices(
                  ['Normal', 'Resit', 'Repeat'],
                  _attempt,
                  (value) => setState(() => _attempt = value),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: scheme.error)),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed:
                      _busy ||
                          _category == null ||
                          (int.tryParse(_credit.text.trim()) ?? 0) < 1 ||
                          (int.tryParse(_credit.text.trim()) ?? 31) > 30
                      ? null
                      : _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    backgroundColor: const Color(0xFF3157C7),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(_busy ? 'Saving...' : 'Save Changes'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
