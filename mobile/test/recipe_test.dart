import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/recipes/recipes.dart';
import 'package:table_for_two/features/recipes/recipe_view.dart';

void main() {
  final sample = jsonDecode(
    File('../contracts/recipe-preview.json').readAsStringSync(),
  );
  Dish dish(bool complete) => Dish({
    'id': '1',
    'name': sample['name'],
    'rev': 1,
    'has_steps': complete,
    'main_ingredients': ['鸡蛋', '洋葱'],
    'recipe': complete ? {'content': sample['content']} : null,
  });
  testWidgets('read shared content and collapse ingredients', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecipeView(dish: dish(true))),
      ),
    );
    expect(find.text('洋葱炒鸡蛋'), findsOneWidget);
    expect(find.text('生抽 15ml'), findsNWidgets(2));
    await tester.tap(find.text('食材清单'));
    await tester.pumpAndSettle();
    expect(find.text('调料'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('调味'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('生抽 15ml', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('lookup and jump to bookmarked step', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecipeView(dish: dish(true))),
      ),
    );
    await t.tap(find.text('食材用量'));
    await t.pumpAndSettle();
    expect(find.textContaining('食材用量 ·'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('目录'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('  调味'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pumpAndSettle();
    await t.tap(find.textContaining('  调味'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('标记第4步'));
    await t.pumpAndSettle();
    expect(find.text('第4步'), findsOneWidget);
  });
  testWidgets('title only', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecipeView(dish: dish(false))),
      ),
    );
    expect(find.textContaining('待补充菜谱'), findsOneWidget);
  });
}
