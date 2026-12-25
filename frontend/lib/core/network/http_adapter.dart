import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

bool get allowsAndroidEmulatorHttp =>
    Platform.isAndroid &&
    !const bool.fromEnvironment('dart.vm.product') &&
    !const bool.fromEnvironment('dart.vm.profile');

bool isNativeConnectionFailure(Object? error) =>
    error is SocketException ||
    (error is HttpException && error.message.startsWith('Connection closed '));

HttpClientAdapter createHttpAdapter() => IOHttpClientAdapter(
  createHttpClient: () => HttpClient()
    ..idleTimeout = const Duration(seconds: 3)
    // Keep local development traffic away from environment proxies.
    ..findProxy = (uri) => uri.scheme == 'http'
        ? 'DIRECT'
        : HttpClient.findProxyFromEnvironment(uri),
);
