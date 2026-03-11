import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/controllers/scanner_controller.dart';
import 'package:scanagbc/models/scan_result.dart';
import 'package:scanagbc/models/user_credentials.dart';
import 'package:scanagbc/models/ventanilla_option.dart';
import 'package:scanagbc/repositories/scan_repository.dart';

class _FakeScanRepository implements ScanRepository {
  @override
  Future<bool> authenticateUser(UserCredentials credentials) async => false;

  @override
  Future<void> saveScan(ScanResult result) async {}

  @override
  Future<List<VentanillaOption>> getVentanillas() async => const [];
}

void main() {
  group('ScannerController', () {
    final controller = ScannerController(scanRepository: _FakeScanRepository());

    test('extractPhoneForTest returns digits when present', () {
      expect(controller.extractPhoneForTest('Tel: 76543210'), '76543210');
      expect(controller.extractPhoneForTest('+591 71234567'), '59171234567');
      expect(controller.extractPhoneForTest('Sin telefono'), isNull);
    });

    test('extractLikelyNameForTest picks a plausible name', () {
      final lines = [
        'FICHA TECNICA',
        'Juan Perez',
        'ZONA SUR',
      ];
      expect(controller.extractLikelyNameForTest(lines), 'Juan Perez');
    });
  });
}
