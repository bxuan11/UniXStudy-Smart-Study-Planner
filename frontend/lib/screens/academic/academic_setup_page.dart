

import '../../theme/report_ui.dart';
import '../../widgets/session_login_action.dart';

import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/academic_service.dart';
import '../../theme/app_colors.dart';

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
      _setupCustomQualification = false;
      _qualificationController.clear();
      _programmeController.clear();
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
    final qualification = _setupQualification;
    if (id != null &&
        !_setupFilteredProgrammes.any((p) => p['ProgrammeID'] == id)) {
      _showError('Please select a programme matching your qualification.');
      return;
    }
    setState(() {
      _qualificationController.text = qualification;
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

  
  // Keep the catalogue version internally so official courses can still load.
  Future<String?> _resolveHiddenCurriculumVersion() async {
    if (_customProgramme || _programmeId == null) return null;
    final saved = _versionController.text.trim();
    if (saved.isNotEmpty) return saved;

    final versions = _versions.isNotEmpty
        ? _versions
        : await AcademicService.curriculumVersions(
            _programmeId!,
          ).timeout(const Duration(seconds: 12));
    final available =
        versions.where((value) => value.trim().isNotEmpty).toList()..sort();
    // The last catalogue label is the default when no saved version exists.
    return available.isEmpty ? null : available.last;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) {
      return;
    }

    if (!_customUniversity && _universityId == null) {
      _showError('Please select a university.');
      return;
    }
    if (_setupQualification.isEmpty) {
      _showError('Please select a qualification.');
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

        curriculumVersion: await _resolveHiddenCurriculumVersion(),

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

  
  Widget _setupHero() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF233E79) : const Color(0xFF284DB7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'YOUR ACADEMIC PROFILE',
                  style: TextStyle(
                    color: Color(0xFFCFDFFF),
                    fontSize: 10,
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Make it yours.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Set your programme and current semester.',
                  style: TextStyle(
                    color: Color(0xFFE1E9FF),
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0x22FFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: const Icon(
              Icons.school_outlined,
              color: Colors.white,
              size: 23,
            ),
          ),
        ],
      ),
    );
  }

  Widget _setupPanel({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final accent = dark ? const Color(0xFFA9C2FF) : const Color(0xFF3157C7);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: dark ? scheme.surface : Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: dark ? scheme.outlineVariant : const Color(0xFFE1E6EF),
        ),
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x080F285A),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0xFF273C65)
                      : const Color(0xFFEDF2FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  InputDecoration _setupDecoration(String label) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final border = dark ? scheme.outlineVariant : const Color(0xFFDCE3EE);
    final accent = dark ? const Color(0xFFA9C2FF) : const Color(0xFF3157C7);
    OutlineInputBorder outline(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
      floatingLabelStyle: TextStyle(
        color: accent,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      filled: true,
      fillColor: dark
          ? scheme.surfaceContainerHighest
          : const Color(0xFFF8FAFD),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: outline(border),
      enabledBorder: outline(border),
      disabledBorder: outline(border),
      focusedBorder: outline(accent, 1.5),
      errorBorder: outline(scheme.error),
      focusedErrorBorder: outline(scheme.error, 1.5),
    );
  }

  
  Widget _setupPicker({
    required String label,
    required int? selectedId,
    required bool hasSelection,
    required List<MapEntry<int?, String>> options,
    required Future<void> Function(int?) onSelected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? const Color(0xFFA9C2FF) : const Color(0xFF3157C7);
    String? selectedLabel;
    if (hasSelection) {
      for (final option in options) {
        if (option.key == selectedId) {
          selectedLabel = option.value;
          break;
        }
      }
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _saving
            ? null
            : () async {
                FocusScope.of(context).unfocus();
                final choice = await _chooseSetupOption(
                  label: label,
                  selectedId: selectedId,
                  hasSelection: hasSelection,
                  options: options,
                );
                // A null result means dismissal; a MapEntry with a null key
                // means the user explicitly chose the custom option.
                if (!mounted || choice == null) return;
                await onSelected(choice.key);
              },
        child: InputDecorator(
          isEmpty: false,
          decoration: _setupDecoration(label).copyWith(
            floatingLabelBehavior: FloatingLabelBehavior.always,
            enabled: !_saving,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  selectedLabel ?? 'Select ${label.toLowerCase()}',
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: selectedLabel == null
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.keyboard_arrow_down_rounded, color: accent, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  
  List<String> _catalogueSearchWords(String value) {
    const connectors = {'of', 'the', 'and', 'in', 'for', 'at'};
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'\buniversiti\b'), 'university')
        .split(RegExp(r'[^a-z0-9]+'))
        .where((word) => word.isNotEmpty && !connectors.contains(word))
        .toList();
  }

  bool _catalogueSearchWordMatches(String word, String term) {
    if (word.contains(term)) return true;
    if (term.length < 4 || word.length != term.length + 1) return false;
    for (var i = 0; i < word.length; i++) {
      if (word.substring(0, i) + word.substring(i + 1) == term) {
        return true;
      }
    }
    return false;
  }

  
  bool _catalogueSearchMatches(String value, String query, String label) {
    final terms = _catalogueSearchWords(query);
    if (terms.isEmpty) {
      return true;
    }
    final compact = terms.join();
    final words = _catalogueSearchWords(value);
    if (words.isEmpty) {
      return false;
    }
    if (label.toLowerCase().contains('university')) {
      final name = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      const aliases = <String, List<String>>{
        'tarumt': ['tunkuabdulrahmanuniversityofmanagementandtechnology'],
        'tarc': ['tunkuabdulrahmanuniversityofmanagementandtechnology'],
        'utar': ['tunkuabdulrahmanuniversity', 'universititunkuabdulrahman'],
        'um': ['universityofmalaya', 'universitimalaya'],
        'upm': [
          'universityofputramalaysia',
          'universitiputramalaysia',
          'putrauniversitymalaysia',
        ],
        'utm': [
          'universityoftechnologymalaysia',
          'universititeknologimalaysia',
        ],
        'ukm': ['nationaluniversityofmalaysia', 'universitikebangsaanmalaysia'],
        'usm': ['universityofsciencemalaysia', 'universitisainsmalaysia'],
        'uum': ['northernuniversityofmalaysia', 'universitiutaramalaysia'],
        'uitm': ['marauniversityoftechnology', 'universititeknologimara'],
        'uthm': [
          'tunhusseinonnuniversityofmalaysia',
          'universititunhusseinonnmalaysia',
          'universititunhusseinonn',
        ],
        'utp': [
          'petronasuniversityoftechnology',
          'universititeknologipetronas',
        ],
        'mmu': ['multimediauniversity'],
        'apu': ['asiapacificuniversityoftechnologyandinnovation'],
        'unikl': ['universitykualalumpur', 'universitikualalumpur'],
        'oum': ['openuniversitymalaysia'],
        'msu': ['managementandscienceuniversity'],
        'upsi': ['sultanidriseducationuniversity'],
        'unimas': ['universityofmalaysiasarawak'],
        'ums': ['universityofmalaysiasabah'],
        'ump': ['universityofmalaysiapahangalsultanabdullah'],
        'umpsa': ['universityofmalaysiapahangalsultanabdullah'],
        'iium': [
          'internationalislamicuniversitymalaysia',
          'universitiislamantarabangsamalaysia',
        ],
        'uniten': ['nationalenergyuniversity', 'universititenaganasional'],
        'xmum': ['xiamenuniversitymalaysia'],
        'xmu': ['xiamenuniversitymalaysia'],
        'utmy': ['universityoftsukubamalaysia'],
        'utem': [
          'technicaluniversityofmalaysiamalacca',
          'universititeknikalmalaysiamelaka',
        ],
        'unimap': ['universityofmalaysiaperlis', 'universitimalaysiaperlis'],
        'umt': [
          'universityofmalaysiaterengganu',
          'universitimalaysiaterengganu',
        ],
        'umk': ['universityofmalaysiakelantan', 'universitimalaysiakelantan'],
        'usim': [
          'islamicscienceuniversityofmalaysia',
          'universitisainsislammalaysia',
        ],
        'upnm': [
          'nationaldefenceuniversityofmalaysia',
          'universitipertahanannasionalmalaysia',
        ],
        'unisza': [
          'sultanzainalabidinuniversity',
          'universitisultanzainalabidin',
        ],
        'uow': ['universityofwollongongmalaysia', 'uowmalaysiakdu'],
        'kdu': ['universityofwollongongmalaysia', 'uowmalaysiakdu'],
        'unisel': ['universityofselangor', 'universitiselangor'],
        'unirazak': ['tunabdulrazakuniversity', 'universititunabdulrazak'],
        'uptm': ['polytechuniversitymalaysia', 'universitipolytechmalaysia'],
        'unm': ['universityofnottinghammalaysia'],
        'unmc': ['universityofnottinghammalaysia'],
        'uosm': ['universityofsouthamptonmalaysia'],
        'numed': ['newcastleuniversitymedicinemalaysia'],
        'rumc': [
          'royalcollegeofsurgeonsinirelandanduniversitycollegedublinmalaysiacampus',
        ],
        'rcsi': [
          'royalcollegeofsurgeonsinirelandanduniversitycollegedublinmalaysiacampus',
        ],
        'hwum': ['heriotwattuniversitymalaysia'],
        'wou': ['wawasanopenuniversity'],
        'imu': ['imuuniversity', 'internationalmedicaluniversity'],
        'qiu': ['questinternationaluniversity'],
        'uts': ['universityoftechnologysarawak', 'universititeknologisarawak'],
        'uoc': ['universityofcyberjaya'],
        'unimy': ['universitymalaysiaofcomputerscienceandengineering'],
        'must': ['malaysiauniversityofscienceandtechnology'],
        'klust': ['kualalumpuruniversityofscienceandtechnology'],
        'iukl': ['kualalumpuruniversityofscienceandtechnology'],
        'aeu': ['asiaeuniversity'],
        'uis': ['islamicuniversityofselangor', 'universitiislamselangor'],
        'usas': ['sultanazlanshahuniversity'],
        'unimel': ['islamicuniversityofmelaka', 'universityislammelaka'],
        'iumw': [
          'universityofmalayawales',
          'internationaluniversityofmalayawales',
        ],
        'umwales': ['universityofmalayawales'],
        'suc': ['southernuniversitycollege'],
        'neuc': ['newerauniversitycollege'],
        'hcu': ['hanchianguniversitycollegeofcommunication'],
        'hcucc': ['hanchianguniversitycollegeofcommunication'],
        'fcuc': ['firstcityuniversitycollege'],
        'luc': ['lincolnuniversitycollege'],
        'mucm': ['manipaluniversitycollegemalaysia'],
        'nmuc': ['netherlandsmaritimeuniversitycollege'],
        'nmit': ['netherlandsmaritimeuniversitycollege'],
        'klmuc': ['kualalumpurmetropolitanuniversitycollege'],
        'ucmi': ['universitycollegeofmaiwpinternational'],
        'ucsf': ['universitycollegesabahfoundation'],
        'unicam': ['universitycollegeofaviationmalaysia'],
        'icats': ['icatsuniversitycollege'],
        'auc': ['alfauniversitycollege'],
        'nbuc': ['northborneouniversitycollege'],
        'iuctt': [
          'twintechinternationaluniversitycollegeoftechnology',
          'internationaluniversitycollegeoftechnologytwintech',
        ],
        'uctati': ['universitycollegetati'],
        'kuis': ['islamicuniversityofselangor'],
        'taruc': ['tunkuabdulrahmanuniversityofmanagementandtechnology'],
      };
      // Recognise aliases within a query, then match the remaining location words.
      // A recognised alias is authoritative; do not fall back to unrelated universities.
      for (
        var width = terms.length < 3 ? terms.length : 3;
        width >= 1;
        width--
      ) {
        for (var start = 0; start + width <= terms.length; start++) {
          final alias = terms.sublist(start, start + width).join();
          final prefixes = aliases[alias];
          if (prefixes == null) continue;
          if (alias == 'utar' &&
              name.contains('universityofmanagementandtechnology')) {
            return false;
          }
          if (alias == 'um' && name.contains('malayawales')) {
            return false;
          }
          if (!prefixes.any((prefix) => name.startsWith(prefix))) {
            return false;
          }
          final remaining = <String>[
            ...terms.take(start),
            ...terms.skip(start + width),
          ];
          final locationWords = <String>[...words];
          // Main campus names stored without a city in the existing catalogue.
          if (alias == 'utar' &&
              !name.contains('campus') &&
              !name.contains('branch')) {
            locationWords.addAll(['kampar', 'perak', 'main', 'campus']);
          }
          if (const {'tarumt', 'tarc', 'taruc'}.contains(alias)) {
            if (name.contains('johor')) {
              locationWords.add('segamat');
            }
            if (name.contains('penang') || name.contains('pulaupinang')) {
              locationWords.addAll(['penang', 'pulau', 'pinang']);
            }
            if (!name.contains('branch') &&
                !name.contains('cawangan') &&
                !name.contains('campus')) {
              locationWords.addAll(['main', 'campus', 'kuala', 'lumpur', 'kl']);
            }
          }
          if (alias == 'uitm' &&
              !name.contains('campus') &&
              !name.contains('cawangan') &&
              !name.contains('kampus')) {
            locationWords.addAll([
              'shah',
              'alam',
              'selangor',
              'main',
              'campus',
            ]);
          }
          if (locationWords.contains('melaka') ||
              locationWords.contains('malacca')) {
            locationWords.addAll(['melaka', 'malacca']);
          }
          if (locationWords.contains('penang') ||
              (locationWords.contains('pulau') &&
                  locationWords.contains('pinang'))) {
            locationWords.addAll(['penang', 'pulau', 'pinang']);
          }
          if (locationWords.contains('kuala') &&
              locationWords.contains('lumpur')) {
            locationWords.add('kl');
          }
          if (locationWords.contains('branch') ||
              locationWords.contains('cawangan') ||
              locationWords.contains('campus') ||
              locationWords.contains('kampus')) {
            locationWords.addAll(['branch', 'cawangan', 'campus', 'kampus']);
          }
          return remaining.every(
            (term) => locationWords.any(
              (word) => _catalogueSearchWordMatches(word, term),
            ),
          );
        }
      }
    }
    final initials = words.map((word) => word[0]).join();
    if (compact.length >= 2 && compact == initials) {
      return true;
    }
    return terms.every(
      (term) => words.any((word) => _catalogueSearchWordMatches(word, term)),
    );
  }

  Future<MapEntry<int?, String>?> _chooseSetupOption({
    required String label,
    required int? selectedId,
    required bool hasSelection,
    required List<MapEntry<int?, String>> options,
  }) {
    String query = '';
    return showModalBottomSheet<MapEntry<int?, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        final dark = Theme.of(sheetContext).brightness == Brightness.dark;
        final accent = dark ? const Color(0xFFA9C2FF) : const Color(0xFF3157C7);
        final selectedFill = dark
            ? const Color(0xFF273C65)
            : const Color(0xFFEDF2FF);
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final filtered = options
                .where(
                  (option) =>
                      option.key != null &&
                      _catalogueSearchMatches(option.value, query, label),
                )
                .toList();
            final custom = options
                .where((option) => option.key == null)
                .toList();
            Widget optionTile(MapEntry<int?, String> option) {
              final selected = hasSelection && option.key == selectedId;
              final isCustom = option.key == null;
              
              final customAccent = dark
                  ? const Color(0xFFFFD18A)
                  : const Color(0xFF9A4D08);
              final customFill = dark
                  ? const Color(0xFF392A1B)
                  : const Color(0xFFFFF4E4);
              final customBorder = dark
                  ? const Color(0xFF8C612F)
                  : const Color(0xFFF1CE9C);
              final tileAccent = isCustom ? customAccent : accent;
              return Material(
                color: isCustom
                    ? customFill
                    : selected
                    ? selectedFill
                    : scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: isCustom
                        ? (selected ? customAccent : customBorder)
                        : selected
                        ? accent.withValues(alpha: .35)
                        : scheme.outlineVariant,
                    width: isCustom && selected ? 1.5 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(sheetContext).pop(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isCustom
                              ? Icons.add_circle_outline_rounded
                              : label == 'University'
                              ? Icons.account_balance_outlined
                              : Icons.school_outlined,
                          size: 21,
                          color: tileAccent,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            option.value,
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              fontWeight: selected || isCustom
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: selected || isCustom
                                  ? tileAccent
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.chevron_right_rounded,
                          color: selected || isCustom
                              ? tileAccent
                              : scheme.onSurfaceVariant,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(modalContext).bottom,
              ),
              child: FractionallySizedBox(
                heightFactor: .88,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: scheme.outlineVariant,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Select ${label.toLowerCase()}',
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(sheetContext).pop(),
                              icon: Icon(
                                Icons.close_rounded,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          onChanged: (value) =>
                              setModalState(() => query = value),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Search ${label.toLowerCase()}',
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: accent,
                            ),
                            filled: true,
                            fillColor: dark
                                ? scheme.surfaceContainerHighest
                                : const Color(0xFFF4F6FA),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: scheme.outlineVariant,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: scheme.outlineVariant,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: accent, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Expanded(
                          child: ListView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            children: [
                              if (filtered.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  child: Text(
                                    'No matching ${label.toLowerCase()} found.',
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              for (final option in custom) ...[
                                const SizedBox(height: 3),
                                optionTile(option),
                                const SizedBox(height: 9),
                              ],
                              for (final option in filtered) ...[
                                optionTile(option),
                                const SizedBox(height: 9),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  
  bool _setupCustomQualification = false;

  String get _setupQualification {
    if (_programmeId != null && !_customProgramme) {
      for (final programme in _programmes) {
        if (programme['ProgrammeID'] == _programmeId) {
          return (programme['Qualification'] ?? '').toString().trim();
        }
      }
    }
    return _qualificationController.text.trim();
  }

  List<String> get _setupQualificationOptions {
    final values = <String, String>{};
    void add(String value) {
      final clean = value.trim();
      if (clean.isNotEmpty) {
        values.putIfAbsent(clean.toLowerCase(), () => clean);
      }
    }

    // The common options remain available for manually entered programmes.
    add('Diploma');
    add('Bachelor');
    for (final programme in _programmes) {
      add((programme['Qualification'] ?? '').toString());
    }
    if (!_setupCustomQualification) add(_setupQualification);
    return values.values.toList();
  }

  List<Map<String, dynamic>> get _setupFilteredProgrammes {
    final qualification = _setupQualification.toLowerCase();
    if (qualification.isEmpty || _setupCustomQualification) return [];
    return _programmes.where((programme) {
      return (programme['Qualification'] ?? '')
              .toString()
              .trim()
              .toLowerCase() ==
          qualification;
    }).toList();
  }

  Widget _setupQualificationPicker() {
    final options = _setupQualificationOptions;
    final selected = options.indexWhere(
      (value) => value.toLowerCase() == _setupQualification.toLowerCase(),
    );
    return _setupPicker(
      label: 'Qualification',
      selectedId: _setupCustomQualification || selected < 0
          ? null
          : selected + 1,
      hasSelection: _setupCustomQualification || selected >= 0,
      options: [
        for (var i = 0; i < options.length; i++)
          MapEntry<int?, String>(i + 1, options[i]),
        const MapEntry<int?, String>(null, 'Other / Enter My Own'),
      ],
      onSelected: (id) async {
        if (!mounted) return;
        final next = id == null ? '' : options[id - 1];
        if (id == null && _setupCustomQualification) return;
        if (id != null &&
            !_setupCustomQualification &&
            next.toLowerCase() == _setupQualification.toLowerCase()) {
          return;
        }
        setState(() {
          _setupCustomQualification = id == null;
          _qualificationController.text = next;
          _programmeId = null;
          _customProgramme = _customUniversity;
          _programmeController.clear();
          _versions = [];
          _versionController.clear();
        });
      },
    );
  }

  Widget _setupFilteredProgrammePicker() {
    final programmes = _setupFilteredProgrammes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _setupPicker(
          label: 'Programme',
          selectedId: _customProgramme ? null : _programmeId,
          hasSelection: _customProgramme || _programmeId != null,
          options: [
            ...programmes.map(
              (p) => MapEntry<int?, String>(
                p['ProgrammeID'] as int,
                (p['ProgrammeName'] ?? '').toString(),
              ),
            ),
            const MapEntry<int?, String>(null, 'Other / Enter My Own'),
          ],
          onSelected: _selectProgramme,
        ),
        if (programmes.isEmpty && !_customProgramme) ...[
          const SizedBox(height: 8),
          Text(
            'No listed programmes for this qualification. You can enter your own.',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _field(TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        decoration: _setupDecoration(label),
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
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
      body: UniReportPageBody(
        title: const Text('Academic Setup'),
        allowBack: true,
        controls: [],
        child: _loading
            ? const UniReportSkeleton()
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 12),
                      SessionLoginAction(error: _error),
                    ],
                  ),
                ),
              )
            : Form(
                key: _formKey,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _setupHero(),
                            const SizedBox(height: 16),
                            _setupPanel(
                              title: 'Institution & programme',
                              icon: Icons.account_balance_outlined,
                              children: [
                                // UNIVERSITY
                                _setupPicker(
                                  label: 'University',
                                  selectedId: _customUniversity
                                      ? null
                                      : _universityId,
                                  hasSelection:
                                      _customUniversity ||
                                      _universityId != null,
                                  options: [
                                    ..._universities.map(
                                      (u) => MapEntry<int?, String>(
                                        u['UniversityID'] as int,
                                        u['UniversityName'].toString(),
                                      ),
                                    ),
                                    const MapEntry<int?, String>(
                                      null,
                                      'Other / Enter My Own',
                                    ),
                                  ],
                                  onSelected: _selectUniversity,
                                ),

                                const SizedBox(height: 16),

                                if (_customUniversity)
                                  _field(
                                    _universityController,
                                    'University Name',
                                  ),

                                // QUALIFICATION AND PROGRAMME
                                if (_customUniversity ||
                                    _universityId != null) ...[
                                  _setupQualificationPicker(),
                                  const SizedBox(height: 16),
                                  if (_setupCustomQualification)
                                    _field(
                                      _qualificationController,
                                      'Qualification Name',
                                    ),
                                  if (_setupCustomQualification ||
                                      _setupQualification.isNotEmpty) ...[
                                    if (!_customUniversity) ...[
                                      _setupFilteredProgrammePicker(),
                                      const SizedBox(height: 16),
                                    ],
                                    if (_customProgramme)
                                      _field(
                                        _programmeController,
                                        'Programme Name',
                                      ),
                                  ],
                                ],
                              ],
                            ),
                            const SizedBox(height: 16),
                            _setupPanel(
                              title: 'Current study period',
                              icon: Icons.calendar_month_outlined,
                              children: [
                                // YEAR AND SEMESTER
                                Row(
                                  children: [
                                    Expanded(
                                      child: DropdownButtonFormField<int>(
                                        key: ValueKey('year_$_year'),
                                        initialValue: _year,
                                        decoration: _setupDecoration('Year'),
                                        borderRadius: BorderRadius.circular(14),
                                        dropdownColor: Theme.of(
                                          context,
                                        ).colorScheme.surface,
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
                                        decoration: _setupDecoration(
                                          'Semester',
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        dropdownColor: Theme.of(
                                          context,
                                        ).colorScheme.surface,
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
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    // SAVE BUTTON
                    
                    
                    SafeArea(
                      top: false,
                      minimum: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF3157C7),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: _saving ? null : _save,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: _saving
                              ? const SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.check_rounded, size: 19),
                                    SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'Save Academic Profile',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
