import 'biometric_auth_service.dart';
import 'session_security_service.dart';

class AppServices {
  AppServices({
    SessionSecurityService? sessionSecurityService,
    BiometricAuthService? biometricAuthService,
  })  : sessionSecurityService =
            sessionSecurityService ?? SessionSecurityService(),
        biometricAuthService = biometricAuthService ?? BiometricAuthService();

  final SessionSecurityService sessionSecurityService;
  final BiometricAuthService biometricAuthService;
}
