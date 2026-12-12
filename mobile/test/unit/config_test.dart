import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/core/config.dart';
import 'package:shelves/core/ids.dart';

void main() {
  group('AppConfig', () {
    test('accepts https and trims a trailing slash', () {
      final c = AppConfig.parse('https://api.example.invalid/api/v1/', release: true);
      expect(c.baseUrl.toString(), 'https://api.example.invalid/api/v1');
    });

    test('release rejects http (NFR-01)', () {
      expect(() => AppConfig.parse('http://10.0.2.2:8000/api/v1', release: true), throwsA(isA<ConfigError>()));
    });

    test('debug allows http for a local server', () {
      expect(AppConfig.parse('http://10.0.2.2:8000/api/v1', release: false).baseUrl.port, 8000);
    });

    test('rejects empty, relative, credentials, query and fragment', () {
      for (final bad in [
        '',
        '   ',
        'api/v1',
        'ftp://x.invalid',
        'https://user:pw@x.invalid/api',
        'https://x.invalid/api?a=1',
        'https://x.invalid/api#f',
      ]) {
        expect(() => AppConfig.parse(bad, release: true), throwsA(isA<ConfigError>()), reason: bad);
      }
    });
  });

  test('uuidV4 is a valid random version 4 UUID', () {
    final re = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    final seen = <String>{};
    for (var i = 0; i < 500; i++) {
      final id = uuidV4();
      expect(re.hasMatch(id), isTrue, reason: id);
      seen.add(id);
    }
    expect(seen.length, 500);
  });
}
