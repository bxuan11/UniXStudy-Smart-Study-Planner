import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/auth_catalog_cache.dart';

import '../../services/auth_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/auth_ui.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _email = TextEditingController();

  // UNIXSTUDY_EMAIL_FOCUS_VALIDATION_V2
  final _emailFocus = FocusNode();
  bool _emailTouched = false;
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();

  final _customUniversity = TextEditingController();
  final _customProgramme = TextEditingController();
  final _curriculumVersion = TextEditingController();

  List<Map<String, dynamic>> _universities = [];
  List<Map<String, dynamic>> _programmes = [];

  int? _universityId;
  int? _programmeId;

  String _qualification = 'Bachelor';
  int _year = 1;
  int _semester = 1;

  bool _loadingCatalog = true;
  bool _loadingProgrammes = false;
  bool _hideRegisterPassword = true;
  bool _registering = false;

  // PASSWORD_ERROR_AFTER_SUBMIT_V2
  bool _passwordSubmitAttempted = false;
  bool _hideRegisterConfirm = true;
  bool _customUniversityMode = false;
  bool _customProgrammeMode = false;

  static const _qualifications = [
    'Foundation',
    'Diploma',
    'Bachelor',
    'Master',
    'PhD',
  ];

  @override
  void initState() {
    super.initState();
    _emailFocus.addListener(() {
      if (!_emailFocus.hasFocus && mounted) {
        setState(() {
          _emailTouched = true;
        });
      }
    });
    _loadUniversities();
  }

  @override
  void dispose() {
    _emailFocus.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _customUniversity.dispose();
    _customProgramme.dispose();
    _curriculumVersion.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _fetch(String path) async {
    return AuthCatalogCache.fetch(path);
  }

  Future<void> _loadUniversities() async {
    setState(() => _loadingCatalog = true);

    try {
      final data = await _fetch('/catalog/universities');

      if (!mounted) return;

      setState(() {
        _universities = data;
        _loadingCatalog = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _loadingCatalog = false);
      _error('Unable to load universities. Please retry.');
    }
  }

  Future<void> _loadProgrammes(int universityId) async {
    setState(() {
      _loadingProgrammes = true;
      _programmes = [];
      _programmeId = null;
      _customProgrammeMode = false;
    });

    try {
      final data = await _fetch(
        '/catalog/programmes?university_id=$universityId',
      );

      if (!mounted || _universityId != universityId) return;

      setState(() {
        _programmes = data;
        _loadingProgrammes = false;
      });
    } catch (e) {
      if (!mounted || _universityId != universityId) return;

      setState(() => _loadingProgrammes = false);
      _error('Unable to load programmes. Please retry.');
    }
  }

  void _error(String message) {
    AppPopup.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'This field is required';
    }
    return null;
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool optional = false,
    bool password = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        autovalidateMode: password
            ? (_passwordSubmitAttempted
                  ? AutovalidateMode.onUserInteraction
                  : AutovalidateMode.disabled)
            : AutovalidateMode.disabled,

        obscureText: password && _hideRegisterPassword,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: password
              ? const Icon(Icons.lock_outline)
              : label == 'Full Name'
              ? const Icon(Icons.person_outline)
              : null,
          suffixIcon: password
              ? IconButton(
                  icon: Icon(
                    _hideRegisterPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(
                    () => _hideRegisterPassword = !_hideRegisterPassword,
                  ),
                )
              : null,
        ),
        validator: password
            ? (value) {
                if ((value ?? '').isEmpty) {
                  return 'Please enter a password.';
                }
                if (unixstudyPasswordLevel(value!) < 3) {
                  return 'Reach Good (3 bars) to register.';
                }
                return null;
              }
            : (optional ? null : _required),
      ),
    );
  }

  String get _selectedUniversityName {
    if (_customUniversityMode) {
      return _customUniversity.text.trim();
    }

    for (final item in _universities) {
      if (item['UniversityID'] == _universityId) {
        return item['UniversityName'].toString();
      }
    }

    return '';
  }

  String get _selectedProgrammeName {
    if (_customUniversityMode || _customProgrammeMode) {
      return _customProgramme.text.trim();
    }

    for (final item in _programmes) {
      if (item['ProgrammeID'] == _programmeId) {
        return item['ProgrammeName'].toString();
      }
    }

    return '';
  }

  List<Map<String, dynamic>> get _filteredProgrammes {
    return _programmes.where((item) {
      return item['Qualification']?.toString().toLowerCase() ==
          _qualification.toLowerCase();
    }).toList();
  }

  Future<void> _register() async {
    if (_registering) return;

    setState(() {
      _passwordSubmitAttempted = true;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (!_customUniversityMode && _universityId == null) {
      _error('Please select a university');
      return;
    }

    if (_loadingProgrammes) {
      _error('Please wait for programmes to load');
      return;
    }

    if (_selectedProgrammeName.isEmpty) {
      _error('Please select or enter your programme');
      return;
    }

    setState(() => _registering = true);

    try {
      final message = await AuthService.register(
        fullName: _name.text,
        email: _email.text,
        password: _password.text,
        university: _selectedUniversityName,
        qualification: _qualification,
        programme: _selectedProgrammeName,
        programmeId: _customUniversityMode || _customProgrammeMode
            ? null
            : _programmeId,
        curriculumVersion: _curriculumVersion.text,
        yearOfStudy: 'Year $_year',
        semester: _semester,
      );

      if (!mounted) return;

      // UX_REGISTER_SUCCESS_POPUP_V3
      final successful = message.toLowerCase()
          .startsWith('registration successful');

      AppPopup.show(
        context,
        title: successful
            ? 'Registration successful!'
            : 'Registration notice',
        message: successful
            ? 'Your account has been created. Please log in to select your courses.'
            : message,
        type: successful
            ? AppPopupType.success
            : AppPopupType.warning,
        duration: const Duration(seconds: 4),
      );

      if (!mounted) return;

      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
    } catch (e) {
      if (!mounted) return;

      _error(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _registering = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredProgrammes;

    return Theme(
      data: authTheme(context).copyWith(
        inputDecorationTheme: authTheme(context).inputDecorationTheme.copyWith(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 11,
          ),
        ),
      ),
      child: Scaffold(
        body: Container(
          decoration: authBackground(context),
          child: SafeArea(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                children: [
                  // REGISTER_LAYOUT_FIXED_V2
                  const SizedBox(height: 36),
                  const AuthTabs(loginSelected: false),
                  const SizedBox(height: 16),
                  Text(
                    'Create your account',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 20),

                  _field(_name, 'Full Name'),

                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: TextFormField(
                      controller: _email,
                      focusNode: _emailFocus,
                      autovalidateMode: _emailTouched
                          ? AutovalidateMode.always
                          : AutovalidateMode.disabled,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email Address',
                      ),
                      // UNIXSTUDY_EMAIL_DETAILED_ERRORS_V1
                      validator: (value) {
                        final email = (value ?? '').trim();

                        if (email.isEmpty) {
                          return 'Email address is required.';
                        }

                        if (RegExp(r'\s').hasMatch(email)) {
                          return 'Remove spaces from email address.';
                        }

                        final atCount = '@'.allMatches(email).length;

                        if (atCount == 0) {
                          return "Missing '@' symbol.";
                        }

                        if (atCount > 1) {
                          return "Use only one '@' symbol.";
                        }

                        final parts = email.split('@');
                        final username = parts[0];
                        final domain = parts[1];

                        if (username.isEmpty) {
                          return "Enter a username before '@'.";
                        }

                        if (domain.isEmpty) {
                          return "Enter a domain after '@'.";
                        }

                        if (domain.startsWith('.')) {
                          return 'Enter a domain name before the dot.';
                        }

                        if (!domain.contains('.')) {
                          return 'Add a domain extension (e.g. .com).';
                        }

                        if (domain.endsWith('.')) {
                          return "Enter an extension after '.'.";
                        }

                        final validEmail = RegExp(
                          r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$",
                        );

                        if (!validEmail.hasMatch(email)) {
                          return 'Check your email address format.';
                        }

                        return null;
                      },
                    ),
                  ),

                  Text(
                    'Academic Information',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (_loadingCatalog)
                    const InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'University',
                        suffixIcon: Icon(Icons.expand_more),
                      ),
                      child: Text('University options'),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      initialValue: _customUniversityMode
                          ? 'other'
                          : _universityId?.toString(),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'University',
                      ),
                      items: [
                        ..._universities.map(
                          (item) => DropdownMenuItem(
                            value: item['UniversityID'].toString(),
                            child: Text(
                              item['UniversityName'].toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const DropdownMenuItem(
                          value: 'other',
                          child: Text('Other / Enter My Own'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;

                        if (value == 'other') {
                          setState(() {
                            _customUniversityMode = true;
                            _customProgrammeMode = true;
                            _universityId = null;
                            _programmeId = null;
                            _programmes = [];
                          });
                        } else {
                          final id = int.parse(value);

                          setState(() {
                            _customUniversityMode = false;
                            _customProgrammeMode = false;
                            _universityId = id;
                            _programmeId = null;
                          });

                          _loadProgrammes(id);
                        }
                      },
                    ),

                    const SizedBox(height: 12),

                    if (_customUniversityMode)
                      _field(_customUniversity, 'Enter University Name'),
                  ],

                  DropdownButtonFormField<String>(
                    initialValue: _qualification,
                    decoration: const InputDecoration(
                      labelText: 'Qualification',
                    ),
                    items: _qualifications.map((value) {
                      return DropdownMenuItem(value: value, child: Text(value));
                    }).toList(),
                    onChanged: (value) {
                      if (value == null) return;

                      setState(() {
                        _qualification = value;
                        _programmeId = null;
                        _customProgrammeMode = _customUniversityMode;
                      });
                    },
                  ),

                  const SizedBox(height: 12),

                  if (_loadingProgrammes)
                    const Center(child: CircularProgressIndicator())
                  else if (!_customUniversityMode && _universityId != null)
                    DropdownButtonFormField<String>(
                      initialValue: _customProgrammeMode
                          ? 'other'
                          : _programmeId?.toString(),
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Programme'),
                      items: [
                        ...filtered.map(
                          (item) => DropdownMenuItem(
                            value: item['ProgrammeID'].toString(),
                            child: Text(
                              item['ProgrammeName'].toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const DropdownMenuItem(
                          value: 'other',
                          child: Text('Other / Enter My Own'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;

                        setState(() {
                          if (value == 'other') {
                            _customProgrammeMode = true;
                            _programmeId = null;
                          } else {
                            _customProgrammeMode = false;
                            _programmeId = int.parse(value);
                          }
                        });
                      },
                    ),

                  if (_customUniversityMode || _customProgrammeMode) ...[
                    const SizedBox(height: 12),
                    _field(_customProgramme, 'Enter Programme Name'),
                  ],

                  if (!_customUniversityMode &&
                      _universityId != null &&
                      filtered.isEmpty &&
                      !_loadingProgrammes)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'No preset programme available. '
                        'Choose Other / Enter My Own.',
                      ),
                    ),

                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _year,
                          decoration: const InputDecoration(labelText: 'Year'),
                          items: List.generate(
                            8,
                            (index) => DropdownMenuItem(
                              value: index + 1,
                              child: Text('Year ${index + 1}'),
                            ),
                          ),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _year = value);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _semester,
                          decoration: const InputDecoration(
                            labelText: 'Semester',
                          ),
                          items: List.generate(
                            4,
                            (index) => DropdownMenuItem(
                              value: index + 1,
                              child: Text('Sem ${index + 1}'),
                            ),
                          ),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _semester = value);
                            }
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  _field(_password, 'Password', password: true),
                  AuthPasswordStrength(controller: _password),

                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: TextFormField(
                      controller: _confirmPassword,
                      obscureText: _hideRegisterConfirm,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _hideRegisterConfirm
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          onPressed: () => setState(
                            () => _hideRegisterConfirm = !_hideRegisterConfirm,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value != _password.text) {
                          return 'Passwords do not match';
                        }
                        return _required(value);
                      },
                    ),
                  ),

                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF726DCE)
                            : const Color(0xFF5C57BC),
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(
                          side: BorderSide(
                            color: Color(0xFFD8D5FF),
                            width: 1.2,
                          ),
                        ),
                        elevation: 10,
                        shadowColor: const Color(0xFF443E8E),
                      ),
                      onPressed: _registering ? null : _register,
                      child: _registering
                          ? const CircularProgressIndicator()
                          : const Text('Register'),
                    ),
                  ),

                  const SizedBox(height: 12),

                  TextButton(
                    onPressed: () =>
                        Navigator.pushReplacementNamed(context, '/login'),
                    child: const Text('Already have an account? Login'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
