import '../recipes/recipes.dart';
import '../account/account_api.dart';

class MenuIndex {
  MenuIndex(Json data)
    : dishes = rows(data, 'items').map(Dish.new).toList(),
      hasFavorites = data['has_favorites'] == true,
      tags = {
        for (final t in rows(data, 'tags'))
          t['id'] as String: t['name'] as String,
      },
      tones = {
        for (final t in rows(data, 'tags'))
          t['id'] as String: t['tone'] as int?,
      },
      categories = {
        for (final t in rows(data, 'categories'))
          t['id'] as String: t['name'] as String,
        'unassigned': '未分类',
      };
  final List<Dish> dishes;
  final bool hasFavorites;
  final Map<String, String> tags, categories;
  final Map<String, int?> tones;
  List<Dish> match(
    String query,
    Set<String> filters,
    bool Function(Dish)? saved,
  ) {
    final q = query.trim().toLowerCase();
    final exact = <Dish>[], names = <Dish>[], ingredients = <Dish>[];
    for (final dish in dishes) {
      if ((saved != null && !saved(dish)) ||
          !dish.tagIds.containsAll(filters)) {
        continue;
      }
      final name = dish.name.toLowerCase();
      if (q.isEmpty || name == q) {
        exact.add(dish);
      } else if (name.contains(q)) {
        names.add(dish);
      } else if (dish.allIngredients.any((v) => v.toLowerCase().contains(q))) {
        ingredients.add(dish);
      }
    }
    return exact
      ..addAll(names)
      ..addAll(ingredients);
  }

  Map<String, int> counts(Iterable<Dish> matches) {
    final result = <String, int>{};
    for (final dish in matches) {
      for (final id in dish.tagIds) {
        result[id] = (result[id] ?? 0) + 1;
      }
    }
    return result;
  }
}
