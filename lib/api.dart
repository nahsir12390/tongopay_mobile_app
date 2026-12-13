import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class TongoPayApi {
  static const _configuredOrigin = String.fromEnvironment(
    'TONGOPAY_API_ORIGIN',
  );
  static const _timeout = Duration(seconds: 35);
  static const _catalogueTtl = Duration(minutes: 1);
  static final Map<String, _CachedResponse> _catalogueCache = {};

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  Uri get walletWebUri => _origin.resolve('/wallet');

  Uri get _origin {
    final source = _configuredOrigin.isNotEmpty
        ? _configuredOrigin
        : 'https://tongopay.ng';
    final uri = Uri.parse(source);
    final localDebug =
        kDebugMode &&
        uri.scheme == 'http' &&
        ['10.0.2.2', '127.0.0.1', 'localhost'].contains(uri.host);
    if ((!localDebug && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const ApiFailure('The server address is invalid.');
    }
    return uri;
  }

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    String? token,
    Map<String, String>? body,
    bool bypassCache = false,
  }) async {
    final uri = _origin.resolve('/api/v1/$path');
    final cacheKey = _catalogueCacheKey(method, uri, token);
    if (cacheKey != null && !bypassCache) {
      final cached = _catalogueCache[cacheKey];
      if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
        return _copyJson(cached.value);
      }
      if (cached != null) _catalogueCache.remove(cacheKey);
    }
    try {
      final request = await _http.openUrl(method, uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(_timeout);
      final raw = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode == 204) return {};

      final status = response.statusCode;
      if (status == 401) {
        throw const ApiFailure(
          'Your session has expired. Sign in again.',
          status: 401,
        );
      }
      if (status == 429) {
        throw const ApiFailure(
          'Too many attempts. Try again shortly.',
          status: 429,
        );
      }
      if (status == 404 ||
          status >= 500 ||
          response.headers.contentType?.mimeType != 'application/json') {
        throw const ApiFailure(
          'The TongoPay server is unavailable. Try again shortly.',
        );
      }
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) {
        throw const ApiFailure('TongoPay returned an unexpected response.');
      }
      if (status < 200 || status >= 300) {
        throw ApiFailure(
          data['message'] as String? ??
              'TongoPay could not complete your request.',
          status: status,
        );
      }
      if (cacheKey != null) {
        _catalogueCache[cacheKey] = _CachedResponse(
          _copyJson(data),
          DateTime.now().add(_catalogueTtl),
        );
      }
      return data;
    } on ApiFailure {
      rethrow;
    } on Exception {
      throw const ApiFailure(
        'Could not connect to TongoPay. Check your connection and try again.',
      );
    }
  }

  String? _catalogueCacheKey(String method, Uri uri, String? token) {
    if (method.toUpperCase() != 'GET' || token == null || token.isEmpty) {
      return null;
    }
    final endpoint = uri.path;
    const cacheable = {
      '/api/v1/catalog',
      '/api/v1/services/data/plans',
      '/api/v1/bills/electricity/providers',
      '/api/v1/bills/cable/catalog',
    };
    if (!cacheable.contains(endpoint)) return null;
    return '${uri.origin}|$token|${uri.path}|${uri.query}';
  }

  Map<String, dynamic> _copyJson(Map<String, dynamic> value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

  void close() => _http.close(force: true);
}

class _CachedResponse {
  const _CachedResponse(this.value, this.expiresAt);

  final Map<String, dynamic> value;
  final DateTime expiresAt;
}

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.status});

  final String message;
  final int? status;
}

String formatNaira(int kobo) {
  final amount = kobo.abs();
  final whole = (amount ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${kobo < 0 ? '−' : ''}₦$whole.${(amount % 100).toString().padLeft(2, '0')}';
}
