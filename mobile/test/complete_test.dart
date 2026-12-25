import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/meals/complete_page.dart';
import 'package:table_for_two/features/meals/meals.dart';
import 'package:table_for_two/features/meals/photos.dart';
import 'package:table_for_two/features/menu/favorites.dart';
import 'package:table_for_two/features/recipes/recipes.dart';

import 'meals_test.dart';
import 'menu_test.dart' show logged;

const image =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
Plans setup() {
  final api = Plans();
  api.plans['1'] = meal('1', 'dinner', items: [egg('少盐')]);
  return api;
}

Future<void> panel(WidgetTester t, Plans api, PickPhoto pick) async {
  final table = MealTable(MealApi(api, logged), () async {});
  table.current = Meal(api.plans['1']!);
  final favorites = Favorites(RecipeRepository(api, logged), () async {});
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => CompletePage(
                table: table,
                meal: table.current!,
                favorites: favorites,
                pick: pick,
              ),
            ),
            child: const Text('核对'),
          ),
        ),
      ),
    ),
  );
  await tap(t, find.text('核对'));
}

void main() {
  testWidgets(
    'cancel camera, add a temporary dish and discard without writing',
    (t) async {
      final api = setup();
      await panel(t, api, (_) async => null);
      await tap(t, find.text('补一道菜'));
      await tap(t, find.text('素菜'));
      await tap(t, find.text('青菜'));
      await tap(t, find.text('拍张合照（可选）'));
      expect(find.text('确认开饭 · 2 道菜'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.text('继续核对'));
      await tap(t, find.byTooltip('关闭核对'));
      await tap(t, find.text('放弃本次核对'));
      expect(api.completions, 0);
      expect(api.patches, 0);
      expect(api.plans['1']!['status'], 'active');
    },
  );

  testWidgets(
    'denied camera and failed upload do not prevent explicit no-photo completion',
    (t) async {
      final api = setup()..uploadFails = true;
      int picks = 0;
      await panel(t, api, (_) async {
        if (picks++ == 0) throw StateError('denied');
        return base64Decode(image);
      });
      await tap(t, find.text('拍张合照（可选）'));
      expect(find.textContaining('权限'), findsOneWidget);
      await tap(t, find.text('从相册选'));
      expect(find.text('重试上传'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, '确认开饭 · 1 道菜'),
            )
            .onPressed,
        isNull,
      );
      await tap(t, find.text('移除全部合照，先无图开饭'));
      await tap(t, find.text('确认开饭 · 1 道菜'));
      expect(api.completedBody!['photo_ids'], isEmpty);
    },
  );

  testWidgets(
    'retry keeps the photo, zero dishes blocked, lost response only reads',
    (t) async {
      final api = setup()
        ..lostCompletion = true
        ..uploadFails = true;
      await panel(t, api, (_) async => Uint8List.fromList(base64Decode(image)));
      await tap(t, find.text('洋葱炒鸡蛋'));
      expect(find.text('请至少勾选一道实做菜'), findsOneWidget);
      await tap(t, find.text('洋葱炒鸡蛋'));
      await tap(t, find.text('从相册选'));
      api.uploadFails = false;
      await tap(t, find.text('重试上传'));
      await tap(t, find.text('确认开饭 · 1 道菜'));
      expect(api.completions, 1);
      expect(api.completedBody!['photo_ids'], ['7']);
      expect(find.text('核对'), findsOneWidget);
    },
  );

  testWidgets(
    'stale completion keeps choices and requires reviewing newly added soup',
    (t) async {
      final api = setup();
      await mount(t, api);
      await tap(t, find.text('餐桌'));
      await tap(t, find.text('确认开饭'));
      api.plans['1']!['rev'] = 2;
      api.plans['1']!['items'] = [
        egg('少糖'),
        {...egg(''), 'name': '汤', 'id': '2', 'dish_id': '2'},
      ];
      await tap(t, find.text('确认开饭 · 1 道菜'));
      expect(find.textContaining('新增，待核对'), findsOneWidget);
      expect(find.textContaining('餐桌备注：少糖'), findsOneWidget);
      expect(api.completions, 1);
      await tap(t, find.text('餐桌有变化 · 已核对最新清单'));
      await tap(t, find.text('确认开饭 · 1 道菜'));
      expect(api.completedBody!['rev'], 2);
      expect(api.completedBody!['actual_items'], [
        {'dish_id': '1', 'note': '少糖'},
      ]);
      expect(find.text('确认开饭'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
}
