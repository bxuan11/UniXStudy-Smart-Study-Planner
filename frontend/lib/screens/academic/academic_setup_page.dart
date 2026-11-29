// UX_REPORT_UI_V2
import '../../theme/report_ui.dart';
import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/academic_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';

class AcademicSetupPage extends StatefulWidget {
  const AcademicSetupPage({super.key});

  @override
  State<AcademicSetupPage> createState() => _AcademicSetupPageState();
}

class _AcademicSetupPageState extends State<AcademicSetupPage> {
  final _formKey = GlobalKey<FormState>();

  final _universityController = TextEditingController();
  final _qualificationController = TextEditingController();
  final _programmeController = TextEditingController();
  final _versionController = TextEditingController();

  List<Map<String, dynamic>> _universities = [];
  List<Map<String, dynamic>> _programmes = [];
  List<String> _versions = [];

  int? _universityId;
  int? _programmeId;

  int _year = 1;
  int _semester = 1;

  bool _customUniversity = false;
  bool _customProgramme = false;
  bool _loading = true;
  bool _saving = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _universityController.dispose();
    _qualificationController.dispose();
    _programmeController.dispose();
    _versionController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait<dynamic>([
        AcademicService.universities(),
        AcademicService.getProfile(),
      ]).timeout(const Duration(seconds: 15));

      final universities = results[0] as List<Map<String, dynamic>>;
      final profile = results[1] as Map<String, dynamic>?;

      if (!mounted) return;

      _universities = universities;

      if (profile != null) {
        _year = profile['YearOfStudy'] as int? ?? 1;
        _semester = profile['Semester'] as int? ?? 1;

        _versionController.text =
            profile['CurriculumVersion']?.toString() ?? '';

        final savedProgrammeId = profile['ProgrammeID'] as int?;

        if (savedProgrammeId == null) {
          _customUniversity = true;
          _customProgramme = true;

          _universityController.text =
              profile['CustomUniversity']?.toString() ?? '';

          _qualificationController.text =
              profile['CustomQualification']?.toString() ?? '';

          _programmeController.text =
              profile['CustomProgramme']?.toString() ?? '';
        } else {
          final allProgrammes = await Future.wait<List<Map<String, dynamic>>>(
            universities.map((university) {
              final id = university['UniversityID'] as int;
              return AcademicService.programmes(id);
            }),
          ).timeout(const Duration(seconds: 15));

          bool found = false;

          for (int i = 0; i < universities.length; i++) {
            final programmes = allProgrammes[i];

            if (programmes.any((p) => p['ProgrammeID'] == savedProgrammeId)) {
              _universityId = universities[i]['UniversityID'] as int;
              _programmeId = savedProgrammeId;
              _programmes = programmes;
              found = true;
              break;
            }
          }

          if (found) {
            _versions = await AcademicService.curriculumVersions(
              savedProgrammeId,
            ).timeout(const Duration(seconds: 12));
          } else {
            _customUniversity = true;
            _customProgramme = true;
          }
        }
      } else if (universities.isEmpty) {
        _customUniversity = true;
        _customProgramme = true;
      }

      if (!mounted) return;

      setState(() {
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _selectUniversity(int? id) async {
    setState(() {
      _universityId = id;
      _programmeId = null;

      _programmes = [];
      _versions = [];

      _versionController.clear();

      _customUniversity = id == null;
      _customProgramme = id == null;
    });

    if (id == null) return;

    try {
      final programmes = await AcademicService.programmes(id);

      if (!mounted || _universityId != id) return;

      setState(() {
        _programmes = programmes;
        _customProgramme = programmes.isEmpty;
      });
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _selectProgramme(int? id) async {
    setState(() {
      _programmeId = id;
      _customProgramme = id == null;

      _versions = [];
      _versionController.clear();
    });

    if (id == null) return;

    try {
      final versions = await AcademicService.curriculumVersions(id);

      if (!mounted || _programmeId != id) return;

      setState(() {
        _versions = versions;
      });
    } catch (e) {
      _showError(e);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;

    AppPopup.of(context).showSnackBar(
      SnackBar(
        content: Text(error.toString().replaceFirst('Exception: ', '')),
        backgroundColor: AppColors.error,
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) {
      return;
    }

    if (!_customProgramme && _programmeId == null) {
      _showError('Please select a programme.');
      return;
    }

    setState(() {
      _saving = true;
    });

    try {
      String? customUniversity;

      if (_customProgramme) {
        if (_customUniversity) {
          customUniversity = _universityController.text.trim();
        } else {
          final selectedUniversity = _universities.firstWhere(
            (u) => u['UniversityID'] == _universityId,
          );

          customUniversity = selectedUniversity['UniversityName'].toString();
        }
      }

      await AcademicService.saveProfile(
        programmeId: _customProgramme ? null : _programmeId,

        customUniversity: customUniversity,

        customQualification: _customProgramme
            ? _qualificationController.text.trim()
            : null,

        customProgramme: _customProgramme
            ? _programmeController.text.trim()
            : null,

        curriculumVersion: _versionController.text.trim().isEmpty
            ? null
            : _versionController.text.trim(),

        year: _year,
        semester: _semester,
      );

      if (!mounted) return;

      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text('Academic profile saved successfully!'),
          backgroundColor: AppColors.success,
        ),
      );

      Navigator.pop(context);
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool requiredField = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          if (requiredField && (value == null || value.trim().isEmpty)) {
            return 'Please enter $label';
          }
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: UniReportPageBody(title: const Text('Academic Setup'), allowBack: true, controls: [], child: _loading
          ? const UniReportSkeleton()
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(_error!),
              ),
            )
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Set Up Your Academic Profile',
                    style: AppTextStyles.heading,
                  ),

                  const SizedBox(height: 8),

                  const Text(
                    'Choose your university and programme, '
                    'or enter your own.',
                  ),

                  const SizedBox(height: 24),

                  // UNIVERSITY
                  DropdownButtonFormField<int?>(
                    key: ValueKey('university_$_universityId'),
                    initialValue: _customUniversity ? null : _universityId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'University'),
                    items: [
                      ..._universities.map(
                        (u) => DropdownMenuItem<int?>(
                          value: u['UniversityID'] as int,
                          child: Text(
                            u['UniversityName'].toString(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Other / Enter My Own'),
                      ),
                    ],
                    onChanged: _selectUniversity,
                  ),

                  const SizedBox(height: 16),

                  if (_customUniversity)
                    _field(_universityController, 'University Name'),

                  // PROGRAMME
                  if (!_customUniversity) ...[
                    DropdownButtonFormField<int?>(
                      key: ValueKey('programme_${_universityId}_$_programmeId'),
                      initialValue: _customProgramme ? null : _programmeId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Programme'),
                      items: [
                        ..._programmes.map(
                          (p) => DropdownMenuItem<int?>(
                            value: p['ProgrammeID'] as int,
                            child: Text(
                              '${p['Qualification']} - '
                              '${p['ProgrammeName']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Other / Enter My Own'),
                        ),
                      ],
                      onChanged: _selectProgramme,
                    ),

                    const SizedBox(height: 16),
                  ],

                  // CUSTOM PROGRAMME
                  if (_customProgramme) ...[
                    _field(
                      _qualificationController,
                      'Qualification (Diploma / Bachelor)',
                    ),
                    _field(_programmeController, 'Programme Name'),
                  ],

                  // CURRICULUM VERSION
                  if (_versions.isNotEmpty && !_customProgramme) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey(
                        'version_${_programmeId}_${_versionController.text}',
                      ),
                      initialValue: _versions.contains(_versionController.text)
                          ? _versionController.text
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Curriculum Version',
                      ),
                      items: _versions.map((v) {
                        return DropdownMenuItem<String>(
                          value: v,
                          child: Text(v),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() {
                          _versionController.text = value ?? '';
                        });
                      },
                    ),

                    const SizedBox(height: 16),
                  ] else
                    _field(
                      _versionController,
                      'Curriculum Version / Intake',
                      requiredField: false,
                    ),

                  // YEAR AND SEMESTER
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('year_$_year'),
                          initialValue: _year,
                          decoration: const InputDecoration(labelText: 'Year'),
                          items: List.generate(
                            8,
                            (i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('Year ${i + 1}'),
                            ),
                          ),
                          onChanged: (value) {
                            setState(() {
                              _year = value ?? 1;
                            });
                          },
                        ),
                      ),

                      const SizedBox(width: 12),

                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('semester_$_semester'),
                          initialValue: _semester,
                          decoration: const InputDecoration(
                            labelText: 'Semester',
                          ),
                          items: List.generate(
                            4,
                            (i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('Sem ${i + 1}'),
                            ),
                          ),
                          onChanged: (value) {
                            setState(() {
                              _semester = value ?? 1;
                            });
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 30),

                  // SAVE BUTTON
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: _saving
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save Academic Profile'),
                    ),
                  ),
                ],
              ),
            )),
    );
  }
}
