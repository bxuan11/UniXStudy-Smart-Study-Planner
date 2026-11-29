// AUTH_TOP_ALIGNMENT_V1
import '../../widgets/app_popup.dart';
import 'package:flutter/material.dart';
import '../../services/auth_catalog_cache.dart';
import 'welcome_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../theme/auth_ui.dart';

import '../../services/auth_service.dart';
import '../../theme/app_colors.dart';
import 'forgot_password_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _welcomeLoaded = false;
  bool _needsWelcome = false;

  Future<void> _checkFirstLaunch() async {
    bool showWelcome = false;

    try {
      final prefs = await SharedPreferences.getInstance();
      showWelcome = !(prefs.getBool('unixstudy_welcome_seen_v1') ?? false);
    } catch (_) {
      // Keep the login accessible if local storage is unavailable.
      showWelcome = false;
    }

    if (!mounted) return;

    setState(() {
      _needsWelcome = showWelcome;
      _welcomeLoaded = true;
    });
  }

  Future<void> _finishWelcome() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setBool('unixstudy_welcome_seen_v1', true);
      if (!saved) {
        throw Exception('Unable to save welcome preference');
      }
    } catch (_) {
      if (!mounted) return;

      AppPopup.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to save welcome preference. Retry.'),
        ),
      );
      return;
    }

    if (!mounted) return;

    setState(() => _needsWelcome = false);
  }

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _rememberMe = false;

  @override
  void initState() {
    super.initState();
    // AUTH_CATALOG_PREFETCH_V1
    AuthCatalogCache.warmUp();
    _checkFirstLaunch();
    _loadRememberedEmail();
  }

  Future<void> _loadRememberedEmail() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('unixstudy_remembered_email');
      if (!mounted) return;
      if (saved != null && saved.isNotEmpty) {
        _emailController.text = saved;
        setState(() => _rememberMe = true);
      }
    } catch (_) {}
  }

  Future<void> _persistRememberedEmail() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_rememberMe) {
        await prefs.setString(
          'unixstudy_remembered_email',
          _emailController.text.trim(),
        );
      } else {
        await prefs.remove('unixstudy_remembered_email');
      }
    } catch (_) {}
  }

  final FocusNode _passwordFocus = FocusNode();
  final GlobalKey _passwordFieldKey = GlobalKey();

  bool _hidePassword = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  // UNIXSTUDY_LOGIN_TOP_TOAST_V1

  // UNIXSTUDY_LONG_GREEN_LOGIN_TOAST_V2
  
void _showLoginSuccessToast() {
    AppPopup.show(
      context,
      title: 'Login successful!',
      message: 'Welcome to UniXStudy',
      type: AppPopupType.success,
      duration: const Duration(milliseconds: 2200),
    );
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate() || _isLoading) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      final result = await AuthService.login(
        _emailController.text,
        _passwordController.text,
      );

      if (!mounted) return;

      if (result['access_token'] == null) {
        throw Exception('Access token missing');
      }

      _showLoginSuccessToast();

      await _persistRememberedEmail();
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        '/course-onboarding',
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;

      AppPopup.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // Keep the password field visible above the Android keyboard.
  void _showPasswordField() {
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (!mounted) return;

      final target = _passwordFieldKey.currentContext;
      if (target == null || !target.mounted) return;

      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: 0.18,
      );
    });
  }

  void _openForgotPassword() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ForgotPasswordPage()));
  }

  @override
  Widget build(BuildContext context) {
    if (!_welcomeLoaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_needsWelcome) {
      return WelcomePage(onGetStarted: _finishWelcome);
    }

    return Theme(
      data: authTheme(context),
      child: Builder(
        builder: (authContext) => Scaffold(
          resizeToAvoidBottomInset: true,
          body: Container(
            decoration: authBackground(authContext),
            child: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  physics: MediaQuery.viewInsetsOf(authContext).bottom > 0
                      ? const ClampingScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 36),
                          const AuthTabs(loginSelected: true),
                          const SizedBox(height: 30),
                          const AuthBrand(),
                          const SizedBox(height: 20),

                          const SizedBox(height: 7),

                          const SizedBox(height: 27),
                          TextFormField(
                            controller: _emailController,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            onFieldSubmitted: (_) {
                              _passwordFocus.requestFocus();
                              _showPasswordField();
                            },
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'Email Address',
                              prefixIcon: Icon(Icons.mail_outline),
                            ),
                            validator: (value) {
                              final email = value?.trim() ?? '';

                              if (email.isEmpty) {
                                return 'Please enter your email.';
                              }

                              if (!email.contains('@')) {
                                return 'Email must contain @.';
                              }

                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            key: _passwordFieldKey,
                            controller: _passwordController,
                            onTap: _showPasswordField,
                            focusNode: _passwordFocus,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) {
                              FocusScope.of(context).unfocus();
                              if (!_isLoading) _login();
                            },
                            obscureText: _hidePassword,
                            autofillHints: const [AutofillHints.password],
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                                onPressed: () => setState(
                                  () => _hidePassword = !_hidePassword,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please enter your password.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Checkbox(
                                value: _rememberMe,
                                onChanged: _isLoading
                                    ? null
                                    : (value) => setState(
                                        () => _rememberMe = value ?? false,
                                      ),
                              ),
                              const Text('Remember me'),
                              const Spacer(),
                              TextButton(
                                onPressed: _isLoading
                                    ? null
                                    : _openForgotPassword,
                                child: const Text('Forgot Password?'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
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
                              onPressed: _isLoading ? null : _login,
                              icon: const Icon(Icons.arrow_forward),
                              label: _isLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Log In'),
                            ),
                          ),
                          const SizedBox(height: 18),
                          TextButton(
                            onPressed: () => Navigator.pushReplacementNamed(
                              context,
                              '/register',
                            ),
                            child: const Text(
                              "Don't have an account? Create an account",
                            ),
                          ),
                        ],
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
  }
}
