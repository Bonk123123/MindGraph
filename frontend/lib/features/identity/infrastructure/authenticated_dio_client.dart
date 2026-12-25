import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/errors/failure.dart';
import '../../../core/network/dio_client.dart';
import '../application/identity_failure.dart';
import '../application/identity_session.dart';

/// Uses the core transport for protected JSON calls and a single 401 replay.
final class AuthenticatedDioClient {
  AuthenticatedDioClient({
    required String baseUrl,
    required IdentitySession session,
    HttpClientAdapter? adapter,
  }) : _session = session,
       _dio = createDioClient(
         baseUrl: baseUrl,
         readAccessToken: () =>
             (Zone.current[_requestAccess] as AccessTokenReader)(),
         adapter: adapter,
       );

  // The core validates the request before invoking this request-local reader.
  static final _requestAccess = Object();
  final IdentitySession _session;
  final DioClient _dio;

  Future<Object?> request(
    HttpMethod method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? queryParameters,
    bool authenticated = true,
    CancelToken? cancelToken,
  }) async {
    if (!authenticated) {
      return _dio.request(
        method,
        path,
        body: body,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
    }
    if (cancelToken?.isCancelled ?? false) throw Failure.cancelled;

    final Map<String, Object?>? requestBody;
    try {
      requestBody = body == null
          ? null
          : jsonDecode(jsonEncode(body)) as Map<String, Object?>;
    } on JsonUnsupportedObjectError {
      throw Failure.invalidRequest;
    }
    final query = queryParameters == null
        ? null
        : Map<String, String>.of(queryParameters);
    SessionAccess? rejected;
    Future<Object?> send(Future<SessionAccess> Function() credentials) async {
      SessionAccess? sent;
      Failure? accessFailure;

      Future<String?> read() async {
        try {
          final access = await _waitForAccess(credentials(), cancelToken);
          if (!_session.isCurrent(access.sessionId)) throw Failure.cancelled;
          sent = access;
          return access.tokens.accessToken;
        } on Failure catch (failure) {
          accessFailure = failure;
          return null;
        }
      }

      try {
        final response = await runZoned(
          () => _dio.request(
            method,
            path,
            body: requestBody,
            queryParameters: query,
            authenticated: true,
            cancelToken: cancelToken,
          ),
          zoneValues: {_requestAccess: read},
        );
        if (!_session.isCurrent(sent!.sessionId)) throw Failure.cancelled;
        return response;
      } on Failure catch (failure) {
        final access = sent;
        if (access != null && !_session.isCurrent(access.sessionId)) {
          throw Failure.cancelled;
        }
        if (failure == Failure.unauthorized) {
          final localFailure = accessFailure;
          if (localFailure != null) throw localFailure;
          rejected = access;
        }
        rethrow;
      }
    }

    try {
      return await send(_session.access);
    } on Failure catch (failure) {
      final access = rejected;
      if (failure != Failure.unauthorized || access == null) rethrow;
      if (cancelToken?.isCancelled ?? false) throw Failure.cancelled;
      return send(() => _session.recover(access));
    }
  }

  Future<SessionAccess> _waitForAccess(
    Future<SessionAccess> pending,
    CancelToken? cancelToken,
  ) async {
    try {
      return await Future.any([
        pending,
        if (cancelToken != null)
          cancelToken.whenCancel.then<SessionAccess>(
            (_) => throw Failure.cancelled,
          ),
      ]);
    } on IdentityFailure catch (failure) {
      throw switch (failure) {
        IdentityFailure.sessionExpired => Failure.unauthorized,
        IdentityFailure.superseded => Failure.cancelled,
        IdentityFailure.unexpectedResponse => Failure.unexpectedResponse,
        IdentityFailure.serviceUnavailable => Failure.serviceUnavailable,
        _ => Failure.unknown,
      };
    }
  }

  void close() => _dio.close();
}
