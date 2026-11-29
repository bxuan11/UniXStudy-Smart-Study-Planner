// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/academic_service.dart';
import '../../services/auth_service.dart';
import '../../services/enrollment_service.dart';
import '../scores/course_assessment_scores_page.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';

class MyCoursesPage extends StatefulWidget {
  const MyCoursesPage({super.key, this.onboarding = false});

  final bool onboarding;

  @override
  State<MyCoursesPage> createState() => _MyCoursesPageState();
}

class _MyCoursesPageState extends State<MyCoursesPage> {
  bool _loading = true;
  bool _saving = false;
  String? _error;

  Map<String, dynamic>? _profile;
  List<Map<String, dynamic>> _officialCourses = [];
  List<Map<String, dynamic>> _customCourses = [];
  List<Map<String, dynamic>> _enrolledCourses = [];
  List<Map<String, dynamic>> _availableCourses = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final profile = await AcademicService.getProfile().timeout(
        const Duration(seconds: 12),
      );

      List<Map<String, dynamic>> official = [];
      List<Map<String, dynamic>> custom = [];
      List<Map<String, dynamic>> enrolled = [];
      List<Map<String, dynamic>> available = [];

      if (profile != null) {
        final year = (profile['YearOfStudy'] as num).toInt();
        final semester = (profile['Semester'] as num).toInt();
        final programmeId = profile['ProgrammeID'] as int?;
        final version = profile['CurriculumVersion']?.toString();

        final hasOfficial =
            programmeId != null && version != null && version.trim().isNotEmpty;

        // Fetch all independent datasets concurrently.
        final results = await Future.wait<dynamic>([
          AcademicService.myCourses(year: year, semester: semester),
          EnrollmentService.myEnrollments(),
          EnrollmentService.availableCourses(),
          if (hasOfficial)
            AcademicService.semesterCourses(
              programmeId: programmeId,
              curriculumVersion: version,
              year: year,
              semester: semester,
            ),
        ]).timeout(const Duration(seconds: 15));

        custom = results[0] as List<Map<String, dynamic>>;
        enrolled = results[1] as List<Map<String, dynamic>>;
        available = results[2] as List<Map<String, dynamic>>;

        if (hasOfficial) {
          official = results[3] as List<Map<String, dynamic>>;
        }
      }

      if (!mounted) return;

      setState(() {
        _profile = profile;
        final excludedIds = official
            .where(_isMpuCourse)
            .map((row) => row['CourseID'])
            .toSet();
        _officialCourses = official.where((row) => !_isMpuCourse(row)).toList();
        _customCourses = custom;
        _enrolledCourses = enrolled;
        _availableCourses = available
            .where(
              (row) =>
                  !_isMpuCourse(row) && !excludedIds.contains(row['CourseID']),
            )
            .toList();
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

  Future<void> _editCourse([Map<String, dynamic>? course]) async {
    if (_profile == null || _saving) return;

    // The dialog owns its controllers and disposes them
    // only when Flutter removes the dialog widget.
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CourseFormDialog(course: course),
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
          year: year,
          semester: semester,
        );
      } else {
        await AcademicService.updateCourse(
          courseId: (course['CustomCourseID'] as num).toInt(),
          code: values['code'] as String,
          name: values['name'] as String,
          credits: values['credits'] as int,
          year: year,
          semester: semester,
        );
      }

      if (!mounted) return;

      _showMessage(
        course == null
            ? 'Course added successfully'
            : 'Course updated successfully',
      );

      await _load();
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
    if (courseId == null) {
      _showMessage(
        'This course is not in the Course master list yet.',
        error: true,
      );
      return;
    }
    final year = (_profile!['YearOfStudy'] as num).toInt();
    final semester = (_profile!['Semester'] as num).toInt();
    final semesterLabel = 'Year $year Semester $semester';
    final matching = _officialCourses.where(
      (row) => row['CourseID'] == courseId,
    );
    final officialType =
        (course['CourseType'] ??
                (matching.isEmpty ? null : matching.first['CourseType']))
            ?.toString();
    String? category = ['Core', 'Elective'].contains(officialType)
        ? officialType
        : null;
    String attempt = 'Normal';
    final selection = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Select course details'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(course['CourseName']?.toString() ?? ''),
                const SizedBox(height: 16),
                const Text('Course Type'),
                DropdownButton<String>(
                  isExpanded: true,
                  hint: const Text('Select course type'),
                  value: category,
                  items: ['Core', 'Elective']
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) => update(() => category = value),
                ),
                const SizedBox(height: 12),
                const Text('Study Type'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: attempt,
                  items: ['Normal', 'Resit', 'Repeat']
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) update(() => attempt = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: category == null
                  ? null
                  : () => Navigator.pop(ctx, <String, String>{
                      'category': category!,
                      'attempt': attempt,
                    }),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    if (selection == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await EnrollmentService.enroll(
        courseId: courseId,
        semester: semesterLabel,
        enrollmentType: selection['category']!,
        studyType: selection['attempt']!,
      );
      if (!mounted) return;
      _showMessage('Course enrolled successfully');
      await _load();
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeEnrollment(Map<String, dynamic> enrollment) async {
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

  // UX_COURSE_EXAM_SEPARATION_V1: compact enrolment management only.
  Widget _enrolledCard(Map<String, dynamic> enrollment) {
    final raw = enrollment['Course'];
    final course = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final name =
        course['CourseName']?.toString() ?? 'Course ${enrollment['CourseID']}';
    final details =
        '${course['CourseCode'] ?? ''} · '
        '${EnrollmentService.enrollmentLabel(enrollment)}';
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.check_circle_outline,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(name),
        subtitle: Text(details),
        trailing: PopupMenuButton<String>(
          tooltip: 'Course actions',
          enabled: !_saving,
          onSelected: (action) async {
            if (action == 'remove') {
              await _removeEnrollment(enrollment);
            } else if (action == 'scores' && !widget.onboarding) {
              await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => CourseAssessmentScoresPage(
                    studentCourseId: (enrollment['StudentCourseID'] as num)
                        .toInt(),
                    courseName: name,
                    courseDetails: details,
                  ),
                ),
              );
            }
          },
          itemBuilder: (_) => [
            if (!widget.onboarding)
              const PopupMenuItem(
                value: 'scores',
                child: Text('Manage assessment scores'),
              ),
            const PopupMenuItem(
              value: 'remove',
              child: Text('Remove enrollment'),
            ),
          ],
        ),
      ),
    );
  }

  // A course belongs to one selection section at a time. Unlinked official
  // courses stay visible; existing custom-course functions are untouched.
  int? _masterId(Map<String, dynamic> row) =>
      int.tryParse(row['CourseID']?.toString() ?? '');

  Set<int> get _enrolledMasterIds =>
      _enrolledCourses.map(_masterId).whereType<int>().toSet();

  List<Map<String, dynamic>> get _selectableProgrammeCourses {
    final enrolled = _enrolledMasterIds;
    final seen = <int>{};
    return _officialCourses.where((row) {
      final id = _masterId(row);
      return id == null || (!enrolled.contains(id) && seen.add(id));
    }).toList();
  }

  List<Map<String, dynamic>> get _otherMasterCourses {
    final excluded = _enrolledMasterIds
      ..addAll(_officialCourses.map(_masterId).whereType<int>());
    final seen = <int>{};
    return _availableCourses.where((row) {
      final id = _masterId(row);
      return id == null || (!excluded.contains(id) && seen.add(id));
    }).toList();
  }

  Widget _availableCard(Map<String, dynamic> course) {
    final courseId = (course['CourseID'] as num?)?.toInt();
    final enrolled = _enrolledCourses.any((e) => e['CourseID'] == courseId);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.school_outlined),
        title: Text(course['CourseName']?.toString() ?? ''),
        subtitle: Text(
          '${course['CourseCode'] ?? ''} · ${course['CreditHours'] ?? ''} credits'
          '${course['CourseType'] == null ? '' : ' · ${course['CourseType']}'}',
        ),
        trailing: enrolled
            ? const Icon(Icons.check_circle, color: AppColors.success)
            : TextButton(
                onPressed: _saving ? null : () => _enrollOfficial(course),
                child: const Text('Select'),
              ),
      ),
    );
  }

  Widget _courseCard(Map<String, dynamic> course, {required bool isCustom}) {
    return Card(
      child: ListTile(
        leading: Icon(isCustom ? Icons.edit_note : Icons.school_outlined),
        title: Text(course['CourseName']?.toString() ?? ''),
        subtitle: Text(
          '${course['CourseCode'] ?? ''} · '
          '${course['CreditHours'] ?? ''} credits · '
          '${isCustom ? 'Custom' : (course['CourseType'] ?? 'Official')}',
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
      bottomNavigationBar: widget.onboarding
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
      floatingActionButton: _profile == null || _loading || _saving
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _editCourse(),
              icon: const Icon(Icons.add),
              label: const Text('Add Course'),
            ),
      body: UniReportPageBody(title: Text(
          widget.onboarding ? 'Select Your Courses' : 'Course Selection',
        ), allowBack: !widget.onboarding, controls: [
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
              icon: const Icon(Icons.logout, size: 17), label: const Text('Sign out'),
            ),
          
        ], child: _saving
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
                    FilledButton(onPressed: _load, child: const Text('Retry')),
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
          : UniPullRefresh(onRefresh: _load, child: ListView(physics: const AlwaysScrollableScrollPhysics(), 
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                Text(
                  'Year ${_profile!['YearOfStudy']} · '
                  'Semester ${_profile!['Semester']}',
                  style: AppTextStyles.heading,
                ),
                const SizedBox(height: 20),
                Text('My Enrolled Courses', style: AppTextStyles.title),
                const SizedBox(height: 8),
                if (_enrolledCourses.isEmpty)
                  const ListTile(title: Text('No enrolled courses yet.')),
                ..._enrolledCourses.map(_enrolledCard),
                const SizedBox(height: 20),
                Text('Programme Courses', style: AppTextStyles.title),
                const SizedBox(height: 8),
                if (_selectableProgrammeCourses.isEmpty)
                  const ListTile(
                    title: Text('No additional programme courses available.'),
                  ),
                ..._selectableProgrammeCourses.map(_availableCard),
                const SizedBox(height: 20),
                Text('Other Available Courses', style: AppTextStyles.title),
                const SizedBox(height: 8),
                if (_otherMasterCourses.isEmpty)
                  const ListTile(
                    title: Text('No additional master courses available.'),
                  ),
                ..._otherMasterCourses.map(_availableCard),
                const SizedBox(height: 20),
                Text('My Custom Courses', style: AppTextStyles.title),
                const SizedBox(height: 8),
                if (_customCourses.isEmpty)
                  const ListTile(
                    title: Text(
                      'No custom courses yet. '
                      'Tap Add Course to create one.',
                    ),
                  ),
                ..._customCourses.map(
                  (course) => _courseCard(course, isCustom: true),
                ),
              ],
            ))),
    );
  }
}

// Separate stateful dialog prevents controllers being disposed
// while the dialog's exit animation is still running.
class _CourseFormDialog extends StatefulWidget {
  final Map<String, dynamic>? course;

  const _CourseFormDialog({this.course});

  @override
  State<_CourseFormDialog> createState() => _CourseFormDialogState();
}

class _CourseFormDialogState extends State<_CourseFormDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _credits;

  @override
  void initState() {
    super.initState();

    _code = TextEditingController(
      text: widget.course?['CourseCode']?.toString() ?? '',
    );

    _name = TextEditingController(
      text: widget.course?['CourseName']?.toString() ?? '',
    );

    _credits = TextEditingController(
      text: widget.course?['CreditHours']?.toString() ?? '3',
    );
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _credits.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    Navigator.of(context).pop({
      'code': _code.text.trim(),
      'name': _name.text.trim(),
      'credits': int.parse(_credits.text.trim()),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.course == null ? 'Add Course' : 'Edit Course'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _code,
                decoration: const InputDecoration(labelText: 'Course Code'),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Required';
                  }
                  if (value.trim().length > 50) {
                    return 'Maximum 50 characters';
                  }
                  return null;
                },
              ),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Course Name'),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Required';
                  }
                  if (value.trim().length > 200) {
                    return 'Maximum 200 characters';
                  }
                  return null;
                },
              ),
              TextFormField(
                controller: _credits,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Credit Hours'),
                validator: (value) {
                  final number = int.tryParse(value?.trim() ?? '');
                  if (number == null || number < 0 || number > 30) {
                    return 'Enter 0â€“30';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
