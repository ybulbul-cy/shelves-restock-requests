// UI journey against a real SHELVES API (TC-45 without the APK install step).
// The real app widgets talk to the real backend over HTTP; only the token store
// is in memory. Runs only when the same SHELVES_E2E_* variables as
// api_e2e_test.dart are set; see docs/TESTING.md.
@Tags(['e2e'])
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shelves/app.dart';
import 'package:shelves/core/api_client.dart';
import 'package:shelves/core/config.dart';
import 'package:shelves/core/token_store.dart';
import 'package:shelves/data/models.dart';
import 'package:shelves/data/shelves_api.dart';
import 'package:shelves/state/cart.dart';
import 'package:shelves/state/session.dart';
import 'package:shelves/ui/screens/request_screens.dart';
import 'package:shelves/ui/strings.dart';

final env = Platform.environment;
final baseUrl = env['SHELVES_E2E_BASE_URL'];
final managerUser = env['SHELVES_E2E_MANAGER_USER'];
final managerPass = env['SHELVES_E2E_MANAGER_PASS'];

String rnd(int n) {
  final r = Random.secure();
  const a = 'abcdefghijkmnpqrstuvwxyz23456789';
  return List.generate(n, (_) => a[r.nextInt(a.length)]).join();
}

/// Lets real network I/O finish, then rebuilds, until [finder] shows up.
Future<void> waitFor(WidgetTester tester, Finder finder, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 400));
      return;
    }
  }
  fail('timed out waiting for $finder');
}

Future<void> waitGone(WidgetTester tester, Finder finder, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('timed out waiting for $finder to go away');
}

Future<void> tapAndWait(WidgetTester tester, Finder target, Finder expected) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await waitFor(tester, expected);
}

Future<void> signIn(WidgetTester tester, String user, String pass, Finder expected) async {
  await waitFor(tester, find.byKey(const Key('login-submit')));
  await tester.enterText(find.widgetWithText(TextFormField, S.username), user);
  await tester.enterText(find.widgetWithText(TextFormField, S.password), pass);
  await tapAndWait(tester, find.byKey(const Key('login-submit')), expected);
}

Future<void> signOut(WidgetTester tester) async {
  await tapAndWait(tester, find.byTooltip(S.profile), find.text(S.signOut));
  await tester.tap(find.text(S.signOut).last);
  await tester.pumpAndSettle();
  await tapAndWait(tester, find.widgetWithText(FilledButton, S.signOut), find.byKey(const Key('login-submit')));
}

Future<void> search(WidgetTester tester, String q, Finder expected) async {
  await tester.enterText(find.byType(TextField).first, q);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await waitFor(tester, expected);
}

void main() {
  final skip = (baseUrl == null || managerUser == null || managerPass == null)
      ? 'set SHELVES_E2E_BASE_URL, SHELVES_E2E_MANAGER_USER, SHELVES_E2E_MANAGER_PASS'
      : false;

  setUpAll(() => HttpOverrides.global = null);

  testWidgets(
    'manager creates a worker, worker orders, manager completes, worker sees it',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final cfg = AppConfig.parse(baseUrl!, release: false);
      final tag = rnd(6);
      final tokens = MemoryTokenStore();
      final api = ShelvesApi(ApiClient(baseUrl: cfg.baseUrl, tokens: tokens));
      final session = SessionController(api: api, tokens: tokens);
      final cart = CartController(api);

      // Catalog for this run, made through the API by a separate manager session.
      final setupTokens = MemoryTokenStore();
      final setup = ShelvesApi(ApiClient(baseUrl: cfg.baseUrl, tokens: setupTokens));
      late String shelfName;
      await tester.runAsync(() async {
        await SessionController(api: setup, tokens: setupTokens).login(managerUser!, managerPass!);
        final p = await setup.createProduct(sku: 'ui-$tag', name: 'صنف واجهة $tag', unit: 'علبة');
        shelfName = 'رف واجهة $tag';
        final s = await setup.createShelf(code: 'ui-$tag', name: shelfName, location: null);
        await setup.createLink(s.id, productId: p.id, current: 1, critical: 2, low: 6);
      });

      await tester.pumpWidget(ShelvesApp(session: session, cart: cart));

      // 1. Manager signs in through the UI and creates the worker.
      await signIn(tester, managerUser!, managerPass!, find.text(S.workers));
      await tapAndWait(tester, find.text(S.workers), find.byTooltip('عامل جديد'));
      await tapAndWait(tester, find.byTooltip('عامل جديد'), find.byKey(const Key('form-save')));
      final workerUser = 'u$tag.${rnd(4)}';
      final temp = 'Tmp-${rnd(8)}-${rnd(6)}';
      final finalPass = 'Fin-${rnd(10)}-${rnd(6)}';
      await tester.enterText(find.widgetWithText(TextFormField, S.username), workerUser);
      await tester.enterText(find.widgetWithText(TextFormField, S.displayName), 'عامل $tag');
      await tester.enterText(find.widgetWithText(TextFormField, S.temporaryPassword), temp);
      await tester.tap(find.byKey(const Key('form-save')));
      await waitGone(tester, find.byKey(const Key('form-save')));
      await waitFor(tester, find.text('عامل $tag'));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await signOut(tester);

      // 2. Worker signs in with the temporary password and must change it.
      await signIn(tester, workerUser, temp, find.text(S.mustChange));
      await tester.enterText(find.widgetWithText(TextFormField, S.currentPassword), temp);
      await tester.enterText(find.widgetWithText(TextFormField, S.newPassword), finalPass);
      await tester.enterText(find.widgetWithText(TextFormField, S.confirmPassword), finalPass);
      await tester.tap(find.widgetWithText(FilledButton, S.save));
      await waitGone(tester, find.text(S.mustChange));
      await waitFor(tester, find.byKey(const Key('login-submit')));
      await signIn(tester, workerUser, finalPass, find.text(S.myRequests));

      // 3. Worker finds the shelf, adds 3 units and sends the request.
      await search(tester, tag, find.text(shelfName));
      await tapAndWait(tester, find.text(shelfName), find.text('صنف واجهة $tag'));
      final inc = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('inc-'),
      );
      for (var i = 0; i < 3; i++) {
        await tester.tap(inc.first);
        await tester.pump();
      }
      await tapAndWait(tester, find.byKey(const Key('open-review')), find.byKey(const Key('send-request')));
      await tester.enterText(find.widgetWithText(TextField, S.note), 'طلب من اختبار الواجهة');
      await tapAndWait(tester, find.byKey(const Key('send-request')), find.byKey(const Key('success-number')));
      final number = RegExp(r'SH-\d{8,}')
          .firstMatch(tester.widget<Text>(find.byKey(const Key('success-number'))).data!)!
          .group(0)!;
      await tester.tap(find.text(S.backHome));
      await tester.pumpAndSettle();
      await signOut(tester);

      // 4. Manager finds the request by number and completes it.
      await signIn(tester, managerUser!, managerPass!, find.text(S.allRequests));
      await tapAndWait(tester, find.text(S.allRequests), find.text(S.allStatuses));
      final tile = find.descendant(of: find.byType(RequestTile), matching: find.text(number));
      await search(tester, number, tile);
      await tapAndWait(tester, tile, find.byKey(const Key('to-processing')));
      await tapAndWait(tester, find.byKey(const Key('to-processing')), find.text(S.confirm));
      await tapAndWait(tester, find.text(S.confirm), find.byKey(const Key('to-completed')));
      await tapAndWait(tester, find.byKey(const Key('to-completed')), find.text(S.confirm));
      await tapAndWait(tester, find.text(S.confirm), find.text(S.status(RequestStatus.completed)));
      expect(find.byKey(const Key('to-completed')), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await signOut(tester);

      // 5. Worker sees COMPLETED in their own list.
      await signIn(tester, workerUser, finalPass, find.text(S.myRequests));
      await tapAndWait(tester, find.text(S.myRequests).last, tile);
      await tapAndWait(tester, tile, find.text(S.history));
      expect(find.text(S.status(RequestStatus.completed)), findsWidgets);
      expect(find.byKey(const Key('to-processing')), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await signOut(tester);
      expect(await tester.runAsync(tokens.read), isNull);
      // Let the HTTP client's own timeout timers lapse in fake time.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    },
    skip: skip != false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
