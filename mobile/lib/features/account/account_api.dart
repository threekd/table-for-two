import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'discovery.dart';

typedef Json = Map<String, dynamic>;
typedef InvitationLink = ({String origin, String token});

InvitationLink? parseInvitation(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      !uri.hasFragment ||
      !RegExp(r'^invite=[a-zA-Z0-9_-]{43}$').hasMatch(uri.fragment)) {
    return null;
  }
  final server = endpoint(uri.removeFragment().toString());
  if (server == null) return null;
  return (origin: server.origin, token: uri.fragment.substring(7));
}

class AccountError implements Exception {
  final String message;
  final int? status;
  const AccountError(this.message, [this.status]);
}

class Session {
  final String origin;
  final String token;
  final Json profile;
  const Session(this.origin, this.token, this.profile);
  String get household => profile['household']['name'];
  String get nickname => profile['member']['nickname'];
  bool get admin => profile['member']['is_admin'];
}

class AccountApi {
  final Dio client;
  final FlutterSecureStorage storage;
  static const storageKey = 'table-for-two.session.v1';
  AccountApi(this.client, this.storage);

  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final base = endpoint(origin);
    if (base == null ||
        base.origin != origin ||
        (session != null && session.origin != origin)) {
      throw const AccountError('请检查服务器地址');
    }
    try {
      final result = await client.requestUri<Object?>(
        base.replace(path: '/api/v1/$path'),
        data: data,
        options: Options(
          method: method,
          followRedirects: false,
          headers: {
            if (session != null) 'Authorization': 'Bearer ${session.token}',
          },
        ),
      );
      if (result.statusCode == 204) return {};
      if (result.data is! Json) throw const AccountError('服务器响应异常');
      return result.data as Json;
    } on DioException catch (e) {
      final body = e.response?.data;
      final status = e.response?.statusCode;
      if (body is Json && body['message'] is String) {
        throw AccountError(body['message'], status);
      }
      throw AccountError('连接中断，请检查网络。提交后未收到结果时请先尝试登录。', status);
    }
  }

  Future<Json?> saved() async {
    final raw = await storage.read(key: storageKey);
    return raw == null ? null : jsonDecode(raw) as Json;
  }

  Future<void> remember(String origin, {String? token}) => storage.write(
    key: storageKey,
    value: jsonEncode({'origin': origin, 'token': ?token}),
  );

  Future<Session> restore(String origin, String token) async {
    final profile = await call(
      origin,
      'me',
      method: 'GET',
      session: Session(origin, token, {}),
    );
    return Session(origin, token, profile);
  }

  Future<Session> authenticate(String origin, String path, Json data) async {
    final result = await call(
      origin,
      path,
      data: {...data, 'client_kind': 'mobile'},
    );
    final session = Session(origin, result['access_token'], result['self']);
    await remember(origin, token: session.token);
    return session;
  }
}

final accountApiProvider = Provider<AccountApi>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: false,
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return AccountApi(dio, const FlutterSecureStorage());
});
