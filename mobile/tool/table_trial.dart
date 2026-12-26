// Offline M03 Android acceptance. Build as .debug, never imported by main.
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';

import 'visual_lab.dart' show LabApi, sample;

void main() {
  if (!const bool.fromEnvironment('dart.vm.product')) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: RecipeStyle.theme(Appearance.journal),
        home: sample(_Trial()),
      ),
    );
  }
}

class _Trial extends LabApi {
  late final Json dinner = meal(0)..['note'] = '今天想吃清淡一点。';
  late final Json lunch = meal(1)
    ..['meal_date'] = dinner['meal_date']
    ..['kind'] = 'lunch';
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    if (uri.path == 'meals') {
      return {
        'household_today': dinner['meal_date'],
        'items': uri.queryParameters.containsKey('before_date')
            ? []
            : [dinner, if (!uri.queryParameters.containsKey('status')) lunch],
      };
    }
    if (uri.path == 'meals/1') return lunch;
    if (uri.path == 'meals/0' && method == 'PATCH') {
      for (final edit in data!['edit'] ?? []) {
        final row = (dinner['items'] as List).firstWhere(
          (i) => i['id'] == edit['item_id'],
        );
        if (edit.containsKey('is_skipped')) {
          row['is_skipped'] = edit['is_skipped'];
        }
        if (edit.containsKey('note')) row['note'] = edit['note'];
      }
      dinner['item_count'] = (dinner['items'] as List)
          .where((i) => !i['is_skipped'])
          .length;
      dinner['rev']++;
      return dinner;
    }
    if (uri.path == 'meals/0/complete') {
      dinner['status'] = 'completed';
      dinner['rev']++;
      return dinner;
    }
    if (uri.path == 'meals/0') return dinner;
    return super.call(
      origin,
      path,
      method: method,
      data: data,
      session: session,
    );
  }
}
