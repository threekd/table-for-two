// Offline Android acceptance with contracts/dish-detail.json as RECIPE_FIXTURE.
import 'dart:convert';
import 'dart:io' show gzip;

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
        home: sample(_Kitchen()),
      ),
    );
  }
}

class _Kitchen extends LabApi {
  final fixture = jsonDecode(
    utf8.decode(
      gzip.decode(base64Decode(const String.fromEnvironment('RECIPE_FIXTURE'))),
    ),
  ) as Json;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    final dinner = meal(0)..['note'] = '今天想吃清淡一点';
    dinner['items'][3]['note'] = '鸡蛋炒嫩一点';
    final lunch = meal(1)
      ..['meal_date'] = dinner['meal_date']
      ..['kind'] = 'lunch'
      ..['status'] = 'active';
    if (uri.path == 'meals') {
      return {
        'household_today': dinner['meal_date'],
        'items': uri.queryParameters.containsKey('before_date')
            ? []
            : [dinner, lunch],
      };
    }
    if (uri.path == 'meals/0') return dinner;
    if (uri.path == 'meals/1') return lunch;
    if (uri.path == 'dishes/3') return {...fixture, 'id': '3'};
    if (uri.path.startsWith('dishes/')) {
      final id = uri.pathSegments.last;
      return {
        ...fixture,
        'id': id,
        'name': name(int.parse(id)),
        'recipe': null,
        'has_steps': false,
      };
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
