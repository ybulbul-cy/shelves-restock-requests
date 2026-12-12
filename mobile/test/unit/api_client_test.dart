import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/core/api_client.dart';
import 'package:shelves/core/token_store.dart';
import 'package:shelves/data/models.dart';

import '../support/fake_backend.dart';

void main() {
  test('sends bearer token, never on login', () async {
    final adapter = FakeAdapter(
      (c) => c.path == 'auth/login'
          ? Reply(200, {'access_token': 'tok-new', 'token_type': 'bearer', 'expires_in': 3600, 'user': userJson()})
          : Reply(200, userJson()),
    );
    final tokens = MemoryTokenStore('tok-old');
    final api = fakeApi(adapter, tokens: tokens);
    await api.me();
    expect(adapter.calls.last.headers['Authorization'], 'Bearer tok-old');
    final r = await api.login('w9k2x', 'secret-pass-123');
    expect(adapter.calls.last.headers.containsKey('Authorization'), isFalse);
    expect(r.token, 'tok-new');
    expect(r.user.role, Role.worker);
  });

  test('maps the error envelope, details and Retry-After', () async {
    final adapter = FakeAdapter((c) => Reply.error(429, 'TOO_MANY_ATTEMPTS', headers: {'retry-after': '120'}));
    final api = fakeApi(adapter);
    try {
      await api.login('x', 'y');
      fail('expected error');
    } on ApiException catch (e) {
      expect(e.kind, ApiErrorKind.tooManyAttempts);
      expect(e.retryAfter, const Duration(seconds: 120));
      expect(e.requestId, 'rid');
    }
  });

  test('maps status codes to kinds', () async {
    final cases = <(int, String, ApiErrorKind)>[
      (401, 'INVALID_CREDENTIALS', ApiErrorKind.invalidCredentials),
      (401, 'UNAUTHORIZED', ApiErrorKind.unauthorized),
      (403, 'PASSWORD_CHANGE_REQUIRED', ApiErrorKind.passwordChangeRequired),
      (403, 'FORBIDDEN', ApiErrorKind.forbidden),
      (404, 'NOT_FOUND', ApiErrorKind.notFound),
      (409, 'CONFLICT', ApiErrorKind.conflict),
      (422, 'VALIDATION_ERROR', ApiErrorKind.validation),
      (413, 'BAD_REQUEST', ApiErrorKind.validation),
      (503, 'NOT_READY', ApiErrorKind.server),
    ];
    for (final (status, code, kind) in cases) {
      final api = fakeApi(
        FakeAdapter(
          (_) => Reply.error(
            status,
            code,
            details: [
              {'field': 'name', 'reason': 'duplicate'},
            ],
          ),
        ),
      );
      try {
        await api.dashboard();
        fail('expected error');
      } on ApiException catch (e) {
        expect(e.kind, kind, reason: '$status $code');
        expect(e.detailFor('name')?['reason'], 'duplicate');
      }
    }
  });

  test('transport failure is a network error', () async {
    final api = fakeApi(FakeAdapter((_) => throw NetworkFailure()));
    await expectLater(api.me(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)));
  });

  test('401 on an authenticated call notifies, on login it does not', () async {
    var notified = 0;
    final api = fakeApi(
      FakeAdapter((c) => Reply.error(401, c.path == 'auth/login' ? 'INVALID_CREDENTIALS' : 'UNAUTHORIZED')),
    );
    api.client.onUnauthorized = () => notified++;
    await expectLater(api.login('a', 'b'), throwsA(isA<ApiException>()));
    expect(notified, 0);
    await expectLater(api.me(), throwsA(isA<ApiException>()));
    expect(notified, 1);
  });

  test('query drops empty values and sends UTC timestamps', () async {
    final adapter = FakeAdapter((_) => Reply(200, page([])));
    final api = fakeApi(adapter);
    await api.requests(q: '  ', status: RequestStatus.processing, from: DateTime.utc(2026, 1, 2, 3));
    final q = adapter.calls.single.query;
    expect(q.containsKey('q'), isFalse);
    expect(q['status'], 'PROCESSING');
    expect(q['from'], '2026-01-02T03:00:00.000Z');
    expect(q['page_size'], '20');
  });

  test('createRequest sends the Idempotency-Key header and the item list', () async {
    final adapter = FakeAdapter((_) => Reply(201, requestJson()));
    final api = fakeApi(adapter);
    final d = await api.createRequest(shelfId: 's-1', items: {'l-1': 2}, note: '  ', idempotencyKey: 'k-1');
    final call = adapter.calls.single;
    expect(call.headers['Idempotency-Key'], 'k-1');
    expect(call.body, {
      'shelf_id': 's-1',
      'items': [
        {'product_on_shelf_id': 'l-1', 'quantity': 2},
      ],
    });
    expect(d.number, 'SH-00000042');
    expect(d.history.single.from, isNull);
  });

  test('changeStatus sends expected_version and note', () async {
    final adapter = FakeAdapter((_) => Reply(200, requestJson(status: 'CANCELLED', version: 2)));
    await fakeApi(adapter).changeStatus('r-1', to: RequestStatus.cancelled, expectedVersion: 1, note: ' نفد ');
    expect(adapter.calls.single.body, {'status': 'CANCELLED', 'expected_version': 1, 'note': 'نفد'});
  });
}
