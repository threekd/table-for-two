import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../account/discovery.dart';
import '../account/account_api.dart';

List<Json> rows(Json content, String field) =>
    (content[field] as List).cast<Json>();

class Dish {
  final String id, name;
  final String? categoryId;
  final List<String> allIngredients;
  final Map<String, String> tagNames;
  final Map<String, int> tagPositions;
  late final Set<String> tagIds = tagNames.keys.toSet();
  final bool hasSteps, listed, simple;
  final bool? favorite;
  final List<String> ingredients;
  final Json? content;
  final String? source;
  final int rev, bodyRev;
  final String? cover, cutout, category, summary;
  final List<String> tags;
  Dish(Json data)
    : id = data['id'],
      categoryId = data['category']?['id'],
      tagPositions = {
        for (final tag in data['tags'] ?? [])
          if (tag['id'] is String && tag['position'] is int)
            tag['id'] as String: tag['position'] as int,
      },
      tagNames = {
        for (final tag in data['tags'] ?? [])
          if (tag['id'] is String) tag['id'] as String: tag['name'] as String,
      },
      allIngredients =
          ((data['ingredients'] ?? data['main_ingredients']) as List)
              .cast<String>(),
      favorite = data['is_favorite'],
      cover = data['cover']?['id'],
      cutout = data['cutout']?['id'],
      category = data['category']?['name'],
      summary = data['summary'],
      tags = <String>{
        for (final t in data['tags'] ?? []) t['name'] as String,
        if (data['flavor'] case final String value when value.trim().isNotEmpty)
          value.trim(),
      }.toList(),
      bodyRev = data['recipe']?['body_rev'] ?? 0,
      name = data['name'],
      rev = data['rev'],
      simple = data['is_simple'] == true,
      hasSteps = data['has_steps'],
      listed = data['is_listed'] != false,
      ingredients = (data['main_ingredients'] as List).cast<String>(),
      content = data['recipe']?['content'],
      source = data['recipe']?['markdown'];
}

class RecipeRepository {
  final AccountApi api;
  final Session session;
  const RecipeRepository(this.api, this.session);
  Future<({List<Dish> dishes, String? next})> list({
    String? cursor,
    String search = '',
    bool menu = false,
    String? category,
    Set<String> tags = const {},
    bool favoritesOnly = false,
    bool force = false,
    void Function(Json)? stale,
  }) async {
    if (!menu &&
        session.features.contains('menu_snapshot') &&
        category == null &&
        tags.isEmpty &&
        !favoritesOnly &&
        cursor == null) {
      try {
        final data = await api.menuSnapshot(
          session,
          all: true,
          force: force,
          stale: stale,
        );
        final q = search.trim().toLowerCase();
        return (
          dishes: rows(data, 'items')
              .map(Dish.new)
              .where(
                (d) =>
                    q.isEmpty ||
                    d.name.toLowerCase().contains(q) ||
                    d.allIngredients.any((i) => i.toLowerCase().contains(q)),
              )
              .toList(),
          next: null,
        );
      } on AccountError catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    final params = {
      if (menu) 'is_listed': 'true',
      'category_id': ?category,
      if (tags.isNotEmpty) 'tag_ids': tags.toList()..sort(),
      if (favoritesOnly) 'favorites_only': 'true',
      'cursor': ?cursor,
      if (search.trim().isNotEmpty) 'q': search.trim(),
    };
    final path = params.isEmpty
        ? 'dishes'
        : Uri(path: 'dishes', queryParameters: params).toString();
    final res = await api.browse(
      session,
      path,
      const Duration(minutes: 5),
      force: force,
      stale: stale,
    );
    return (
      dishes: rows(res, 'items').map(Dish.new).toList(),
      next: res['next_cursor'] as String?,
    );
  }

  Future<Map<String, String>> taxonomy(
    String path, {
    bool force = false,
  }) async {
    final data = await api.browse(
      session,
      path,
      const Duration(minutes: 30),
      force: force,
    );
    return {
      for (final row in rows(data, 'items'))
        row['id'] as String: row['name'] as String,
    };
  }

  Future<bool> favorite(String id, bool value) async {
    final data = await api.call(
      session.origin,
      'dishes/$id/favorite',
      session: session,
      method: 'PUT',
      data: {'is_favorite': value},
    );
    if (data['dish_id'] != id || data['is_favorite'] is! bool) {
      throw const AccountError('未收到收藏结果');
    }
    return data['is_favorite'] as bool;
  }

  Future<Dish> detail(
    String id, {
    bool force = false,
    void Function(Json)? stale,
  }) async => Dish(
    await api.browse(
      session,
      'dishes/$id',
      const Duration(minutes: 5),
      force: force,
      stale: stale,
    ),
  );

  // Show a cached copy immediately, then validate once per opening even
  // inside the normal five-minute prefetch window.
  Stream<Dish> openDetail(String id, {bool force = false}) async* {
    final cached = force
        ? null
        : await api.cacheFor(session)?.peek('dishes/$id');
    if (cached != null) yield Dish(cached.value);
    try {
      yield await detail(id, force: true);
    } on AccountError catch (e) {
      if (cached == null || e.status != null && e.status! < 500) rethrow;
      // A failed background check leaves the cached recipe readable.
    }
  }

  Future<void> warm(
    Iterable<String> ids,
    bool Function() active, {
    Map<String, int> revisions = const {},
  }) async {
    if (api.cacheFor(session) == null) return;
    for (final id in ids.toSet()) {
      if (!active()) return;
      try {
        final expected = revisions[id];
        final cached = await api.cacheFor(session)?.peek('dishes/$id');
        if (expected != null && cached?.value['rev'] == expected) continue;
        if (!active()) return;
        await detail(id, force: expected != null && cached != null);
      } on AccountError {
        return;
      }
    }
  }

  Future<Uint8List> thumbnail(String id) => image(id, original: false);
  Future<Uint8List> image(String id, {required bool original}) {
    Future<Uint8List> fetch() => _fetchImage(id, original: original);
    return api.cacheFor(session)?.image('media/$id/$original', fetch) ??
        fetch();
  }

  Future<Uint8List> _fetchImage(String id, {required bool original}) async {
    final base = endpoint(session.origin);
    if (base == null ||
        base.origin != session.origin ||
        !RegExp(r'^[1-9][0-9]*$').hasMatch(id)) {
      throw const AccountError('图片地址无效');
    }
    final response = await api.client.getUri<List<int>>(
      base.replace(
        path: '/api/v1/media/$id/content',
        queryParameters: original ? {'variant': 'original'} : null,
      ),
      options: Options(
        responseType: ResponseType.bytes,
        followRedirects: false,
        headers: {'Authorization': 'Bearer ${session.token}'},
      ),
    );
    if (!(response.headers.value('content-type') ?? '').startsWith('image/') ||
        response.data == null) {
      throw const AccountError('图片不可用');
    }
    return Uint8List.fromList(response.data!);
  }
}
