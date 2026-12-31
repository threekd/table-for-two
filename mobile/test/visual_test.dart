import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';

import '../tool/visual_lab.dart' as lab;

void main() {
  test('art prefers the dish name and handles unknown food', () {
    expect(dishArt('洋葱炒鸡蛋', ['牛肉']), 14);
    expect(dishArt('番茄炒蛋'), 15);
    expect(dishArt('今日特供', ['排骨']), 3);
    expect(dishArt('今日特供'), 36);
    expect(inkIcons.split(' ').toSet(), hasLength(58));
  });
  for (final mode in ['normal', 'large', 'empty']) {
    testWidgets('four home pages $mode', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(
        mode == 'normal' ? 390 : 320,
        mode == 'normal' ? 844 : 640,
      );
      addTearDown(t.view.reset);
      final api = lab.LabApi(empty: mode == 'empty', stress: mode == 'large');
      await t.pumpWidget(
        MaterialApp(
          theme: RecipeStyle.theme(Appearance.journal),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(mode == 'large' ? 1.6 : 1),
            ),
            child: child!,
          ),
          home: lab.sample(api),
        ),
      );
      await t.pumpAndSettle();
      if (mode == 'normal') {
        expect(find.text('可乐鸡翅'), findsOneWidget);
        final favorites = find.text('只看收藏');
        final tags = find.text('标签');
        final chevron = find.byWidgetPredicate(
          (w) => w is PenIcon && w.name == 'down',
        );
        expect(t.getCenter(tags).dy, closeTo(t.getCenter(favorites).dy, 1));
        expect(t.getRect(tags).right, lessThan(t.getCenter(chevron.first).dx));
        for (final label in [favorites, tags]) {
          final target = find
              .ancestor(of: label, matching: find.byType(InkWell))
              .first;
          expect(t.getSize(target).height, greaterThanOrEqualTo(48));
        }
        await t.tap(favorites);
        await t.pumpAndSettle();
        expect(find.text('手撕包菜'), findsNothing);
        await t.tap(favorites);
        await t.pumpAndSettle();
        expect(find.text('手撕包菜'), findsOneWidget);
        await t.tap(find.byTooltip('选择可乐鸡翅'));
        await t.pumpAndSettle();
        expect(find.text('已选 1 道菜'), findsOneWidget);
      }
      for (final label in ['餐桌', '菜谱', '食记', '菜单']) {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        if (mode != 'empty' && label == '菜谱') {
          expect(find.text('本餐菜谱'), findsNothing);
          expect(find.byTooltip('搜索菜谱'), findsOneWidget);
        }
        if (mode != 'empty' && label == '食记') {
          expect(find.text('食记日历'), findsOneWidget);
        }
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
