import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum ConnectionStatus {
  checking('正在检查服务器…'),
  empty('等待创建餐桌'),
  ready('欢迎回来'),
  incompatible('版本不兼容，请更新应用或检查服务端版本'),
  timeout('连接超时，请检查网络后重试'),
  certificate('无法确认服务器身份，请检查地址或联系管理员'),
  maintenance('服务暂时不可用，请稍后重试'),
  missing('未找到餐桌服务，请检查服务器地址'),
  server('餐桌服务异常，请稍后重试'),
  failed('无法连接餐桌，请检查地址和网络');

  const ConnectionStatus(this.message);
  final String message;
}

Uri? endpoint(String input, {bool debug = kDebugMode}) {
  final value = input.trim();
  if (value.contains(RegExp(r'[\\\s@%]')) ||
      !RegExp(
        r'^https?://(?:\[[0-9a-fA-F:.]+\]|[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*)(?::\d+)?/?$',
        caseSensitive: false,
      ).hasMatch(value)) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.port < 1 ||
      uri.port > 65535) {
    return null;
  }
  if (uri.scheme != 'https' &&
      !(debug && uri.scheme == 'http' && uri.host == '127.0.0.1')) {
    return null;
  }
  return uri.replace(path: '/api/v1/instance');
}

ConnectionStatus classify(Object? data) {
  if (data is! Map || data['api_majors'] is! List) {
    return ConnectionStatus.failed;
  }
  final versions = data['api_majors'] as List;
  if (!versions.every((e) => e is int)) return ConnectionStatus.failed;
  if (!versions.contains(1)) return ConnectionStatus.incompatible;
  if (data['initialized'] == false &&
      data.containsKey('instance_key') &&
      data['instance_key'] == null) {
    return ConnectionStatus.empty;
  }
  final key = data['instance_key'];
  if (data['initialized'] == true && key is String && key.trim().isNotEmpty) {
    return ConnectionStatus.ready;
  }
  return ConnectionStatus.failed;
}

typedef Probe = Future<ConnectionStatus> Function(Uri);

final probeProvider = Provider<Probe>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: false,
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return (uri) async {
    try {
      final result = await dio.getUri<Object?>(uri);
      if (result.statusCode != 200 || result.data is! Map) {
        return ConnectionStatus.missing;
      }
      return classify(result.data);
    } on DioException catch (e) {
      if (e.error is HandshakeException ||
          e.type == DioExceptionType.badCertificate) {
        return ConnectionStatus.certificate;
      }
      final status = e.response?.statusCode;
      if (status == 503) return ConnectionStatus.maintenance;
      if (status != null) {
        return status >= 500
            ? ConnectionStatus.server
            : ConnectionStatus.missing;
      }
      return switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout => ConnectionStatus.timeout,
        _ => ConnectionStatus.failed,
      };
    }
  };
});
