import '../models/user_credentials.dart';
import '../repositories/scan_repository.dart';

class LoginController {
  LoginController({required ScanRepository scanRepository})
    : _scanRepository = scanRepository;

  final ScanRepository _scanRepository;

  String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Ingresa tu correo';
    }
    if (!value.trim().toLowerCase().endsWith('@correos.gob.bo')) {
      return 'Debe ser correo @correos.gob.bo';
    }
    return null;
  }

  String? validatePassword(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Ingresa tu contraseña';
    }
    if (value.length < 6) {
      return 'Minimo 6 caracteres';
    }
    return null;
  }

  Future<bool> authenticate(UserCredentials credentials) {
    return _scanRepository.authenticateUser(credentials);
  }

  String get invalidCredentialsMessage =>
      'Credenciales invalidas.';
}
