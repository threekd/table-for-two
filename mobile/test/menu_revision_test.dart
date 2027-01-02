import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/meals/draft_changes.dart';
import 'package:table_for_two/features/meals/meals.dart';
import 'package:table_for_two/features/menu/selection.dart';
import 'package:table_for_two/features/recipes/recipes.dart';

import 'meals_test.dart' show meal, egg, Plans, mount, tap;
import 'menu_test.dart' show example;

class Paged extends Plans {
  int pages = 0;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    if (path == 'categories') {
      return {
        'items': [
          {'id': '1', 'name': '荤菜'},
          {'id': '2', 'name': '想吃点肉'},
          {'id': '3', 'name': '今天想吃点清淡的'},
        ],
      };
    }
    if (uri.path == 'dishes' && uri.queryParameters['is_listed'] == 'true') {
      pages++;
      final more = uri.queryParameters.containsKey('cursor');
      return {
        'items': [
          {...example, 'id': more ? '2' : '1', 'name': more ? '酸辣豆芽' : '洋葱炒鸡蛋'},
        ],
        'next_cursor': more ? null : '2',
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

void main() {
  testWidgets('category highlight preserves label wrapping and row positions', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    for (final width in [320.0, 360.0, 390.0]) {
      t.view.physicalSize = Size(width, 800);
      await mount(t, Paged());
      final meat = find.text('想吃点肉');
      final longer = find.text('今天想吃点清淡的');
      final original = t.getRect(meat);
      final other = t.getRect(longer);
      expect(t.widget<Text>(meat).style!.fontFamily, 'MenuKai');
      expect(t.widget<Text>(meat).style!.fontSize, 16);
      expect(t.widget<Text>(meat).style!.fontWeight, FontWeight.w400);
      expect(other.height, original.height * 2);
      expect(original.height, t.getSize(find.text('荤菜')).height);
      await tap(t, meat);
      expect(t.widget<Text>(meat).style!.fontWeight, FontWeight.w600);
      expect(t.getRect(meat), original);
      expect(t.getRect(longer), other);
      await tap(t, longer);
      expect(t.getRect(longer), other);
      await t.pumpWidget(const SizedBox());
    }
  });
  test('filter unchanged duplicates, explicitly restore and replace against the original revision', () {
    final a = Pick(Dish(example))..note = '少盐';
    final b = Pick(Dish({...example, 'id': '2'}));
    final c = Pick(Dish({...example, 'id': '3'}))..note = '微辣';
    final rows = [
      egg('多葱'),
      {...egg('清汤'), 'id': '33', 'dish_id': '3', 'is_skipped': true},
    ];
    final m = Meal(meal('1', 'dinner', items: rows));
    final plan = DraftChanges([a, b, c], m, {}, {});
    expect(plan.patch, {
      'add': [
        {'dish_id': '2', 'note': null},
      ],
    });
    expect(plan.submitted, {'2': ''});
    final restored = DraftChanges([a, b, c], m, {'3'}, {'1'});
    expect(restored.edit, [
      {'item_id': '1', 'note': '少盐'},
      {'item_id': '33', 'is_skipped': false},
    ]);
    expect(restored.submitted, {'1': '少盐', '2': ''});
    expect(restored.matches(m), false);
    final fresh = meal(
      '1',
      'dinner',
      items: [
        egg('少盐'),
        {...egg(''), 'note': null, 'dish_id': '2', 'id': '22'},
        {...rows.last, 'is_skipped': false},
      ],
    );
    expect(restored.matches(Meal(fresh)), true);
    (fresh['items'] as List).last['note'] = '对方修改';
    expect(restored.matches(Meal(fresh)), false);
  });
  testWidgets('auto-load next page and keep menu position on filter changes', (
    t,
  ) async {
    final api = Paged();
    await mount(t, api);
    expect(api.pages, 2);
    expect(find.text('酸辣豆芽'), findsOneWidget);
    final y = t.getCenter(find.text('荤菜')).dy;
    await tap(t, find.text('荤菜'));
    expect(t.getCenter(find.text('荤菜')).dy, y);
    expect(find.text('清空筛选'), findsNothing);
    await tap(t, find.text('只看收藏'));
    expect(find.text('清空筛选'), findsNothing);
    await tap(t, find.byTooltip('搜索菜单'));
    final magnifier = find.descendant(
      of: find.byType(TextField),
      matching: find.byWidgetPredicate(
        (w) => w is PenIcon && w.name == 'search',
      ),
    );
    expect(t.getSize(magnifier), const Size.square(19));
    expect(find.text('今天想吃什么？'), findsNothing);
    await tap(t, find.byTooltip('退出搜索'));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'photo viewer returns to dish and a cancelled selection can be undone',
    (t) async {
      await mount(t, Plans());
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('已选 1 道菜'));
      await t.enterText(find.byType(TextFormField).first, '少盐');
      await tap(t, find.byTooltip('收起清单'));
      await tap(t, find.text('洋葱炒鸡蛋'));
      await tap(t, find.bySemanticsLabel('放大查看洋葱炒鸡蛋'));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tap(t, find.byTooltip('关闭大图'));
      expect(find.textContaining('本次备注'), findsOneWidget);
      await tap(t, find.text('取消选择'));
      await tap(t, find.text('撤销'));
      await tap(t, find.text('已选 1 道菜'));
      expect(find.text('少盐'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('meal note merge respects whole lines, limits and reconciliation', () {
    Meal withNote(String note) => Meal({...meal('1', 'dinner'), 'note': note});
    final current = withNote('少盐\n晚点吃');
    DraftChanges merge(String text) =>
        DraftChanges([], current, {}, {}, mealNote: text);
    expect(merge('少盐').hasChanges, isFalse);
    expect(merge('少').patch['note'], '少盐\n晚点吃\n少');
    expect(merge('微辣').matches(current), isFalse);
    expect(merge('微辣').matches(withNote('少盐\n晚点吃\n微辣')), isTrue);
    expect(merge('辣' * 2000).tooLong, isTrue);
  });
  testWidgets(
    'undo restores the last dish and meal note, clearing resets both',
    (t) async {
      await mount(t, Plans());
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('已选 1 道菜'));
      await t.enterText(find.byKey(const ValueKey('meal-note')), '早点吃');
      await tap(t, find.byTooltip('移除洋葱炒鸡蛋').last);
      await tap(t, find.text('撤销'));
      expect(find.text('早点吃'), findsOneWidget);
      await tap(t, find.text('清空'));
      await tap(t, find.text('确认清空'));
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('已选 1 道菜'));
      expect(find.text('早点吃'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final existing in [false, true]) {
    testWidgets('draft meal note is sent once with existing=$existing', (
      t,
    ) async {
      final api = Plans();
      if (existing) api.plans['1'] = {...meal('1', 'dinner'), 'note': '少盐'};
      await mount(t, api);
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('已选 1 道菜'));
      expect(find.text('添加整餐备注'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('meal-note')), '晚点吃');
      await tap(t, find.byTooltip('收起清单'));
      await tap(t, find.text('已选 1 道菜'));
      expect(find.text('晚点吃'), findsOneWidget);
      await tap(t, find.text('加入餐桌 · 1 道菜'));
      expect(find.text('新建餐次'), findsNothing);
      expect(find.text('添加整餐备注'), findsNothing);
      await tap(t, find.widgetWithText(FilledButton, '确认'));
      expect(api.plans.length, 1);
      expect(api.patches, existing ? 1 : 0);
      expect(api.plans['1']?['note'], existing ? '少盐\n晚点吃' : '晚点吃');
      await tap(t, find.text('菜单'));
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('已选 1 道菜'));
      expect(find.text('晚点吃'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('all duplicates allow viewing the table without a patch', (
    t,
  ) async {
    final api = Plans();
    api.plans['1'] = meal('1', 'dinner', items: [egg('原备注')]);
    await mount(t, api);
    await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
    await tap(t, find.text('加入餐桌'));
    expect(find.text('餐桌已有'), findsOneWidget);
    await tap(t, find.text('查看餐桌'));
    expect(api.patches, 0);
    await tap(t, find.text('菜单'));
    expect(find.text('已选 1 道菜'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'a concurrent edit invalidates explicit permission to replace a note',
    (t) async {
      final api = Plans();
      api.plans['1'] = meal('1', 'dinner', items: [egg('原备注')]);
      await mount(t, api);
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('已选 1 道菜'));
      await t.enterText(find.byType(TextFormField).first, '少油');
      await tap(t, find.byTooltip('收起清单'));
      await tap(t, find.text('加入餐桌'));
      await tap(t, find.text('用本次备注替换餐桌备注'));
      api.plans['1']!['rev'] = 2;
      api.plans['1']!['items'] = [egg('另一份备注')];
      await tap(t, find.widgetWithText(FilledButton, '确认'));
      expect(find.text('查看餐桌'), findsOneWidget);
      expect(find.textContaining('另一份备注'), findsWidgets);
      expect(api.patches, 1);
      await tap(t, find.text('用本次备注替换餐桌备注'));
      await tap(t, find.widgetWithText(FilledButton, '确认'));
      expect(api.patches, 2);
      expect((api.plans['1']!['items'] as List).first['note'], '少油');
      await t.pumpWidget(const SizedBox());
    },
  );
}
