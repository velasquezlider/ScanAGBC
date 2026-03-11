import 'package:flutter_test/flutter_test.dart';

import 'package:scanagbc/config/postgres_config.dart';
import 'package:scanagbc/repositories/postgres_scan_repository.dart';

void main() {
  group('PostgresScanRepository', () {
    final repo = PostgresScanRepository(
      const PostgresConfig(
        host: 'localhost',
        port: 5432,
        database: 'test',
        username: 'test',
        password: 'test',
        useSsl: false,
      ),
    );

    test('normalizePhoneForIntegerColumnForTest trims to 8 digits', () {
      expect(repo.normalizePhoneForIntegerColumnForTest('12345678'), 12345678);
      expect(repo.normalizePhoneForIntegerColumnForTest('123456789'), 23456789);
      expect(repo.normalizePhoneForIntegerColumnForTest(''), isNull);
      expect(repo.normalizePhoneForIntegerColumnForTest(null), isNull);
    });
  });
}
