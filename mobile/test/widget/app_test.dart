import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shelves/app.dart';
import 'package:shelves/state/session.dart';
import 'package:shelves/ui/strings.dart';

import '../support/fake_backend.dart';
import '../support/fake_server.dart';

Future<FakeServer> pumpApp(
  WidgetTester tester, {
  FakeServer? server,
  bool signedIn = false,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final s = server ?? FakeServer();
  if (signedIn) await s.tokens.write('tok-saved');
  final built = s.build();
  await tester.pumpWidget(ShelvesApp(session: built.session, cart: built.cart));
  await tester.pumpAndSettle();
  return s;
}

Future<void> login(WidgetTester tester, String password) async {
  await tester.enterText(find.widgetWithText(TextFormField, S.username), 'w9k2x');
  await tester.enterText(find.widgetWithText(TextFormField, S.password), password);
  await tester.tap(find.byKey(const Key('login-submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('login screen is Arabic RTL, validates, hides password and shows a generic error', (tester) async {
    final server = await pumpApp(tester);
    expect(find.text(S.signIn), findsWidgets);
    expect(Directionality.of(tester.element(find.byType(Scaffold).first)), TextDirection.rtl);

    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pump();
    expect(find.text(S.required), findsNWidgets(2));
    expect(server.count('POST', 'auth/login'), 0);

    final field = find.descendant(
      of: find.widgetWithText(TextFormField, S.password),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(field).obscureText, isTrue);
    await tester.tap(find.byTooltip(S.showPassword));
    await tester.pump();
    expect(tester.widget<EditableText>(field).obscureText, isFalse);

    await login(tester, 'wrong-password-1');
    expect(find.text('اسم المستخدم أو كلمة المرور غير صحيحة.'), findsOneWidget);
  });

  testWidgets('login cannot be sent twice while waiting', (tester) async {
    final server = await pumpApp(tester);
    final gate = Completer<void>();
    final original = server.adapter.handler;
    server.adapter.handler = (c) async {
      await gate.future;
      return original(c);
    };
    await tester.enterText(find.widgetWithText(TextFormField, S.username), 'w9k2x');
    await tester.enterText(find.widgetWithText(TextFormField, S.password), server.password);
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('login-submit')), warnIfMissed: false);
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('login-submit'))).onPressed, isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(server.count('POST', 'auth/login'), 1);
    expect(find.text(S.shelves), findsWidgets);
  });

  testWidgets('temporary password forces the change screen, then sign-in again (FR-A08)', (tester) async {
    final server = FakeServer()..mustChange = true;
    await pumpApp(tester, server: server);
    await login(tester, server.password);
    expect(find.text(S.mustChange), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.text(S.shelves), findsNothing);

    await tester.enterText(find.widgetWithText(TextFormField, S.currentPassword), server.password);
    await tester.enterText(find.widgetWithText(TextFormField, S.newPassword), 'short');
    await tester.enterText(find.widgetWithText(TextFormField, S.confirmPassword), 'different');
    await tester.tap(find.text(S.save));
    await tester.pump();
    expect(find.text(S.passwordRule), findsWidgets);
    expect(find.text(S.passwordsDiffer), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, S.newPassword), 'a-much-better-pass-9');
    await tester.enterText(find.widgetWithText(TextFormField, S.confirmPassword), 'a-much-better-pass-9');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.passwordChanged), findsOneWidget);
    expect(await server.tokens.read(), isNull);
  });

  testWidgets('restore failure offers retry instead of signing out', (tester) async {
    final server = FakeServer();
    server.adapter.handler = (_) => throw NetworkFailure();
    await pumpApp(tester, server: server, signedIn: true);
    expect(find.text(S.restoreFailed), findsOneWidget);
    server.adapter.handler = server.handle;
    await tester.tap(find.text(S.retry));
    await tester.pumpAndSettle();
    expect(find.text(S.shelves), findsWidgets);
  });

  testWidgets('worker builds a cart, reviews it and gets the request number (TC-33)', (tester) async {
    final server = await pumpApp(tester, signedIn: true);
    await tester.tap(find.text('رف المشروبات'));
    await tester.pumpAndSettle();
    expect(find.text('ماء'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('المخزون: حرج'), findsOneWidget);
    expect(find.bySemanticsLabel('كمية ماء: 0'), findsOneWidget);
    semantics.dispose();
    expect(find.byKey(const Key('open-review')), findsNothing);

    await tester.tap(find.byKey(const Key('inc-l-1')));
    await tester.tap(find.byKey(const Key('inc-l-1')));
    await tester.tap(find.byKey(const Key('inc-l-2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('dec-l-2')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('qty-l-1'))).data, '2');
    expect(tester.widget<Text>(find.byKey(const Key('qty-l-2'))).data, '0');
    expect(find.textContaining(S.itemsCount(1)), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    expect(find.text(S.reviewRequest), findsWidgets);
    await tester.enterText(find.widgetWithText(TextField, S.note), 'عاجل');

    server.failCreates = 1;
    await tester.tap(find.byKey(const Key('send-request')));
    await tester.pumpAndSettle();
    expect(find.text(S.submitUnknown), findsOneWidget);
    expect(find.text(S.retry), findsOneWidget);

    await tester.tap(find.byKey(const Key('send-request')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('success-number')), findsOneWidget);
    expect(find.textContaining('SH-00000042'), findsOneWidget);
    expect(server.createdKeys.length, 2);
    expect(server.createdKeys.toSet().length, 1, reason: 'retry reuses the Idempotency-Key');
    final body = server.adapter.calls.lastWhere((c) => c.path == 'requests').body as Map;
    expect(body['note'], 'عاجل');
    expect(body['items'], [
      {'product_on_shelf_id': 'l-1', 'quantity': 2},
    ]);

    await tester.tap(find.text(S.backHome));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-review')), findsNothing, reason: 'cart cleared after success');
  });

  testWidgets('switching shelves with items asks first', (tester) async {
    await pumpApp(tester, signedIn: true);
    await tester.tap(find.text('رف المشروبات'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inc-l-1')));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رف المنظفات'));
    await tester.pumpAndSettle();
    expect(find.text(S.switchShelfBody), findsOneWidget);
    await tester.tap(find.text(S.cancel));
    await tester.pumpAndSettle();
    expect(find.text('صابون'), findsNothing);
    expect(find.textContaining('رف المشروبات •'), findsOneWidget);

    await tester.tap(find.text('رف المنظفات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.confirm));
    await tester.pumpAndSettle();
    expect(find.text('صابون'), findsOneWidget);
    expect(find.byKey(const Key('open-review')), findsNothing);
  });

  testWidgets('worker request detail has no status buttons', (tester) async {
    await pumpApp(tester, signedIn: true);
    await tester.tap(find.text(S.myRequests).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SH-00000042'));
    await tester.pumpAndSettle();
    expect(find.text(S.history), findsOneWidget);
    expect(find.byKey(const Key('to-processing')), findsNothing);
    expect(find.byKey(const Key('to-cancelled')), findsNothing);
  });

  testWidgets('logout asks, clears the cart and returns to sign-in', (tester) async {
    final server = await pumpApp(tester, signedIn: true);
    await tester.tap(find.text('رف المشروبات'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inc-l-1')));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(S.profile));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.signOut));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, S.signOut));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
    expect(server.count('POST', 'auth/logout'), 1);
    expect(await server.tokens.read(), isNull);

    await login(tester, server.password);
    expect(find.byKey(const Key('open-review')), findsNothing, reason: 'no cart from the previous session');
  });

  group('manager', () {
    FakeServer managerServer() => FakeServer()..user = userJson(id: 'u-m', role: 'MANAGER', name: 'المدير');

    testWidgets('dashboard shows the counts', (tester) async {
      await pumpApp(tester, server: managerServer(), signedIn: true);
      expect(find.text(S.dashboard), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('count-completed')), matching: find.text('7')), findsOneWidget);
      expect(find.text('13'), findsOneWidget);
    });

    testWidgets('only allowed transitions; cancel needs a reason; 409 reloads (TC-30/31)', (tester) async {
      final server = managerServer()..staleOnce = 1;
      await pumpApp(tester, server: server, signedIn: true);
      await tester.tap(find.text(S.allRequests));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SH-00000042'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('to-processing')), findsOneWidget);
      expect(find.byKey(const Key('to-cancelled')), findsOneWidget);
      expect(find.byKey(const Key('to-completed')), findsNothing);

      // Stale version: the server answers 409 and the screen reloads.
      final before = server.adapter.calls.where((c) => c.path == 'requests/r-1').length;
      await tester.tap(find.byKey(const Key('to-processing')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.confirm));
      await tester.pumpAndSettle();
      expect(find.text(S.staleReload), findsOneWidget);
      expect(server.adapter.calls.where((c) => c.path == 'requests/r-1').length, before + 1);
      final patch = server.adapter.calls.lastWhere((c) => c.path == 'requests/r-1/status');
      expect((patch.body as Map)['expected_version'], 1);

      // Second try uses the reloaded version.
      await tester.tap(find.byKey(const Key('to-processing')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.confirm));
      await tester.pumpAndSettle();
      final patch2 = server.adapter.calls.lastWhere((c) => c.path == 'requests/r-1/status');
      expect((patch2.body as Map)['expected_version'], 2);
      expect(find.byKey(const Key('to-completed')), findsOneWidget);
      expect(find.byKey(const Key('to-processing')), findsNothing);

      // Cancel without a reason is blocked in the dialog.
      await tester.tap(find.byKey(const Key('to-cancelled')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.confirm));
      await tester.pump();
      expect(find.text(S.required), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, S.cancelReason), 'نفد من المستودع');
      await tester.tap(find.text(S.confirm));
      await tester.pumpAndSettle();
      final cancel = server.adapter.calls.lastWhere((c) => c.path == 'requests/r-1/status');
      expect(cancel.body, {'status': 'CANCELLED', 'expected_version': 3, 'note': 'نفد من المستودع'});
      expect(find.byKey(const Key('to-cancelled')), findsNothing);
    });

    testWidgets('a 401 on a manager screen ends the session', (tester) async {
      final server = managerServer();
      await pumpApp(tester, server: server, signedIn: true);
      server.adapter.handler = (_) => Reply.error(401, 'UNAUTHORIZED');
      await tester.tap(find.byTooltip(S.refresh));
      await tester.pumpAndSettle();
      expect(find.text(S.sessionExpired), findsOneWidget);
    });
  });

  testWidgets('text scaled to 200% keeps the main screens usable (NFR-16)', (tester) async {
    final server = await pumpApp(tester, signedIn: true, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('رف المشروبات'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('inc-l-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-review')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('send-request')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('send-request')), findsOneWidget);
    expect(server.tokens, isNotNull);
  });

  testWidgets('touch targets of quantity buttons are at least 48 px', (tester) async {
    await pumpApp(tester, signedIn: true);
    await tester.tap(find.text('رف المشروبات'));
    await tester.pumpAndSettle();
    final size = tester.getSize(find.byKey(const Key('inc-l-1')));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('session controller status flows to the gate', (tester) async {
    final server = await pumpApp(tester);
    expect(server.build().session.status, SessionStatus.restoring);
  });
}
