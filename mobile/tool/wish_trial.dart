// Offline Android acceptance for the combined wish form and list.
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
        home: sample(_Wishes()),
      ),
    );
  }
}

class _Wishes extends LabApi {
  final items = <Json>[
    {
      'id': '1',
      'rev': 1,
      'state': 'pending',
      'name': '糖醋排骨',
      'note': '想吃酸甜一点的',
    },
    {'id': '2', 'rev': 1, 'state': 'learning', 'name': '虾仁三鲜汤'},
    {
      'id': '3',
      'rev': 1,
      'state': 'fulfilled',
      'name': '西红柿炒鸡蛋',
      'fulfilled_date': '2026-12-25',
    },
    {
      'id': '4',
      'rev': 1,
      'state': 'pending',
      'name': '手撕包菜',
      'archived_at': '2026-12-24',
    },
  ];
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    if (uri.path == 'journal' && uri.queryParameters['dish_id'] != null) {
      final dish = uri.queryParameters['dish_id'];
      return {
        'items': [
          for (int day = 1; day <= 3; day++)
            if ((meal(day)['items'] as List).any((i) => i['dish_id'] == dish))
              {...meal(day), 'meal_id': '$day', 'dishes': meal(day)['items']},
        ],
      };
    }
    if (uri.path.startsWith('journal/')) {
      return {'meal': meal(int.parse(uri.pathSegments.last))};
    }
    if (uri.path == 'wishes') {
      if (method == 'POST') {
        final value = <String, dynamic>{
          ...data!,
          'id': '${items.length + 1}',
          'state': 'pending',
          'rev': 1,
        };
        items.insert(0, value);
        return value;
      }
      final q = uri.queryParameters;
      return {
        'items': [
          for (final row in items)
            if ((row['archived_at'] != null) == (q['archived'] == 'true') &&
                (q['state'] == null || q['state'] == row['state']))
              row,
        ],
      };
    }
    if (uri.path.startsWith('wishes/')) {
      final row = items.firstWhere((w) => w['id'] == uri.pathSegments.last);
      if (method == 'PATCH') {
        row.addAll(data!);
        row['rev']++;
        if (data.containsKey('archived')) {
          row['archived_at'] = data['archived'] ? 'now' : null;
        }
      }
      return row;
    }
    return super.call(
      origin,
      path,
      method: method,
      data: data,
      session: session,
    );
  }
}
