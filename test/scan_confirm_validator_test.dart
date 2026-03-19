import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/utils/app_strings.dart';
import 'package:scanagbc/utils/scan_confirm_validator.dart';

void main() {
  group('ScanConfirmValidator', () {
    test('accepts empty telefono', () {
      final result = ScanConfirmValidator.validate(
        ventanillaId: 1,
        barcode: 'RX123',
        nombre: 'JUAN',
        telefono: '',
        pesoRaw: '0.5',
      );

      expect(result.isValid, isTrue);
      expect(result.peso, 0.5);
    });

    test('fails when telefono has invalid length', () {
      final result = ScanConfirmValidator.validate(
        ventanillaId: 1,
        barcode: 'RX123',
        nombre: 'JUAN',
        telefono: '123',
        pesoRaw: '0.5',
      );

      expect(result.isValid, isFalse);
      expect(result.errorMessage, AppStrings.errorTelefonoInvalid);
      expect(result.fieldKey, ScanConfirmFieldKeys.telefono);
    });

    test('accepts valid telefono and payload', () {
      final result = ScanConfirmValidator.validate(
        ventanillaId: 1,
        barcode: 'RX123',
        nombre: 'JUAN',
        telefono: '+591 76543210',
        pesoRaw: '0.5',
      );

      expect(result.isValid, isTrue);
      expect(result.peso, 0.5);
    });
  });
}
