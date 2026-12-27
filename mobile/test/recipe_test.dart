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
    expect(find.text('生抽'), findsOneWidget);
    expect(find.text('15ml'), findsWidgets);
    expect(find.textContaining('生抽 15ml'), findsOneWidget);
    await tester.tap(find.text('食材清单'));
    await tester.pumpAndSettle();
    expect(find.text('调料'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('调味'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('生抽'), findsNothing);
    expect(find.text('生抽 15ml', findRichText: true), findsNothing);
    expect(find.textContaining('生抽 15ml'), findsOneWidget);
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
    expect(find.text('食材用量'), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('洋葱炒鸡蛋'),
      ),
      findsOneWidget,
    );
    expect(t.getSize(find.byType(BottomSheet)).height, lessThanOrEqualTo(480));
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
  testWidgets('checked prep stays legible and sources jump to the end', (
    t,
  ) async {
    final recipe = Dish(
      jsonDecode(File('../contracts/dish-detail.json').readAsStringSync()),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecipeView(dish: recipe)),
      ),
    );
    await t.tap(find.text('食材清单'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    final tile = t.widget<CheckboxListTile>(
      find.byType(CheckboxListTile).first,
    );
    expect(tile.value, isTrue);
    expect(
      (tile.title! as Text).style!.decoration,
      isNot(TextDecoration.lineThrough),
    );
    expect(t.widget<Text>(find.text('调味')).style!.fontWeight, FontWeight.w700);
    await t.tap(find.text('目录'));
    await t.pumpAndSettle();
    final target = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('参考资料'),
    );
    await t.scrollUntilVisible(
      target,
      140,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.open_in_new).hitTestable(), findsOneWidget);
  });
  test('keep missing portions and distinguish similar amounts', () {
    final extra = supplementalAmounts({
      'text': '加入盐 10g、糖3g。',
      'amounts': [
        {'name': '盐', 'amount': '1g'},
        {'name': '糖', 'amount': '3 g'},
        {'name': '葱', 'amount': '2根'},
      ],
    });
    expect(extra.map((a) => a['name']), ['盐', '葱']);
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
