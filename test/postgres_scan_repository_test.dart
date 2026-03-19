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

    test('isTransientErrorForTest detects retryable errors', () {
      expect(
        repo.isTransientErrorForTest(Exception('SocketException')),
        isTrue,
      );
      expect(repo.isTransientErrorForTest(Exception('timeout')), isTrue);
      expect(
        repo.isTransientErrorForTest(
          Exception('password authentication failed'),
        ),
        isFalse,
      );
    });

    test('retryDelayForTest grows exponentially', () {
      final d0 = repo.retryDelayForTest(0);
      final d1 = repo.retryDelayForTest(1);
      final d2 = repo.retryDelayForTest(2);

      expect(d0.inMilliseconds, 350);
      expect(d1.inMilliseconds, 700);
      expect(d2.inMilliseconds, 1400);
    });
  });
}
