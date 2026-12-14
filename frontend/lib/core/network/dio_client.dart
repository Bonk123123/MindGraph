import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../errors/failure.dart';
import 'http_adapter.dart' if (dart.library.js_interop) 'http_adapter_web.dart';

typedef AccessTokenReader = Future<String?> Function();

enum HttpMethod { get, post, put, patch, delete }

DioClient createDioClient({
  required String baseUrl,
  AccessTokenReader? readAccessToken,
  HttpClientAdapter? adapter,
}) {
  final dio =
      Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30),
            headers: {Headers.acceptHeader: Headers.jsonContentType},
            responseType: ResponseType.bytes,
            followRedirects: false,
            receiveDataWhenStatusError: true,
          ),
        )
        ..httpClientAdapter = adapter ?? createHttpAdapter()
        ..transformer = _DiscardErrorBodyTransformer();
  return DioClient._(dio, baseUrl, readAccessToken);
}

final class _DiscardErrorBodyTransformer extends SyncTransformer {
  @override
  Future<Object?> transformResponse(
    RequestOptions options,
    ResponseBody responseBody,
  ) async {
    if (!options.validateStatus(responseBody.statusCode)) {
      // Consuming the stream releases the native connection for reuse.
      await responseBody.stream.drain<void>();
      return null;
    }
    return super.transformResponse(options, responseBody);
  }
}

/// JSON transport for feature data sources. Results and failures carry no
/// request metadata. A successful response may contain sensitive JSON.
final class DioClient {
  DioClient._(this._dio, this._baseUrl, this._readAccessToken);

  final Dio _dio;
  final String _baseUrl;
  final AccessTokenReader? _readAccessToken;

  Future<Object?> request(
    HttpMethod method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? queryParameters,
    bool authenticated = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) throw Failure.cancelled;
    final uri = _requestUri(path, queryParameters);
    final String? data;
    try {
      data = body == null ? null : jsonEncode(body);
    } on JsonUnsupportedObjectError {
      throw Failure.invalidRequest;
    }

    final token = authenticated ? await _accessToken(cancelToken) : null;
    CancelToken? transportCancelToken;
    if (cancelToken != null) {
      if (cancelToken.isCancelled) throw Failure.cancelled;
      // Dio stores the request body and headers on the token it receives.
      transportCancelToken = CancelToken();
      unawaited(
        cancelToken.whenCancel.then<void>((_) {
          transportCancelToken?.cancel();
        }),
      );
    }
    try {
      final response = await _dio.requestUri<List<int>>(
        uri,
        data: data,
        options: Options(
          method: method.name.toUpperCase(),
          contentType: data == null ? null : Headers.jsonContentType,
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
        cancelToken: transportCancelToken,
      );
      final bytes = response.data;
      if (response.statusCode == 204 || bytes == null || bytes.isEmpty) {
        return null;
      }
      return jsonDecode(utf8.decode(bytes));
    } on DioException catch (error) {
      throw _mapFailure(error);
    } on FormatException {
      throw Failure.unexpectedResponse;
    } on Exception {
      throw Failure.unknown;
    } finally {
      transportCancelToken = null;
    }
  }

  Uri _requestUri(String path, Map<String, String>? queryParameters) {
    final base = _baseUrl.isEmpty ? Uri.base : Uri.tryParse(_baseUrl);
    final route = Uri.tryParse(path);
    if (base == null ||
        !_isAllowedOrigin(base) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        (_baseUrl.isNotEmpty && (base.hasQuery || base.hasFragment)) ||
        route == null ||
        !path.startsWith('/') ||
        path.contains(r'\') ||
        route.hasAuthority ||
        route.hasQuery ||
        route.hasFragment) {
      throw Failure.invalidRequest;
    }

    final prefix = _baseUrl.isEmpty
        ? ''
        : base.path.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse(
      base.origin,
    ).replace(path: '$prefix${route.path}', queryParameters: queryParameters);
  }

  Future<String> _accessToken(CancelToken? cancelToken) async {
    final reader = _readAccessToken;
    if (reader == null) throw Failure.unauthorized;
    final String? token;
    try {
      token = await Future.any([
        Future.sync(reader),
        if (cancelToken != null)
          cancelToken.whenCancel.then<String?>((_) => throw Failure.cancelled),
      ]);
    } catch (_) {
      if (cancelToken?.isCancelled ?? false) throw Failure.cancelled;
      throw Failure.unknown;
    }
    if (token == null || token.isEmpty || RegExp(r'[^!-~]').hasMatch(token)) {
      throw Failure.unauthorized;
    }
    return token;
  }

  void close() => _dio.close(force: true);
}

bool _isAllowedOrigin(Uri uri) {
  if (uri.scheme == 'https') return true;
  return uri.scheme == 'http' &&
      (const {'localhost', '127.0.0.1', '::1'}.contains(uri.host) ||
          (allowsAndroidEmulatorHttp && uri.host == '10.0.2.2'));
}

Failure _mapFailure(DioException error) => switch (error.type) {
  DioExceptionType.cancel => Failure.cancelled,
  DioExceptionType.connectionTimeout ||
  DioExceptionType.sendTimeout ||
  DioExceptionType.receiveTimeout ||
  DioExceptionType.transformTimeout => Failure.timeout,
  DioExceptionType.connectionError => Failure.offline,
  DioExceptionType.badResponse => switch (error.response?.statusCode ?? 0) {
    400 || 413 || 422 => Failure.invalidRequest,
    401 => Failure.unauthorized,
    403 => Failure.forbidden,
    404 => Failure.notFound,
    409 => Failure.conflict,
    429 => Failure.rateLimited,
    >= 500 && <= 599 => Failure.serviceUnavailable,
    _ => Failure.unexpectedResponse,
  },
  DioExceptionType.unknown when isNativeConnectionFailure(error.error) =>
    Failure.offline,
  DioExceptionType.badCertificate ||
  DioExceptionType.unknown => Failure.unknown,
};
