import '../core/api_client.dart';
import 'models.dart';

/// Typed access to the SHELVES REST API (/api/v1).
class ShelvesApi {
  ShelvesApi(this.client);

  final ApiClient client;

  static const int pageSize = 20;

  Map<String, dynamic> _m(Object? d) => d as Map<String, dynamic>;

  // ---------------------------------------------------------------- auth
  Future<LoginResult> login(String username, String password) async {
    final j = _m(await client.post('auth/login', body: {'username': username, 'password': password}, auth: false));
    return LoginResult(j['access_token'] as String, j['expires_in'] as int, User.fromJson(_m(j['user'])));
  }

  Future<User> me() async => User.fromJson(_m(await client.get('auth/me')));

  Future<void> changePassword(String current, String next) =>
      client.post('auth/change-password', body: {'current_password': current, 'new_password': next});

  Future<void> logout() => client.post('auth/logout');

  // ---------------------------------------------------------------- shelves & products
  Future<PageResult<Shelf>> shelves({int page = 1, String? q, bool? isActive}) async => PageResult.fromJson(
    _m(await client.get('shelves', query: {'page': page, 'page_size': pageSize, 'q': q, 'is_active': isActive})),
    Shelf.fromJson,
  );

  Future<Shelf> createShelf({required String code, required String name, String? location}) async =>
      Shelf.fromJson(_m(await client.post('shelves', body: {'code': code, 'name': name, 'location': ?location})));

  Future<Shelf> updateShelf(String id, Map<String, dynamic> changes) async =>
      Shelf.fromJson(_m(await client.patch('shelves/$id', body: changes)));

  Future<PageResult<ShelfProduct>> shelfProducts(
    String shelfId, {
    int page = 1,
    String? q,
    StockStatus? stock,
    bool? isActive,
  }) async => PageResult.fromJson(
    _m(
      await client.get(
        'shelves/$shelfId/products',
        query: {
          'page': page,
          'page_size': pageSize,
          'q': q,
          'stock_status': stock?.name.toUpperCase(),
          'is_active': isActive,
        },
      ),
    ),
    ShelfProduct.fromJson,
  );

  Future<ShelfProduct> createLink(
    String shelfId, {
    required String productId,
    required int current,
    required int critical,
    required int low,
  }) async => ShelfProduct.fromJson(
    _m(
      await client.post(
        'shelves/$shelfId/products',
        body: {
          'product_id': productId,
          'current_quantity': current,
          'critical_threshold': critical,
          'low_threshold': low,
        },
      ),
    ),
  );

  Future<ShelfProduct> updateLink(String shelfId, String linkId, Map<String, dynamic> changes) async =>
      ShelfProduct.fromJson(_m(await client.patch('shelves/$shelfId/products/$linkId', body: changes)));

  Future<PageResult<Product>> products({int page = 1, String? q, bool? isActive}) async => PageResult.fromJson(
    _m(await client.get('products', query: {'page': page, 'page_size': pageSize, 'q': q, 'is_active': isActive})),
    Product.fromJson,
  );

  Future<Product> createProduct({required String sku, required String name, required String unit}) async =>
      Product.fromJson(_m(await client.post('products', body: {'sku': sku, 'name': name, 'unit': unit})));

  Future<Product> updateProduct(String id, Map<String, dynamic> changes) async =>
      Product.fromJson(_m(await client.patch('products/$id', body: changes)));

  // ---------------------------------------------------------------- requests
  /// Creates a request. [idempotencyKey] must stay the same when the same
  /// content is sent again after a timeout (FR-R07).
  Future<RequestDetail> createRequest({
    required String shelfId,
    required Map<String, int> items,
    String? note,
    required String idempotencyKey,
  }) async => RequestDetail.fromJson(
    _m(
      await client.post(
        'requests',
        headers: {'Idempotency-Key': idempotencyKey},
        body: {
          'shelf_id': shelfId,
          'items': [
            for (final e in items.entries) {'product_on_shelf_id': e.key, 'quantity': e.value},
          ],
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      ),
    ),
  );

  Future<PageResult<RequestSummary>> requests({
    int page = 1,
    RequestStatus? status,
    String? shelfId,
    String? workerId,
    String? q,
    DateTime? from,
    DateTime? to,
  }) async => PageResult.fromJson(
    _m(
      await client.get(
        'requests',
        query: {
          'page': page,
          'page_size': pageSize,
          'status': status == null ? null : statusWire(status),
          'shelf_id': shelfId,
          'worker_id': workerId,
          'q': q,
          'from': from,
          'to': to,
        },
      ),
    ),
    RequestSummary.fromJson,
  );

  Future<RequestDetail> request(String id) async => RequestDetail.fromJson(_m(await client.get('requests/$id')));

  Future<RequestDetail> changeStatus(
    String id, {
    required RequestStatus to,
    required int expectedVersion,
    String? note,
  }) async => RequestDetail.fromJson(
    _m(
      await client.patch(
        'requests/$id/status',
        body: {
          'status': statusWire(to),
          'expected_version': expectedVersion,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      ),
    ),
  );

  Future<DashboardSummary> dashboard() async => DashboardSummary.fromJson(_m(await client.get('dashboard/summary')));

  // ---------------------------------------------------------------- workers
  Future<PageResult<User>> workers({int page = 1, String? q, bool? isActive}) async => PageResult.fromJson(
    _m(await client.get('users', query: {'page': page, 'page_size': pageSize, 'q': q, 'is_active': isActive})),
    User.fromJson,
  );

  Future<User> createWorker({
    required String username,
    required String displayName,
    required String temporaryPassword,
  }) async => User.fromJson(
    _m(
      await client.post(
        'users',
        body: {'username': username, 'display_name': displayName, 'temporary_password': temporaryPassword},
      ),
    ),
  );

  Future<User> updateWorker(String id, Map<String, dynamic> changes) async =>
      User.fromJson(_m(await client.patch('users/$id', body: changes)));

  Future<void> resetWorkerPassword(String id, String temporaryPassword) =>
      client.post('users/$id/reset-password', body: {'temporary_password': temporaryPassword});
}
