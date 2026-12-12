import 'package:shelves/core/token_store.dart';
import 'package:shelves/state/cart.dart';
import 'package:shelves/state/session.dart';

import 'fake_backend.dart';

/// Small in-memory stand-in for the API, enough to drive the screens.
class FakeServer {
  FakeServer() {
    adapter = FakeAdapter(handle);
  }

  late final FakeAdapter adapter;
  final tokens = MemoryTokenStore();
  Map<String, dynamic> user = userJson();
  bool mustChange = false;
  String password = 'correct-horse-77';
  final shelves = [shelfJson('s-1', 'A-01', 'رف المشروبات'), shelfJson('s-2', 'B-02', 'رف المنظفات')];
  final links = {
    's-1': [linkJson('l-1', 's-1', 'ماء'), linkJson('l-2', 's-1', 'عصير', stock: 'CRITICAL', current: 1)],
    's-2': [linkJson('l-3', 's-2', 'صابون', stock: 'AVAILABLE', current: 20)],
  };
  Map<String, dynamic> request = requestJson();
  final products = <Map<String, dynamic>>[
    {'id': 'p-1', 'sku': 'SKU-1', 'name': 'ماء', 'unit': 'علبة', 'is_active': true, 'created_at': t0, 'updated_at': t0},
    {'id': 'p-9', 'sku': 'SKU-9', 'name': 'قهوة', 'unit': 'كيس', 'is_active': true, 'created_at': t0, 'updated_at': t0},
  ];
  final workers = <Map<String, dynamic>>[
    {...userJson(id: 'u-w2', name: 'عامل ثان'), 'created_at': t0, 'updated_at': t0},
  ];
  final takenSkus = {'SKU-1'};
  int failCreates = 0;
  int staleOnce = 0;
  final createdKeys = <String>[];

  Reply handle(Call c) {
    if (c.path == 'auth/login') {
      final b = c.body as Map;
      if (b['password'] != password) return Reply.error(401, 'INVALID_CREDENTIALS');
      return Reply(200, {
        'access_token': 'tok-${DateTime.now().microsecondsSinceEpoch}',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {...user, 'must_change_password': mustChange},
      });
    }
    if (c.headers['Authorization'] == null) return Reply.error(401, 'UNAUTHORIZED');
    switch ((c.method, c.path)) {
      case ('GET', 'auth/me'):
        return Reply(200, {...user, 'must_change_password': mustChange});
      case ('POST', 'auth/change-password'):
        final b = c.body as Map;
        if (b['current_password'] != password) {
          return Reply.error(
            422,
            'VALIDATION_ERROR',
            details: [
              {'field': 'current_password', 'reason': 'incorrect'},
            ],
          );
        }
        password = b['new_password'] as String;
        mustChange = false;
        return Reply(200, {'status': 'ok', 'message': 'ok'});
      case ('POST', 'auth/logout'):
        return Reply(200, {'status': 'ok', 'message': 'ok'});
      case ('GET', 'shelves'):
        return Reply(200, page(shelves));
      case ('POST', 'shelves'):
        final b = Map<String, dynamic>.from(c.body as Map);
        final sh = shelfJson('s-${shelves.length + 1}', b['code'] as String, b['name'] as String);
        shelves.add(sh);
        return Reply(201, sh);
      case ('GET', 'products'):
        return Reply(200, page(products));
      case ('POST', 'products'):
        final b = Map<String, dynamic>.from(c.body as Map);
        if (takenSkus.contains(b['sku'])) {
          return Reply.error(
            409,
            'CONFLICT',
            details: [
              {'field': 'sku', 'reason': 'duplicate'},
            ],
          );
        }
        final pr = {...b, 'id': 'p-${products.length + 10}', 'is_active': true, 'created_at': t0, 'updated_at': t0};
        products.add(pr);
        return Reply(201, pr);
      case ('GET', 'users'):
        return Reply(200, page(workers));
      case ('POST', 'users'):
        final b = Map<String, dynamic>.from(c.body as Map);
        final u = {
          ...userJson(id: 'u-${workers.length + 5}', name: b['display_name'] as String, mustChange: true),
          'username': b['username'],
          'created_at': t0,
          'updated_at': t0,
        };
        workers.add(u);
        return Reply(201, u);
      case ('GET', 'dashboard/summary'):
        return Reply(200, {'PENDING': 3, 'PROCESSING': 1, 'COMPLETED': 7, 'CANCELLED': 2, 'total': 13});
      case ('GET', 'requests'):
        return Reply(200, page([request]));
      case ('POST', 'requests'):
        createdKeys.add(c.headers['Idempotency-Key'] as String);
        if (failCreates > 0) {
          failCreates--;
          throw NetworkFailure();
        }
        return Reply(201, request);
    }
    final m = RegExp(r'^shelves/([^/]+)/products$').firstMatch(c.path);
    if (m != null && c.method == 'GET') return Reply(200, page(links[m.group(1)] ?? []));
    if (m != null && c.method == 'POST') {
      final b = c.body as Map;
      final l = {
        ...linkJson('l-${b['product_id']}', m.group(1)!, 'جديد', current: b['current_quantity'] as int),
        'product_id': b['product_id'],
        'critical_threshold': b['critical_threshold'],
        'low_threshold': b['low_threshold'],
      };
      (links[m.group(1)!] ??= []).add(l);
      return Reply(201, l);
    }
    final patch = RegExp(r'^(products|shelves|users)/([^/]+)$').firstMatch(c.path);
    if (patch != null && c.method == 'PATCH') {
      final list = switch (patch.group(1)) {
        'products' => products,
        'shelves' => shelves,
        _ => workers,
      };
      final i = list.indexWhere((e) => e['id'] == patch.group(2));
      list[i] = {...list[i], ...Map<String, dynamic>.from(c.body as Map)};
      return Reply(200, list[i]);
    }
    final lp = RegExp(r'^shelves/([^/]+)/products/([^/]+)$').firstMatch(c.path);
    if (lp != null && c.method == 'PATCH') {
      final list = links[lp.group(1)]!;
      final i = list.indexWhere((e) => e['id'] == lp.group(2));
      list[i] = {...list[i], ...Map<String, dynamic>.from(c.body as Map)};
      return Reply(200, list[i]);
    }
    if (RegExp(r'^users/[^/]+/reset-password$').hasMatch(c.path)) return Reply(200, workers.first);
    if (RegExp(r'^requests/[^/]+$').hasMatch(c.path)) return Reply(200, request);
    if (RegExp(r'^requests/[^/]+/status$').hasMatch(c.path)) {
      final b = c.body as Map;
      if (staleOnce > 0) {
        staleOnce--;
        request = {...request, 'version': (request['version'] as int) + 1};
        return Reply.error(
          409,
          'CONFLICT',
          details: [
            {'field': 'expected_version', 'reason': 'stale', 'current_version': request['version']},
          ],
        );
      }
      if (b['status'] == 'CANCELLED' && (b['note'] == null)) {
        return Reply.error(
          422,
          'VALIDATION_ERROR',
          details: [
            {'field': 'note', 'reason': 'required_for_cancel'},
          ],
        );
      }
      request = {...request, 'status': b['status'], 'version': (request['version'] as int) + 1};
      return Reply(200, request);
    }
    return Reply.error(404, 'NOT_FOUND');
  }

  ({SessionController session, CartController cart}) build() {
    final api = fakeApi(adapter, tokens: tokens);
    return (session: SessionController(api: api, tokens: tokens), cart: CartController(api));
  }

  int count(String method, String path) => adapter.calls.where((c) => c.method == method && c.path == path).length;
}
