import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:shelves/core/api_client.dart';
import 'package:shelves/core/token_store.dart';
import 'package:shelves/data/shelves_api.dart';

class Call {
  Call(this.method, this.path, this.query, this.body, this.headers);
  final String method;
  final String path;
  final Map<String, dynamic> query;
  final Object? body;
  final Map<String, dynamic> headers;
}

class Reply {
  Reply(this.status, [this.body, this.headers = const {}]);
  final int status;
  final Object? body;
  final Map<String, String> headers;

  static Reply error(int status, String code, {List<Map<String, dynamic>> details = const [], Map<String, String> headers = const {}}) =>
      Reply(status, {
        'error': {'code': code, 'message': code, 'details': details, 'request_id': 'rid'},
      }, headers);
}

/// Thrown by a handler to simulate a transport failure (timeout, no network).
class NetworkFailure implements Exception {}

typedef Handler = FutureOr<Reply> Function(Call call);

/// Dio adapter that answers from a function, so the real ApiClient and
/// ShelvesApi run unchanged in tests.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);
  Handler handler;
  final List<Call> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final call = Call(o.method, o.uri.path.replaceFirst(RegExp(r'^/api/v1/'), ''), o.uri.queryParameters, o.data,
        Map<String, dynamic>.from(o.headers));
    calls.add(call);
    final Reply r;
    try {
      r = await handler(call);
    } on NetworkFailure {
      throw DioException.connectionError(requestOptions: o, reason: 'fake network failure');
    }
    return ResponseBody.fromString(
      r.body == null ? '' : jsonEncode(r.body),
      r.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        for (final e in r.headers.entries) e.key: [e.value],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ShelvesApi fakeApi(FakeAdapter adapter, {TokenStore? tokens}) => ShelvesApi(
      ApiClient(baseUrl: Uri.parse('https://api.test.invalid/api/v1'), tokens: tokens ?? MemoryTokenStore(), adapter: adapter),
    );

const t0 = '2026-12-01T08:00:00Z';

Map<String, dynamic> userJson({String id = 'u-w', String role = 'WORKER', bool mustChange = false, String name = 'عامل الاختبار'}) => {
      'id': id,
      'username': 'w9k2x',
      'display_name': name,
      'role': role,
      'is_active': true,
      'must_change_password': mustChange,
    };

Map<String, dynamic> shelfJson(String id, String code, String name) =>
    {'id': id, 'code': code, 'name': name, 'location': null, 'is_active': true, 'created_at': t0, 'updated_at': t0};

Map<String, dynamic> linkJson(String id, String shelfId, String name, {String stock = 'LOW', int current = 3}) => {
      'id': id,
      'shelf_id': shelfId,
      'product_id': 'p-$id',
      'sku': 'SKU-$id',
      'name': name,
      'unit': 'علبة',
      'current_quantity': current,
      'critical_threshold': 2,
      'low_threshold': 8,
      'stock_status': stock,
      'is_active': true,
      'product_is_active': true,
    };

Map<String, dynamic> page(List<Object?> items, {int page = 1, int pageSize = 20, int? total}) =>
    {'items': items, 'page': page, 'page_size': pageSize, 'total': total ?? items.length};

Map<String, dynamic> requestJson({
  String id = 'r-1',
  String status = 'PENDING',
  int version = 1,
  List<Map<String, dynamic>> history = const [],
}) =>
    {
      'id': id,
      'request_number': 'SH-00000042',
      'worker_name': 'عامل الاختبار',
      'shelf_name': 'رف المشروبات',
      'status': status,
      'item_count': 1,
      'total_quantity': 2,
      'version': version,
      'created_at': t0,
      'updated_at': t0,
      'shelf_id': 's-1',
      'shelf_code': 'A-01',
      'worker_id': 'u-w',
      'note': null,
      'items': [
        {'id': 'i-1', 'product_id': 'p-1', 'sku': 'SKU-1', 'name': 'ماء', 'unit': 'علبة', 'quantity': 2},
      ],
      'history': history.isEmpty
          ? [
              {'sequence': 1, 'from_status': null, 'to_status': 'PENDING', 'actor_name': 'عامل الاختبار', 'note': null, 'created_at': t0},
            ]
          : history,
    };
