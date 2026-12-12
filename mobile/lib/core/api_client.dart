import 'dart:async';

import 'package:dio/dio.dart';

import 'token_store.dart';

enum ApiErrorKind {
  network,
  unauthorized,
  invalidCredentials,
  forbidden,
  passwordChangeRequired,
  notFound,
  conflict,
  validation,
  tooManyAttempts,
  server,
  unknown,
}

/// A failed API call, mapped from the server error envelope
/// `{"error":{"code","message","details","request_id"}}` or from a transport failure.
class ApiException implements Exception {
  ApiException(
    this.kind, {
    this.status,
    this.code,
    this.message,
    this.details = const [],
    this.requestId,
    this.retryAfter,
  });

  final ApiErrorKind kind;
  final int? status;
  final String? code;
  final String? message;
  final List<Map<String, dynamic>> details;
  final String? requestId;
  final Duration? retryAfter;

  bool get isNetwork => kind == ApiErrorKind.network;

  /// The first detail entry for [field], if any.
  Map<String, dynamic>? detailFor(String field) {
    for (final d in details) {
      if (d['field'] == field) return d;
    }
    return null;
  }

  @override
  String toString() => 'ApiException($kind, status=$status, code=$code)';
}

/// Thin HTTP client. It never logs requests, headers or bodies, so tokens and
/// passwords cannot leak through logging (NFR-05).
class ApiClient {
  ApiClient({
    required Uri baseUrl,
    required this.tokens,
    HttpClientAdapter? adapter,
    Duration connectTimeout = const Duration(seconds: 10),
    Duration readTimeout = const Duration(seconds: 30),
  }) : dio = Dio(
          BaseOptions(
            baseUrl: '$baseUrl/',
            connectTimeout: connectTimeout,
            receiveTimeout: readTimeout,
            sendTimeout: readTimeout,
            responseType: ResponseType.json,
            contentType: Headers.jsonContentType,
            followRedirects: false,
            headers: const {'Accept': 'application/json'},
          ),
        ) {
    if (adapter != null) dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.extra['auth'] != false) {
            final token = await tokens.read();
            if (token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio dio;
  final TokenStore tokens;

  /// Called when an authenticated call is rejected with 401, so the session
  /// can be ended (expired, revoked or changed password).
  void Function()? onUnauthorized;

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => dio.get<dynamic>(path, queryParameters: _clean(query)));

  Future<dynamic> post(String path, {Object? body, Map<String, String>? headers, bool auth = true}) =>
      _send(
        () => dio.post<dynamic>(
          path,
          data: body,
          options: Options(headers: headers, extra: {'auth': auth}),
        ),
        auth: auth,
      );

  Future<dynamic> patch(String path, {Object? body}) =>
      _send(() => dio.patch<dynamic>(path, data: body));

  static Map<String, dynamic>? _clean(Map<String, dynamic>? q) {
    if (q == null) return null;
    final out = <String, dynamic>{};
    q.forEach((k, v) {
      if (v == null) return;
      if (v is String && v.trim().isEmpty) return;
      out[k] = v is DateTime ? v.toUtc().toIso8601String() : v;
    });
    return out;
  }

  Future<dynamic> _send(Future<Response<dynamic>> Function() call, {bool auth = true}) async {
    try {
      final res = await call();
      return res.data;
    } on DioException catch (e) {
      final err = mapError(e);
      if (auth && err.kind == ApiErrorKind.unauthorized) {
        onUnauthorized?.call();
      }
      throw err;
    }
  }

  static ApiException mapError(DioException e) {
    final res = e.response;
    if (res == null) {
      return ApiException(ApiErrorKind.network, message: e.type.name);
    }
    final status = res.statusCode ?? 0;
    String? code;
    String? message;
    String? requestId;
    var details = <Map<String, dynamic>>[];
    final data = res.data;
    if (data is Map && data['error'] is Map) {
      final err = data['error'] as Map;
      code = err['code'] as String?;
      message = err['message'] as String?;
      requestId = err['request_id'] as String?;
      final d = err['details'];
      if (d is List) {
        details = d.whereType<Map<dynamic, dynamic>>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    }
    Duration? retryAfter;
    final ra = int.tryParse(res.headers.value('retry-after') ?? '');
    if (ra != null && ra >= 0) retryAfter = Duration(seconds: ra);
    final kind = switch ((status, code)) {
      (401, 'INVALID_CREDENTIALS') => ApiErrorKind.invalidCredentials,
      (401, _) => ApiErrorKind.unauthorized,
      (403, 'PASSWORD_CHANGE_REQUIRED') => ApiErrorKind.passwordChangeRequired,
      (403, _) => ApiErrorKind.forbidden,
      (404, _) => ApiErrorKind.notFound,
      (409, _) => ApiErrorKind.conflict,
      (422, _) || (400, _) || (413, _) => ApiErrorKind.validation,
      (429, _) => ApiErrorKind.tooManyAttempts,
      (>= 500, _) => ApiErrorKind.server,
      _ => ApiErrorKind.unknown,
    };
    return ApiException(
      kind,
      status: status,
      code: code,
      message: message,
      details: details,
      requestId: requestId,
      retryAfter: retryAfter,
    );
  }
}
