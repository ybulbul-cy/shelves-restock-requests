import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/core/token_store.dart';
import 'package:shelves/state/session.dart';

import '../support/fake_backend.dart';

void main() {
  late FakeAdapter adapter;
  late MemoryTokenStore tokens;
  late SessionController session;
  var signOuts = 0;

  setUp(() {
    signOuts = 0;
    adapter = FakeAdapter((_) => Reply(200, userJson()));
    tokens = MemoryTokenStore();
    session = SessionController(
      api: fakeApi(adapter, tokens: tokens),
      tokens: tokens,
    )..onSignedOut(() => signOuts++);
  });

  test('no saved token goes to sign-in without calling the server', () async {
    await session.restore();
    expect(session.status, SessionStatus.signedOut);
    expect(adapter.calls, isEmpty);
  });

  test('valid saved token restores the user', () async {
    await tokens.write('tok');
    await session.restore();
    expect(session.status, SessionStatus.signedIn);
    expect(session.user!.username, 'w9k2x');
  });

  test('invalid saved token is deleted (§9.1)', () async {
    await tokens.write('bad');
    adapter.handler = (_) => Reply.error(401, 'UNAUTHORIZED');
    await session.restore();
    expect(session.status, SessionStatus.signedOut);
    expect(await tokens.read(), isNull);
  });

  test('network failure during restore offers retry and keeps the token', () async {
    await tokens.write('tok');
    adapter.handler = (_) => throw NetworkFailure();
    await session.restore();
    expect(session.status, SessionStatus.restoreFailed);
    expect(await tokens.read(), 'tok');
    adapter.handler = (_) => Reply(200, userJson());
    await session.restore();
    expect(session.status, SessionStatus.signedIn);
  });

  test('login stores the token; logout revokes and clears', () async {
    adapter.handler = (c) => switch (c.path) {
      'auth/login' => Reply(200, {
        'access_token': 'tok-1',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': userJson(),
      }),
      'auth/logout' => Reply(200, {'status': 'ok', 'message': 'ok'}),
      _ => Reply(404),
    };
    await session.login('w9k2x', 'p' * 12);
    expect(await tokens.read(), 'tok-1');
    expect(await session.logout(), isTrue);
    expect(await tokens.read(), isNull);
    expect(session.status, SessionStatus.signedOut);
    expect(signOuts, 1);
    expect(adapter.calls.last.headers['Authorization'], 'Bearer tok-1');
  });

  test('logout without network still clears locally and says so (FR-A06)', () async {
    await tokens.write('tok');
    await session.restore();
    adapter.handler = (_) => throw NetworkFailure();
    expect(await session.logout(), isFalse);
    expect(await tokens.read(), isNull);
    expect(session.notice, SessionNotice.logoutNotConfirmed);
  });

  test('a 401 while signed in ends the session as expired', () async {
    await tokens.write('tok');
    await session.restore();
    adapter.handler = (_) => Reply.error(401, 'UNAUTHORIZED');
    await expectLater(session.api.dashboard(), throwsA(anything));
    expect(session.status, SessionStatus.signedOut);
    expect(session.notice, SessionNotice.expired);
    expect(signOuts, 1);
    expect(await tokens.read(), isNull);
  });

  test('password change signs out and asks to sign in again', () async {
    await tokens.write('tok');
    await session.restore();
    adapter.handler = (_) => Reply(200, {'status': 'ok', 'message': 'ok'});
    await session.changePassword('old-password-1', 'new-password-12');
    expect(session.status, SessionStatus.signedOut);
    expect(session.notice, SessionNotice.passwordChanged);
    expect(await tokens.read(), isNull);
  });
}
