import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/utils/ocr_parser.dart';

void main() {
  group('OCR parser', () {
    test('extractPhone returns digits when present', () {
      expect(extractPhone(['Tel: 76543210']), '76543210');
      expect(extractPhone(['+591 71234567']), '59171234567');
      expect(extractPhone(['+591 2 244 53 10']), '59122445310');
      expect(extractPhone(['(2) 244 53 10']), '22445310');
      expect(extractPhone(['Auenida 16 de julio, La Paz, Bolivia Banco Bisa Nro 1628. La Paz, La Paz Mauricio Dorado 78546122 NA']), '78546122');
      expect(extractPhone(['Sin telefono']), isNull);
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
