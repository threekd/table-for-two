import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'read_cache.dart';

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

String? resetToken(String raw, String origin) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      !RegExp(r'^reset=[a-zA-Z0-9_-]{43}$').hasMatch(uri.fragment) ||
      endpoint(uri.removeFragment().toString())?.origin != origin) {
    return null;
  }
  return uri.fragment.substring(6);
}

class AccountError implements Exception {
  final String message;
  final int? status;
  final String? code;
  final List<String> paths, relatedIds;
  const AccountError(
    this.message, [
    this.status,
    this.code,
    this.paths = const [],
    this.relatedIds = const [],
  ]);
}

class Session {
  final String origin;
  final String token;
  final Json profile;
  final Set<String> features;
  const Session(
    this.origin,
    this.token,
    this.profile, [
    this.features = const {},
  ]);
  String get household => profile['household']['name'];
  String get nickname => profile['member']['nickname'];
  bool get admin => profile['member']['is_admin'];
}

class AccountApi {
  final Dio client;
  final _caches = <String, ReadCache>{};
  ReadCache? cacheFor(Session s) {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    final household = s.profile['household']?['instance_key'];
    final member = s.profile['member']?['id'];
    if (household is! String || member is! String) return null;
    final scope = ReadCache.namespace(s.origin, household, member, s.token);
    return _caches.putIfAbsent(scope, () => ReadCache(scope));
  }

  Future<void> forgetCaches() async {
    final caches = _caches.values.toList();
    _caches.clear();
    await Future.wait(caches.map((c) => c.retire()));
  }

  Future<Json> browse(
    Session s,
    String path,
    Duration ttl, {
    bool force = false,
    void Function(Json)? stale,
  }) async {
    final cache = cacheFor(s);
    Future<Json> fetch() => call(s.origin, path, session: s, method: 'GET');
    if (cache == null) return fetch();
    final generation = cache.generation;
    final previous = await cache.peek(path);
    if (previous != null && !force) {
      if (cache.fresh(previous.time, ttl)) return previous.value;
      stale?.call(previous.value);
    }
    return cache.once(path, () async {
      try {
        final data = await fetch();
        cache.put(path, data, generation);
        return data;
      } on AccountError catch (e) {
        if (e.status == 404 || e.status == 410) await cache.invalidate(path);
        if (previous != null && !force && e.status == null && stale == null) {
          return previous.value;
        }
        rethrow;
      }
    });
  }

  // Installed by the signed-in root. A resumed app can still have old routes.
  Future<bool> Function(Session)? verifyWrite;
  final FlutterSecureStorage storage;
  static const storageKey = 'table-for-two.session.v1';
  AccountApi(this.client, this.storage);

  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) => _send(origin, path, method, data, session);

  Future<Json> menuSnapshot(
    Session s, {
    bool all = false,
    bool force = false,
    void Function(Json)? stale,
  }) async {
    final cache = cacheFor(s);
    final path = all ? 'menu?include_unlisted=true' : 'menu';
    final tag = 'snapshot:1:$path';
    final stamp = cache?.generation;
    final previous = await cache?.peek(tag);
    if (previous != null && !force) {
      if (previous.value['menu_version'] != null &&
          cache!.fresh(previous.time, const Duration(minutes: 3))) {
        return previous.value;
      }
      stale?.call(previous.value);
    }
    Future<Json> read() async {
      final data = await _send(
        s.origin,
        path,
        'GET',
        null,
        s,
        priorMenu: previous?.value,
      );
      if (data['schema_version'] != 1 ||
          data['items'] is! List ||
          data['total_count'] != (data['items'] as List).length ||
          data['tags'] is! List ||
          data['categories'] is! List ||
          data['menu_version'] is! String) {
        throw const AccountError('无法识别菜单数据');
      }
      if (cache != null && stamp == cache.generation) {
        cache.put(tag, data, stamp!);
      }
      return data;
    }

    return cache == null ? read() : cache.once(tag, read);
  }

  Future<Json> createMeal(Session session, String key, Json data) =>
      _send(session.origin, 'meals', 'POST', data, session, creationKey: key);

  Future<String> uploadAvatar(Session session, List<int> bytes) =>
      uploadImage(session, bytes);

  Future<String> uploadImage(Session session, List<int> bytes) async {
    final result = await _send(
      session.origin,
      'media',
      'POST',
      FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: 'photo'),
      }),
      session,
    );
    return result['id'] as String;
  }

  Future<Json> _send(
    String origin,
    String path,
    String method,
    Object? data,
    Session? session, {
    String? creationKey,
    Json? priorMenu,
  }) async {
    final base = endpoint(origin);
    if (base == null ||
        base.origin != origin ||
        (session != null && session.origin != origin)) {
      throw const AccountError('请检查服务器地址');
    }
    final verify = verifyWrite;
    if (session != null &&
        method != 'GET' &&
        verify != null &&
        !await verify(session)) {
      throw const AccountError('当前餐桌或可用功能已变化，请重新核对', 409, 'session_changed');
    }
    try {
      final result = await client.requestUri<Object?>(
        base.resolve('/api/v1/$path'),
        data: data,
        options: Options(
          method: method,
          sendTimeout: data is FormData ? const Duration(seconds: 60) : null,
          receiveTimeout: data is FormData ? const Duration(seconds: 60) : null,
          followRedirects: false,
          validateStatus: priorMenu == null
              ? null
              : (s) => s == 304 || (s != null && s >= 200 && s < 300),
          headers: {
            if (priorMenu?['menu_version'] case final String v)
              'If-None-Match': '"$v"',
            'Idempotency-Key': ?creationKey,
            if (creationKey != null) 'X-Meal-If-Absent': '1',
            if (session != null) 'Authorization': 'Bearer ${session.token}',
          },
        ),
      );
      if (result.statusCode == 304 && priorMenu != null) return priorMenu;
      if (session != null && method != 'GET') {
        final cache = cacheFor(session);
        if (cache != null) {
          if (path == 'me') {
            await cache.invalidate('journal');
            await cache.invalidate('household/members');
          } else if (path.startsWith('meals') || path.startsWith('journal')) {
            await cache.invalidate('overview');
            await cache.invalidate('journal');
          } else if (path.endsWith('/favorite') &&
              result.data is Json &&
              (result.data as Json)['is_favorite'] is bool) {
            final saved = result.data as Json;
            await cache.updateFavorite(
              saved['dish_id'].toString(),
              saved['is_favorite'] as bool,
            );
          } else if (path.startsWith('dishes')) {
            await cache.invalidate('dishes?');
            await cache.invalidate(path.split('/favorite').first);
          }
        }
      }
      if (result.statusCode == 204) return {};
      if ((path == 'categories' || path == 'tags') && result.data is List) {
        return {'items': result.data};
      }
      if (result.data is! Json) throw const AccountError('服务器响应异常');
      return result.data as Json;
    } on DioException catch (e) {
      final body = e.response?.data;
      final status = e.response?.statusCode;
      if (body is Json && body['message'] is String) {
        throw AccountError(
          body['message'],
          status,
          body['code'] as String?,
          [
            for (final issue in (body['issues'] as List? ?? []))
              if (issue is Json && issue['path'] is String)
                issue['path'] as String,
          ],
          [
            for (final id in body['conflict']?['related_ids'] ?? [])
              if (id is String) id,
          ],
        );
      }
      throw AccountError('连接中断，请检查网络。已提交的操作请先核对结果。', status);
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
    final stored = await saved();
    final expected = stored?['instance_key'];
    if (stored?['origin'] != origin || stored?['token'] != token) {
      throw const AccountError('登录信息已变化，请重新登录', 401);
    }
    final instance = await call(origin, 'instance', method: 'GET');
    if (expected != null) {
      final state = classify(instance);
      if (state != ConnectionStatus.ready && state != ConnectionStatus.empty) {
        throw AccountError(state.message);
      }
      if (instance['instance_key'] != expected) {
        throw const AccountError('服务器对应的餐桌已更换，请重新登录', 401);
      }
    }
    final profile = await call(
      origin,
      'me',
      method: 'GET',
      session: Session(origin, token, {}),
    );
    final restored = Session(
      origin,
      token,
      profile,
      _features(instance, profile),
    );
    if ((await saved())?['token'] == token) await _storeSession(restored);
    return restored;
  }

  Future<Set<String>> capabilities(Session active) async {
    final info = await call(active.origin, 'instance', method: 'GET');
    final state = classify(info);
    if (state != ConnectionStatus.ready && state != ConnectionStatus.empty) {
      throw AccountError(state.message);
    }
    return _features(info, active.profile);
  }

  Set<String> _features(Json instance, Json profile) {
    if (instance['instance_key'] != profile['household']['instance_key']) {
      throw const AccountError('服务器对应的餐桌已更换，请重新登录', 401);
    }
    final values = instance['features'];
    const known = {
      'favorites',
      'menu_filters',
      'menu_snapshot',
      'menu_order',
      'meal_table',
      'meal_overview',
      'journal',
      'item_ratings',
      'wishes',
    };
    return values is List
        ? values.whereType<String>().where(known.contains).toSet()
        : {};
  }

  Future<void> storeProfile(Session session) => _storeSession(session);

  Future<void> _storeSession(Session session) => storage.write(
    key: storageKey,
    value: jsonEncode({
      'origin': session.origin,
      'token': session.token,
      if (session.features.isNotEmpty) ...{
        'profile': session.profile,
        'features': session.features.toList(),
      },
      'instance_key': session.profile['household']['instance_key'],
    }),
  );

  Future<Session> authenticate(String origin, String path, Json data) async {
    final result = await call(
      origin,
      path,
      data: {...data, 'client_kind': 'mobile'},
    );
    final session = Session(origin, result['access_token'], result['self']);
    await _storeSession(session);
    try {
      final instance = await call(origin, 'instance', method: 'GET');
      final signed = Session(
        origin,
        session.token,
        session.profile,
        _features(instance, session.profile),
      );
      await _storeSession(signed);
      return signed;
    } on AccountError catch (error) {
      if (error.status == 401) rethrow;
      return session;
    }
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
