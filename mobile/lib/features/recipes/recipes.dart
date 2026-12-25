import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../account/discovery.dart';
import '../account/account_api.dart';

List<Json> rows(Json content, String field) =>
    (content[field] as List).cast<Json>();

class Dish {
  final String id, name;
  final bool hasSteps;
  final bool? favorite;
  final List<String> ingredients;
  final Json? content;
  final String? source;
  final int rev, bodyRev;
  final String? cover, cutout, category, summary;
  final List<String> tags;
  Dish(Json data)
    : id = data['id'],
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
      hasSteps = data['has_steps'],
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
  }) async {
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
    final res = await api.call(
      session.origin,
      path,
      session: session,
      method: 'GET',
    );
    return (
      dishes: rows(res, 'items').map(Dish.new).toList(),
      next: res['next_cursor'] as String?,
    );
  }

  Future<Map<String, String>> taxonomy(String path) async {
    final data = await api.call(
      session.origin,
      path,
      session: session,
      method: 'GET',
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

  Future<Dish> detail(String id) async => Dish(
    await api.call(
      session.origin,
      'dishes/$id',
      session: session,
      method: 'GET',
    ),
  );

  Future<Uint8List> thumbnail(String id) => image(id, original: false);
  Future<Uint8List> image(String id, {required bool original}) async {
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
