// Isolated journal review. No requests leave this process.
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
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
        home: sample(_Journal()),
      ),
    );
  }
}

class _Journal extends LabApi {
  @override
  Dio get client => _offline;
  final Dio _offline = Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) async {
          final id =
              int.tryParse(o.uri.pathSegments[o.uri.pathSegments.length - 2]) ??
              1;
          final data = await rootBundle.load(
            'assets/themes/journal/detail/$id.webp',
          );
          h.resolve(
            Response<List<int>>(
              requestOptions: o,
              data: data.buffer.asUint8List(),
              statusCode: 200,
              headers: Headers.fromMap({
                'content-type': ['image/webp'],
              }),
            ),
          );
        },
      ),
    );
  final diary = <String, dynamic>{
    'topic': 'diary',
    'author': '小满',
    'mine': true,
    'body': '这次的辣椒刚刚好。',
  };
  final rating = <String, dynamic>{
    'topic': 'rating',
    'author': 'Neo',
    'mine': false,
    'item_id': '0',
    'stars': 5,
    'body': '下次还想吃',
  };
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final u = Uri.parse(path), q = u.queryParameters;
    final meals = [
      for (int i = 1; i <= 5; i++) {...meal(i), 'photos': ifPhotos(i)},
    ];
    if (u.path == 'journal/stats/summary') {
      return {
        'total': 5,
        'first': '2026-12-20',
        'wishes': 1,
        'days': <String, dynamic>{for (final m in meals) m['meal_date']: 1},
        'ranking': [
          for (int i = 1; i < 6; i++)
            {'id': '$i', 'name': name(i), 'count': i < 4 ? i : 4},
        ],
      };
    }
    if (u.path == 'journal') {
      final list = <Json>[];
      for (final m in meals) {
        final entries = List<Json>.from(m['items']);
        final day = m['meal_date'] as String;
        if (day.compareTo(q['from'] ?? '') < 0 ||
            day.compareTo(q['to'] ?? '9999') > 0) {
          continue;
        }
        if (q['dish_id'] != null &&
            !entries.any((e) => e['dish_id'] == q['dish_id'])) {
          continue;
        }
        list.add({
          ...m,
          'meal_id': m['id'],
          'dishes': entries,
          if (m['id'] == '1') ...{
            'diaries': [diary],
            'cover': {'id': '1'},
            'photo_count': 2,
          },
        });
      }
      return {'items': list, 'total': list.length, 'matched': list.length};
    }
    if (u.path.startsWith('journal/')) {
      return {
        'meal': meals[int.parse(u.pathSegments[1]) - 1],
        'writing': [diary, rating],
        'pictures': {
          '0': ['1', '2'],
        },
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

  List<Json> ifPhotos(int i) => i == 1
      ? [
          {'id': '1'},
          {'id': '2'},
        ]
      : [];
}
