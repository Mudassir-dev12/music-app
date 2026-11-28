import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/diagnostics/error_log.dart';
import 'package:melodia/core/platform/error_log_store_stub.dart';

void main() {
  group('scrubSensitiveText', () {
    test('removes query strings from URLs', () {
      const raw = 'Failed GET https://music.example.com/audio/abc?t=secret_jwt&foo=bar';
      final scrubbed = scrubSensitiveText(raw);
      expect(scrubbed, contains('https://music.example.com/audio/abc?[REDACTED]'));
      expect(scrubbed, isNot(contains('secret_jwt')));
      expect(scrubbed, isNot(contains('foo=bar')));
    });

    test('redacts Bearer tokens, JWTs, emails, and passwords', () {
      const raw =
          'Auth error for user@example.com with Bearer eyJhbGciOiJIUzI1NiJ9.aaa.bbb and password=mysecret';
      final scrubbed = scrubSensitiveText(raw);
      expect(scrubbed, isNot(contains('user@example.com')));
      expect(scrubbed, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(scrubbed, isNot(contains('mysecret')));
      expect(scrubbed, contains('[EMAIL_REDACTED]'));
      expect(scrubbed, contains('Bearer [REDACTED]'));
      expect(scrubbed, contains('password=[REDACTED]'));
    });

    test('trims long strings to maxLength', () {
      final longStr = 'A' * 600;
      final scrubbed = scrubSensitiveText(longStr, maxLength: 100);
      expect(scrubbed.length, equals(103)); // 100 + '...'
    });
  });

  group('ErrorLogService', () {
    test('caps entries at 200 and clears cleanly', () async {
      final service = ErrorLogService(store: DefaultErrorLogStore());
      await service.init();

      for (int i = 0; i < 225; i++) {
        await service.record(Exception('err $i'), StackTrace.current);
      }

      expect(service.entries.length, equals(ErrorLogService.maxEntries));
      expect(service.entries.first.message, contains('err 25'));
      expect(service.entries.last.message, contains('err 224'));

      final report = service.formatReport();
      expect(report, contains('Melodia Diagnostic Report'));

      await service.clear();
      expect(service.entries, isEmpty);
    });
  });
}
