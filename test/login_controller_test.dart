import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/controllers/login_controller.dart';
import 'package:scanagbc/models/scan_result.dart';
import 'package:scanagbc/models/user_credentials.dart';
import 'package:scanagbc/models/ventanilla_option.dart';
import 'package:scanagbc/repositories/scan_repository.dart';

class _FakeScanRepository implements ScanRepository {
  @override
  Future<bool> authenticateUser(UserCredentials credentials) async => false;

  @override
  Future<void> ensureConnection() async {}

  @override
  Future<List<VentanillaOption>> getVentanillas() async => const [];

  @override
  Future<void> saveScan(ScanResult result) async {}
}

void main() {
  final controller = LoginController(scanRepository: _FakeScanRepository());

  group('LoginController readableDbError', () {
    test('maps network error', () {
      final message = controller.readableDbError(Exception('SocketException'));
      expect(message, contains('Sin acceso a la red'));
      expect(controller.isRetryableDbError(Exception('SocketException')), isTrue);
    });

    test('maps timeout error', () {
      final message = controller.readableDbError(Exception('timeout'));
      expect(message, contains('Tiempo de espera agotado'));
      expect(controller.isRetryableDbError(Exception('timeout')), isTrue);
    });

    test('maps postgres auth error', () {
      final message = controller.readableDbError(
        Exception('password authentication failed'),
      );
      expect(message, contains('PostgreSQL incorrectos'));
      expect(
        controller.isRetryableDbError(
          Exception('password authentication failed'),
        ),
        isFalse,
      );
    });
  });
}
