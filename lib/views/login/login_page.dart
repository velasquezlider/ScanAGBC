import 'package:flutter/material.dart';

import '../../controllers/login_controller.dart';
import '../../controllers/scanner_controller.dart';
import '../../models/user_credentials.dart';
import '../../repositories/scan_repository.dart';
import '../../services/app_services.dart';
import '../../theme/app_theme.dart';
import '../scanner/scanner_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.scanRepository,
    required this.services,
    required this.isDevMode,
    required this.connectedDatabaseName,
    required this.connectedDatabaseHost,
  });

  final ScanRepository scanRepository;
  final AppServices services;
  final bool isDevMode;
  final String connectedDatabaseName;
  final String connectedDatabaseHost;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const Duration _sessionReauthWindow = Duration(minutes: 30);

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late final LoginController _loginController;

  late final _sessionSecurityService = widget.services.sessionSecurityService;
  late final _biometricAuthService = widget.services.biometricAuthService;

  final ValueNotifier<bool> _obscurePasswordNotifier = ValueNotifier<bool>(
    true,
  );
  final ValueNotifier<bool> _biometricAvailableNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> _biometricEnabledSettingNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<bool> _bootstrappingNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _authenticatingBiometricNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<bool> _submittingNotifier = ValueNotifier<bool>(false);
  late final Listenable _biometricUiListenable;

  String? _savedSessionEmail;
  bool _navigatingToScanner = false;

  @override
  void initState() {
    super.initState();
    _loginController = LoginController(scanRepository: widget.scanRepository);
    _biometricUiListenable = Listenable.merge([
      _authenticatingBiometricNotifier,
      _biometricAvailableNotifier,
      _biometricEnabledSettingNotifier,
      _bootstrappingNotifier,
      _submittingNotifier,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bootstrapSecurityFlow();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _obscurePasswordNotifier.dispose();
    _biometricAvailableNotifier.dispose();
    _biometricEnabledSettingNotifier.dispose();
    _bootstrappingNotifier.dispose();
    _authenticatingBiometricNotifier.dispose();
    _submittingNotifier.dispose();
    super.dispose();
  }

  Future<void> _bootstrapSecurityFlow() async {
    String? savedEmail;
    var rememberSessionEnabled = false;
    var biometricEnabled = false;
    DateTime? lastAuthAt;
    try {
      rememberSessionEnabled = await _sessionSecurityService
          .isRememberSessionEnabled();
      savedEmail = await _sessionSecurityService.readSessionEmail();
      biometricEnabled = await _sessionSecurityService.isBiometricEnabled();
      lastAuthAt = await _sessionSecurityService.readLastAuthAt();
    } catch (_) {
      savedEmail = null;
      rememberSessionEnabled = false;
      biometricEnabled = false;
      lastAuthAt = null;
    }

    if (!mounted) return;

    _savedSessionEmail =
        !rememberSessionEnabled || savedEmail?.trim().isEmpty == true
        ? null
        : savedEmail?.trim();
    _biometricEnabledSettingNotifier.value =
        rememberSessionEnabled &&
        biometricEnabled &&
        _savedSessionEmail != null;

    if (_savedSessionEmail != null && _emailController.text.trim().isEmpty) {
      _emailController.text = _savedSessionEmail!;
    }

    if (_savedSessionEmail != null && !_navigatingToScanner) {
      final now = DateTime.now().toUtc();
      final lastAuthUtc = lastAuthAt?.toUtc();
      final sessionFresh =
          lastAuthUtc != null &&
          now.difference(lastAuthUtc) <= _sessionReauthWindow;
      if (biometricEnabled) {
        await _tryBiometricLogin();
      } else if (!biometricEnabled && sessionFresh) {
        final canConnect = await _ensureDatabaseConnection();
        if (canConnect) {
          _goToScanner(_savedSessionEmail!);
        }
      }
    }

    if (mounted && !_navigatingToScanner) {
      _bootstrappingNotifier.value = false;
    }
  }

  Future<void> _tryBiometricLogin() async {
    if (_savedSessionEmail == null || _navigatingToScanner) return;

    _authenticatingBiometricNotifier.value = true;
    var authenticated = false;
    try {
      final available = await _biometricAuthService.isAvailable();
      if (!mounted) return;
      _biometricAvailableNotifier.value = available;
      if (!available) {
        authenticated = false;
      } else {
        authenticated = await _biometricAuthService.authenticate();
      }
    } catch (_) {
      authenticated = false;
    } finally {
      if (mounted) {
        _authenticatingBiometricNotifier.value = false;
      }
    }

    if (!mounted || _navigatingToScanner) return;

    if (authenticated) {
      final canConnect = await _ensureDatabaseConnection();
      if (!canConnect) {
        _bootstrappingNotifier.value = false;
        return;
      }
      await _sessionSecurityService.saveLastAuthAt(DateTime.now());
      _goToScanner(_savedSessionEmail!);
    } else {
      _bootstrappingNotifier.value = false;
    }
  }

  Future<bool> _ensureDatabaseConnection() async {
    try {
      await widget.scanRepository.ensureConnection();
      return true;
    } catch (error) {
      if (!mounted) return false;
      _showDbErrorSnackBar(
        error,
        onRetry: _loginController.isRetryableDbError(error)
            ? _retryEnsureConnection
            : null,
      );
      return false;
    }
  }

  Future<void> _retryEnsureConnection() async {
    if (!mounted) return;
    await _ensureDatabaseConnection();
  }

  void _showDbErrorSnackBar(Object error, {VoidCallback? onRetry}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_loginController.readableDbError(error)),
        action: onRetry == null
            ? null
            : SnackBarAction(label: 'Reintentar', onPressed: onRetry),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_submittingNotifier.value) return;

    final credentials = UserCredentials(
      email: _emailController.text,
      password: _passwordController.text,
    );

    _submittingNotifier.value = true;
    bool ok = false;
    Object? authError;
    try {
      ok = await _loginController.authenticate(credentials);
    } catch (error) {
      ok = false;
      authError = error;
    } finally {
      if (mounted) {
        _submittingNotifier.value = false;
      }
    }

    if (!mounted) return;
    if (authError != null) {
      _showDbErrorSnackBar(
        authError,
        onRetry: _loginController.isRetryableDbError(authError)
            ? _submit
            : null,
      );
      return;
    }
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_loginController.invalidCredentialsMessage)),
      );
      return;
    }

    final email = _emailController.text.trim();
    final rememberSessionEnabled = await _sessionSecurityService
        .isRememberSessionEnabled();
    if (rememberSessionEnabled) {
      await _sessionSecurityService.saveSessionEmail(email);
      _savedSessionEmail = email;
    }
    await _sessionSecurityService.saveLastAuthAt(DateTime.now());

    if (!mounted) return;
    FocusScope.of(context).unfocus();
    _goToScanner(email);
  }

  void _goToScanner(String email) {
    if (_navigatingToScanner) return;
    _navigatingToScanner = true;
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => ScannerPage(
              userEmail: email,
              isDevMode: widget.isDevMode,
              connectedDatabaseName: widget.connectedDatabaseName,
              connectedDatabaseHost: widget.connectedDatabaseHost,
              services: widget.services,
              controller: ScannerController(
                scanRepository: widget.scanRepository,
              ),
            ),
          ),
        )
        .then((_) {
          _navigatingToScanner = false;
          if (mounted) {
            _bootstrappingNotifier.value = false;
            _refreshBiometricButtonVisibility();
          }
        });
  }

  Future<void> _refreshBiometricButtonVisibility() async {
    final rememberSessionEnabled = await _sessionSecurityService
        .isRememberSessionEnabled();
    final savedEmail = await _sessionSecurityService.readSessionEmail();
    final biometricEnabled = await _sessionSecurityService.isBiometricEnabled();
    final biometricAvailable = await _biometricAuthService.isAvailable();
    if (!mounted) return;
    _savedSessionEmail =
        !rememberSessionEnabled || savedEmail?.trim().isEmpty == true
        ? null
        : savedEmail?.trim();
    _biometricAvailableNotifier.value = biometricAvailable;
    _biometricEnabledSettingNotifier.value =
        rememberSessionEnabled &&
        biometricEnabled &&
        _savedSessionEmail != null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxHeight < 700;
          return Container(
            decoration: const BoxDecoration(
              color: AppTheme.yellow,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppTheme.yellowLight,
                  AppTheme.orangeWarm,
                  AppTheme.yellow,
                ],
                stops: [0, 0.5, 1],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: RepaintBoundary(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppTheme.yellowSoft,
                          borderRadius: BorderRadius.circular(32),
                          border: Border.all(color: AppTheme.blue, width: 1.3),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x331B305F),
                              blurRadius: 28,
                              offset: Offset(0, 14),
                            ),
                          ],
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            24,
                            isCompact ? 24 : 30,
                            24,
                            isCompact ? 24 : 30,
                          ),
                          child: Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _Header(),
                                const SizedBox(height: 24),
                                const _FieldLabel(text: 'Correo Institucional'),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  cursorColor: AppTheme.yellow,
                                  style: const TextStyle(
                                    color: AppTheme.blue,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  decoration: _fieldDecoration(
                                    hint: 'ingrese su correo',
                                    icon: Icons.alternate_email_rounded,
                                  ),
                                  validator: _loginController.validateEmail,
                                ),
                                const SizedBox(height: 16),
                                const _FieldLabel(text: 'Contraseña'),
                                const SizedBox(height: 8),
                                AnimatedBuilder(
                                  animation: _biometricUiListenable,
                                  builder: (context, _) {
                                    final canUseQuickBiometric =
                                        _savedSessionEmail != null &&
                                        _biometricAvailableNotifier.value &&
                                        _biometricEnabledSettingNotifier.value;
                                    if (!canUseQuickBiometric) {
                                      return ValueListenableBuilder<bool>(
                                        valueListenable:
                                            _obscurePasswordNotifier,
                                        builder: (context, obscurePassword, _) {
                                          return TextFormField(
                                            controller: _passwordController,
                                            obscureText: obscurePassword,
                                            textInputAction:
                                                TextInputAction.done,
                                            onFieldSubmitted: (_) => _submit(),
                                            cursorColor: const Color(
                                              0xFFF5BD28,
                                            ),
                                            style: const TextStyle(
                                              color: AppTheme.blue,
                                              fontWeight: FontWeight.w500,
                                            ),
                                            decoration:
                                                _fieldDecoration(
                                                  hint: 'ingrese su contraseña',
                                                  icon: Icons
                                                      .lock_outline_rounded,
                                                ).copyWith(
                                                  suffixIcon: IconButton(
                                                    splashRadius: 20,
                                                    onPressed: () {
                                                      _obscurePasswordNotifier
                                                              .value =
                                                          !_obscurePasswordNotifier
                                                              .value;
                                                    },
                                                    icon: Icon(
                                                      obscurePassword
                                                          ? Icons
                                                                .visibility_off_rounded
                                                          : Icons
                                                                .visibility_rounded,
                                                      color: const Color(
                                                        0xFFF5BD28,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            validator: _loginController
                                                .validatePassword,
                                          );
                                        },
                                      );
                                    }
                                    final authenticating =
                                        _authenticatingBiometricNotifier.value;
                                    final bootstrapping =
                                        _bootstrappingNotifier.value;
                                    return ValueListenableBuilder<bool>(
                                      valueListenable: _obscurePasswordNotifier,
                                      builder: (context, obscurePassword, _) {
                                        return Row(
                                          children: [
                                            Expanded(
                                              child: TextFormField(
                                                controller: _passwordController,
                                                obscureText: obscurePassword,
                                                textInputAction:
                                                    TextInputAction.done,
                                                onFieldSubmitted: (_) =>
                                                    _submit(),
                                                cursorColor: const Color(
                                                  0xFFF5BD28,
                                                ),
                                                style: const TextStyle(
                                                  color: AppTheme.blue,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                                decoration:
                                                    _fieldDecoration(
                                                      hint:
                                                          'ingrese su contraseña',
                                                      icon: Icons
                                                          .lock_outline_rounded,
                                                    ).copyWith(
                                                      suffixIcon: IconButton(
                                                        splashRadius: 20,
                                                        onPressed: () {
                                                          _obscurePasswordNotifier
                                                                  .value =
                                                              !_obscurePasswordNotifier
                                                                  .value;
                                                        },
                                                        icon: Icon(
                                                          obscurePassword
                                                              ? Icons
                                                                    .visibility_off_rounded
                                                              : Icons
                                                                    .visibility_rounded,
                                                          color: const Color(
                                                            0xFFF5BD28,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                validator: _loginController
                                                    .validatePassword,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            SizedBox(
                                              width: 50,
                                              height: 50,
                                              child: Tooltip(
                                                message: 'Ingresar con huella',
                                                child: OutlinedButton(
                                                  onPressed:
                                                      !authenticating &&
                                                          !bootstrapping
                                                      ? _tryBiometricLogin
                                                      : null,
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                        foregroundColor:
                                                            const Color(
                                                              0xFF1B305F,
                                                            ),
                                                        side: const BorderSide(
                                                          color: Color(
                                                            0xFF1B305F,
                                                          ),
                                                        ),
                                                        padding:
                                                            EdgeInsets.zero,
                                                      ),
                                                  child: authenticating
                                                      ? const SizedBox(
                                                          width: 16,
                                                          height: 16,
                                                          child:
                                                              CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                              ),
                                                        )
                                                      : const Icon(
                                                          Icons
                                                              .fingerprint_rounded,
                                                          size: 24,
                                                        ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    );
                                  },
                                ),
                                const SizedBox(height: 12),
                                const SizedBox(height: 8),
                                AnimatedBuilder(
                                  animation: Listenable.merge([
                                    _bootstrappingNotifier,
                                    _submittingNotifier,
                                  ]),
                                  builder: (context, _) {
                                    final bootstrapping =
                                        _bootstrappingNotifier.value;
                                    final submitting =
                                        _submittingNotifier.value;
                                    return _LoginButton(
                                      onPressed: bootstrapping || submitting
                                          ? null
                                          : _submit,
                                    );
                                  },
                                ),
                                const SizedBox(height: 18),
                                Center(
                                  child: Text(
                                    'Acceso a ScanAGBC',
                                    style: TextStyle(
                                      color: const Color(
                                        0xFF1B305F,
                                      ).withValues(alpha: 0.75),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.3,
                                    ),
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
        },
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: AppTheme.blue,
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: Icon(icon, color: AppTheme.blue),
      filled: true,
      fillColor: const Color.fromARGB(255, 250, 250, 239),
      contentPadding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppTheme.blue),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppTheme.blue, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppTheme.blue, width: 1),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppTheme.errorRed),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppTheme.errorRed, width: 1.5),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.yellow,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.blue),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.local_post_office_outlined,
                  color: AppTheme.blue,
                  size: 18,
                ),
                SizedBox(width: 8),
                Text(
                  'AGENCIA BOLIVIANA DE CORREOS',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.35,
                    color: AppTheme.blue,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Bienvenido',
          style: TextStyle(
            fontSize: 34,
            height: 1.03,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.7,
            color: AppTheme.blue,
          ),
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppTheme.blue,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
    );
  }
}

class _LoginButton extends StatelessWidget {
  const _LoginButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [AppTheme.orangeWarm, AppTheme.yellow],
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x331B305F),
              blurRadius: 14,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.login_rounded, size: 20),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            foregroundColor: AppTheme.blue,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
          label: const Text('Iniciar sesion'),
        ),
      ),
    );
  }
}
