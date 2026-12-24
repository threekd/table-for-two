import 'package:material_ui/material_ui.dart';

import '../account/account_api.dart';
import '../journal/records.dart';
import '../recipes/recipes.dart';

const states = {'pending': '待实现', 'learning': '学习中', 'fulfilled': '已实现'};

class Wish {
  Wish(Json data)
    : id = data['id'],
      rev = data['rev'],
      name = data['name'],
      state = data['state'],
      archived = data['archived_at'] != null,
      note = data['note'],
      url = data['source_url'],
      image = data['image']?['id'],
      dish = data['dish'] == null ? null : Dish(data['dish']),
      date = data['fulfilled_date'],
      meal = data['meal_id'],
      item = data['fulfilled_item_id'];
  final String id, name, state;
  final String? note, url, image, date, meal, item;
  final int rev;
  final bool archived;
  final Dish? dish;
  String get label => [states[state]!, ?date, if (archived) '已归档'].join(' · ');
  String get overview => [
    name,
    label,
    ?note,
    ?url,
    if (dish != null) '菜品 · ${dish!.name}',
    if (meal != null) '食记 #$meal',
  ].join('\n');
}

class Wishes {
  const Wishes(this.journal, this.showMeal, this.read);
  final Journal journal;
  final Future<void> Function(String) showMeal, read;
  RecipeRepository get repo => journal.recipes;
  Future<Json> request(String path, {String method = 'GET', Json? data}) =>
      journal.table.api.request(path, method: method, data: data);
  Future<Wish> get(String id) async => Wish(await request('wishes/$id'));
  Future<Wish> create(Json data) async =>
      Wish(await request('wishes', method: 'POST', data: data));
  Future<Wish> change(Wish old, Json data) async => Wish(
    await request(
      'wishes/${old.id}',
      method: 'PATCH',
      data: {...data, 'rev': old.rev},
    ),
  );
  Future<Wish> convert(Wish old, String name, bool image) async => Wish(
    (await request(
      'wishes/${old.id}/create-dish',
      method: 'POST',
      data: {'rev': old.rev, 'name': name, 'use_image': image},
    ))['wish'],
  );
  Future<({List<Wish> items, String? next})> page({
    String? state,
    bool archived = false,
    String? cursor,
  }) async {
    final result = await request(
      Uri(
        path: 'wishes',
        queryParameters: {
          'state': ?state,
          'archived': '$archived',
          'cursor': ?cursor,
        },
      ).toString(),
    );
    return (
      items: rows(result, 'items').map(Wish.new).toList(),
      next: result['next_cursor'] as String?,
    );
  }

  Future<List<Wish>> similar(String name, {String? exclude}) async {
    final result = <Wish>[];
    for (final archived in [false, true]) {
      String? cursor;
      do {
        final batch = await page(archived: archived, cursor: cursor);
        result.addAll(
          batch.items.where(
            (w) =>
                w.id != exclude &&
                w.name.toLowerCase() == name.trim().toLowerCase(),
          ),
        );
        cursor = batch.next;
      } while (cursor != null);
    }
    return result;
  }
}

Future<T?> pushPage<T>(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  return Navigator.push<T>(
    context,
    MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: child),
    ),
  );
}

Future<bool> ask(
  BuildContext context,
  String title,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

bool uncertain(Object e) =>
    e is! AccountError || e.status == null || e.status! >= 500;
