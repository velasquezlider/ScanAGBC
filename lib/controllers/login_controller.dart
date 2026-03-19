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

  String readableDbError(Object error) {
    final message = error.toString();
    final lower = message.toLowerCase();

    if (lower.contains('socketexception') ||
        lower.contains('connection refused') ||
        lower.contains('network is unreachable')) {
      return 'Fuera del area de acceso a la red.';
    }
    if (lower.contains('timeout')) {
      return 'Tiempo de espera agotado al conectar con la base de datos.';
    }
    if (lower.contains('password authentication failed')) {
      return 'Usuario o contraseña de PostgreSQL incorrectos.';
    }
    if (lower.contains('database') && lower.contains('does not exist')) {
      return 'La base de datos configurada no existe en el servidor.';
    }
    if (lower.contains('no pg_hba.conf entry')) {
      return 'El servidor PostgreSQL no autoriza conexiones desde este equipo.';
    }

    return 'Error de base de datos: $message';
  }

  bool isRetryableDbError(Object error) {
    final lower = error.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('connection refused') ||
        lower.contains('network is unreachable') ||
        lower.contains('timeout');
  }

  String get invalidCredentialsMessage => 'Credenciales invalidas.';
}
