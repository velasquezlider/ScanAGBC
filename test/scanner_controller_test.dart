import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/utils/ocr_parser.dart';

void main() {
  group('OCR parser', () {
    test('extractPhone returns digits when present', () {
      expect(extractPhone('Tel: 76543210'), '76543210');
      expect(extractPhone('+591 71234567'), '59171234567');
      expect(extractPhone('Sin telefono'), isNull);
    });

    test('extractLikelyName picks a plausible name', () {
      final lines = [
        'FICHA TECNICA',
        'Juan Perez',
        'ZONA SUR',
      ];
      expect(extractLikelyName(lines), 'Juan Perez');
    });
  });
}
