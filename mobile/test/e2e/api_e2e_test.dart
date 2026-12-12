// End-to-end check of the app's data layer against a real SHELVES API.
// Runs only when SHELVES_E2E_BASE_URL and the manager credentials are set;
// see docs/TESTING.md. It creates its own random catalog and worker.
@Tags(['e2e'])
library;

import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/core/api_client.dart';
import 'package:shelves/core/config.dart';
import 'package:shelves/core/token_store.dart';
import 'package:shelves/data/models.dart';
import 'package:shelves/data/shelves_api.dart';
import 'package:shelves/state/cart.dart';
import 'package:shelves/state/session.dart';

final env = Platform.environment;
final baseUrl = env['SHELVES_E2E_BASE_URL'];
final managerUser = env['SHELVES_E2E_MANAGER_USER'];
final managerPass = env['SHELVES_E2E_MANAGER_PASS'];

String rnd(int n) {
  final r = Random.secure();
  return List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
}

({SessionController session, ShelvesApi api, MemoryTokenStore tokens}) client() {
  final tokens = MemoryTokenStore();
  final api = ShelvesApi(ApiClient(baseUrl: AppConfig.parse(baseUrl!, release: false).baseUrl, tokens: tokens));
  return (session: SessionController(api: api, tokens: tokens), api: api, tokens: tokens);
}

void main() {
  final skip = (baseUrl == null || managerUser == null || managerPass == null)
      ? 'set SHELVES_E2E_BASE_URL, SHELVES_E2E_MANAGER_USER, SHELVES_E2E_MANAGER_PASS'
      : false;

  setUpAll(() => HttpOverrides.global = null);

  test(
    'full journey through the app data layer',
    () async {
      final m = client();
      final w = client();

      // Manager signs in and prepares data.
      final manager = await m.session.login(managerUser!, managerPass!);
      expect(manager.role, Role.manager);
      final tag = rnd(6);
      final product = await m.api.createProduct(sku: 'E2E-$tag', name: 'صنف تجريبي $tag', unit: 'علبة');
      final shelf = await m.api.createShelf(code: 'E2E-$tag', name: 'رف تجريبي $tag', location: 'ممر 9');
      final link = await m.api.createLink(shelf.id, productId: product.id, current: 4, critical: 2, low: 8);
      expect(link.stockStatus, StockStatus.low);

      // Duplicate SKU gives a conflict that names the field.
      try {
        await m.api.createProduct(sku: 'E2E-$tag', name: 'x', unit: 'y');
        fail('expected conflict');
      } on ApiException catch (e) {
        expect(e.kind, ApiErrorKind.conflict);
        expect(e.detailFor('sku')?['reason'], 'duplicate');
      }

      final username = 'w${rnd(10)}';
      final temp = 'Tmp-${rnd(16)}';
      final worker = await m.api.createWorker(username: username, displayName: 'عامل $tag', temporaryPassword: temp);
      expect(worker.mustChangePassword, isTrue);

      // Worker with a temporary password is limited until it is changed (TC-10).
      final first = await w.session.login(username, temp);
      expect(first.mustChangePassword, isTrue);
      await expectLater(
        w.api.shelves(),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.passwordChangeRequired)),
      );
      final oldToken = await w.tokens.read();
      final real = 'Real-${rnd(20)}';
      await w.session.changePassword(temp, real);
      expect(w.session.status, SessionStatus.signedOut);
      // The token from before the change no longer works (TC-07).
      await w.tokens.write(oldToken!);
      await expectLater(
        w.api.me(),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
      );
      await w.tokens.clear();
      await w.session.login(username, real);
      expect(w.session.user!.mustChangePassword, isFalse);

      // Worker finds the shelf and its product.
      final shelves = await w.api.shelves(q: 'E2E-$tag');
      expect(shelves.items.single.id, shelf.id);
      final products = await w.api.shelfProducts(shelf.id);
      expect(products.items.single.id, link.id);

      // Submit, losing the first response after the server saved it (TC-34).
      var dropped = false;
      w.api.client.dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (res, h) {
            if (!dropped && res.requestOptions.method == 'POST' && res.requestOptions.path == 'requests') {
              dropped = true;
              h.reject(DioException(requestOptions: res.requestOptions, type: DioExceptionType.receiveTimeout));
              return;
            }
            h.next(res);
          },
        ),
      );
      final cart = CartController(w.api);
      expect(cart.selectShelf(shelves.items.single), isTrue);
      cart.setQuantity(products.items.single, 3);
      cart.setNote('  اختبار   شامل  ');
      await expectLater(cart.submit(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', true)));
      expect(dropped, isTrue);
      expect(cart.isEmpty, isFalse, reason: 'no success claimed before confirmation');
      final created = await cart.submit();
      expect(cart.isEmpty, isTrue);
      expect(created.status, RequestStatus.pending);
      expect(created.version, 1);
      expect(created.items.single.quantity, 3);
      expect(created.number, startsWith('SH-'));
      final mine = await w.api.requests();
      expect(mine.items.where((r) => r.id == created.id).length, 1);
      expect(mine.total, 1, reason: 'the retry did not create a second request');

      // Manager processes it; a stale version is refused (TC-31).
      final byNumber = await m.api.requests(q: created.number);
      expect(byNumber.items.single.id, created.id);
      final processing = await m.api.changeStatus(created.id, to: RequestStatus.processing, expectedVersion: 1);
      expect(processing.version, 2);
      await expectLater(
        m.api.changeStatus(created.id, to: RequestStatus.completed, expectedVersion: 1),
        throwsA(isA<ApiException>().having((e) => e.detailFor('expected_version')?['reason'], 'reason', 'stale')),
      );
      await expectLater(
        m.api.changeStatus(created.id, to: RequestStatus.cancelled, expectedVersion: 2),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.validation)),
      );
      final done = await m.api.changeStatus(created.id, to: RequestStatus.completed, expectedVersion: 2, note: 'تم');
      expect(done.status, RequestStatus.completed);
      expect(done.history.map((h) => h.to), [RequestStatus.pending, RequestStatus.processing, RequestStatus.completed]);

      // Completing does not move stock (TC-32).
      final after = await m.api.shelfProducts(shelf.id);
      expect(after.items.single.currentQuantity, 4);

      // Worker sees the result and cannot change status (TC-06).
      final seen = await w.api.request(created.id);
      expect(seen.status, RequestStatus.completed);
      await expectLater(
        w.api.changeStatus(created.id, to: RequestStatus.cancelled, expectedVersion: 3, note: 'x'),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.forbidden)),
      );
      final dash = await m.api.dashboard();
      expect(dash.counts[RequestStatus.completed], greaterThanOrEqualTo(1));

      // Logout revokes the token on the server (TC-08).
      final token = await w.tokens.read();
      expect(await w.session.logout(), isTrue);
      await w.tokens.write(token!);
      await expectLater(
        w.api.me(),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
      );

      // Clean-up that keeps history: archive the test data.
      await m.api.updateWorker(worker.id, {'is_active': false});
      await m.api.updateLink(shelf.id, link.id, {'is_active': false});
      await m.api.updateShelf(shelf.id, {'is_active': false});
      await m.api.updateProduct(product.id, {'is_active': false});
      expect(await m.session.logout(), isTrue);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
