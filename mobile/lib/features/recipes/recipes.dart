import '../account/account_api.dart';

List<Json> rows(Json content, String field) =>
    (content[field] as List).cast<Json>();

class Dish {
  final String id, name;
  final bool hasSteps;
  final List<String> ingredients;
  final Json? content;
  final String? source;
  final int rev;
  Dish(Json data)
    : id = data['id'],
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
  Future<({List<Dish> dishes, String? next})> list([String? cursor]) async {
    final path = cursor == null
        ? 'dishes'
        : 'dishes?cursor=${Uri.encodeQueryComponent(cursor)}';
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

  Future<Dish> detail(String id) async => Dish(
    await api.call(
      session.origin,
      'dishes/$id',
      session: session,
      method: 'GET',
    ),
  );
}
