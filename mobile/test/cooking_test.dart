import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/tag_filter.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/read_cache.dart';
import 'package:table_for_two/features/recipes/recipe_view.dart';

import 'meals_test.dart' show Plans, meal, egg, mount, tap;

final soup = {
  ...egg('不加葱'),
  'id': '2',
  'dish_id': '2',
  'name': '汤',
  'has_steps': false,
};

class CachedKitchen extends Kitchen {
  final cache = ReadCache('recipe-open', disk: false);
  @override
  ReadCache cacheFor(Session s) => cache;
}

class Kitchen extends Plans {
  Kitchen() {
    plans['1'] = meal('1', 'dinner', items: [egg('少盐'), soup]);
    plans['2'] = meal('2', 'late_night', items: [egg('多葱')]);
  }
  int body = 1;
  int detailReads = 0;
  Completer<Json>? pendingDetail;
  @override
  Json get dish => {
    ...super.dish,
    'recipe': {...super.dish['recipe'] as Json, 'body_rev': body},
  };
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'dishes/1') {
      detailReads++;
      if (pendingDetail != null) return pendingDetail!.future;
    }
    if (path == 'dishes/2') {
      return {
        ...dish,
        'id': '2',
        'name': '汤',
        'recipe': null,
        'has_steps': false,
      };
    }
    if (path == 'meals/1' && !plans.containsKey('1')) {
      throw const AccountError('已放弃', 410);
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

Future<void> start(WidgetTester t, Kitchen api) async {
  t.view.physicalSize = const Size(390, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await mount(t, api);
  await tap(t, find.text('餐桌'));
  await tap(t, find.text('洋葱炒鸡蛋'));
}

bool checked(WidgetTester t) =>
    t.widget<Checkbox>(find.byType(Checkbox).first).value!;
Future<void> swipe(WidgetTester t, double x) async {
  await t.drag(find.byType(RecipeView), Offset(x, 0));
  await t.pumpAndSettle();
}

class IngredientSearch extends Kitchen {
  @override
  Json get dish => {
    ...super.dish,
    'name': '香椿炒蛋',
    'main_ingredients': ['香椿', '鸡蛋'],
  };
}

class TaggedKitchen extends Kitchen {
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    if (uri.path == 'dishes' && !uri.queryParameters.containsKey('is_listed')) {
      const veg = {'id': '1', 'name': '蔬菜', 'position': 2};
      const eggs = {'id': '2', 'name': '鸡蛋', 'position': 1};
      return {
        'items': [
          {
            ...dish,
            'tags': [veg, eggs],
          },
          {
            ...dish,
            'id': '2',
            'name': '香椿炒蛋',
            'tags': [eggs],
          },
          {
            ...dish,
            'id': '3',
            'name': '手撕包菜',
            'tags': [veg],
          },
          {
            ...dish,
            'id': '4',
            'name': '米饭',
            'is_simple': true,
            'tags': [
              {'id': '5', 'name': '主食'},
            ],
          },
        ],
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
  testWidgets('recipe tags filter locally, combine with search and reset', (
    t,
  ) async {
    await mount(t, TaggedKitchen());
    await tap(t, find.text('菜谱'));
    expect(find.byTooltip('阅读设置'), findsNothing);
    expect(find.text('Aa'), findsNothing);
    expect(find.text('主食'), findsNothing);
    expect(find.text('全部菜谱'), findsNothing);
    expect(
      t.getCenter(find.text('鸡蛋')).dx,
      lessThan(t.getCenter(find.text('蔬菜')).dx),
    );
    FilterTag quickTag(String name) => t.widget<FilterTag>(
      find.byWidgetPredicate(
        (w) => w is FilterTag && w.underline && w.name == name,
      ),
    );
    expect(quickTag('全部').selected, isTrue);
    expect(quickTag('鸡蛋').selected, isFalse);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    await tap(t, find.text('鸡蛋'));
    expect(find.text('手撕包菜'), findsNothing);
    expect(find.text('香椿炒蛋'), findsOneWidget);
    await tap(t, find.byTooltip('展开菜谱标签'));
    Finder sheetTag(String name) => find.byWidgetPredicate(
      (w) => w is FilterTag && !w.underline && w.name == name,
    );
    final eggChip = sheetTag('鸡蛋');
    expect(t.widget<FilterTag>(eggChip).selected, isTrue);
    expect(find.byType(FilterChip), findsNothing);
    final chipRect = t.getRect(eggChip);
    await tap(t, sheetTag('蔬菜'));
    expect(t.getRect(eggChip), chipRect);
    await tap(t, find.text('查看 1 道菜谱'));
    expect(quickTag('鸡蛋').selected, isTrue);
    expect(quickTag('蔬菜').selected, isTrue);
    expect(quickTag('全部').selected, isFalse);
    expect(find.byType(Badge), findsNothing);
    expect(find.text('香椿炒蛋'), findsNothing);
    expect(find.text('洋葱炒鸡蛋'), findsOneWidget);
    await tap(t, find.byTooltip('搜索菜谱'));
    expect(find.text('Aa'), findsNothing);
    await t.enterText(find.byType(TextField), '香椿');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(find.text('没有符合筛选条件的菜谱'), findsOneWidget);
    await tap(t, find.byTooltip('展开菜谱标签'));
    expect(find.text('查看 0 道菜谱'), findsOneWidget);
    await tap(t, find.text('重置'));
    expect(find.text('查看 1 道菜谱'), findsOneWidget);
    await tap(t, find.byTooltip('关闭'));
    await tap(t, find.text('取消'));
    expect(find.text('香椿炒蛋'), findsNothing);
    await tap(t, find.text('全部'));
    expect(find.text('手撕包菜'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('simple dishes stay on the table and out of recipes', (t) async {
    final api = Kitchen();
    final rice = {...soup, 'name': '米饭', 'is_simple': true};
    api.plans
      ..clear()
      ..['1'] = {
        ...meal('1', 'dinner', items: [egg('少盐'), rice]),
        'recipe_count': 1,
        'recipe_names': ['洋葱炒鸡蛋'],
      };
    await mount(t, api);
    await tap(t, find.text('餐桌'));
    expect(find.text('米饭'), findsOneWidget);
    await tap(t, find.text('菜谱'));
    expect(find.text('米饭'), findsNothing);
    expect(find.text('洋葱炒鸡蛋'), findsWidgets);
  });

  testWidgets('ingredient match excludes seasoning-only hits', (t) async {
    final api = IngredientSearch()..plans.clear();
    await mount(t, api);
    await tap(t, find.text('菜谱'));
    await tap(t, find.byTooltip('搜索菜谱'));
    await t.enterText(find.byType(TextField), '鸡蛋');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(find.text('香椿炒蛋'), findsOneWidget);
    await t.enterText(find.byType(TextField), '生抽');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(find.text('香椿炒蛋'), findsNothing);
    expect(find.text('没有找到相关菜谱'), findsOneWidget);
    await tap(t, find.text('清空搜索'));
    expect(find.text('输入菜名或主要食材'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'search keeps meal context, returns to results and cancels to home',
    (t) async {
      final api = Kitchen();
      await mount(t, api);
      await tap(t, find.text('菜谱'));
      await tap(t, find.byTooltip('搜索菜谱'));
      expect(find.text('输入菜名或主要食材'), findsOneWidget);
      await t.enterText(find.byType(TextField), '鸡蛋');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('本餐'), findsOneWidget);
      await tap(t, find.text('本餐'));
      expect(find.text('本餐备注 · 少盐'), findsOneWidget);
      await tap(t, find.byType(BackButton));
      expect(find.text('搜索结果'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '鸡蛋',
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('本餐菜谱'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('library checks once per opening, never on a timer or resume', (
    t,
  ) async {
    final api = Kitchen();
    await mount(t, api);
    await tap(t, find.text('菜谱'));
    await tap(t, find.text('洋葱炒鸡蛋').first);
    expect(find.byTooltip('刷新'), findsNothing);
    expect(find.byTooltip('阅读设置'), findsOneWidget);
    await tap(t, find.byType(Checkbox).first);
    final reads = api.detailReads;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 31));
    expect(api.detailReads, reads);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(reads, 1);
    api.body = 2;
    await t.pump(const Duration(seconds: 16));
    await t.pumpAndSettle();
    expect(api.detailReads, reads);
    expect(find.textContaining('加载新版'), findsNothing);
    await tap(t, find.byType(BackButton));
    await tap(t, find.text('洋葱炒鸡蛋').first);
    expect(api.detailReads, reads + 1);
    expect(checked(t), isTrue);
    await tap(t, find.textContaining('加载新版'));
    expect(checked(t), isFalse);
    await tap(t, find.byType(BackButton));
    final stopped = api.detailReads;
    await t.pump(const Duration(seconds: 31));
    expect(api.detailReads, stopped);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a cached opening checks once even on timeout or late response', (
    t,
  ) async {
    final api = CachedKitchen();
    api.cache.put('dishes/1', api.dish, 0);
    final first = api.pendingDetail = Completer<Json>();
    await mount(t, api);
    await tap(t, find.text('菜谱'));
    await tap(t, find.text('洋葱炒鸡蛋').first);
    await tap(t, find.byType(Checkbox).first);
    await t.pump(const Duration(seconds: 16));
    await t.pump(const Duration(seconds: 16));
    expect(api.detailReads, 1);
    first.completeError(const AccountError('timeout'));
    await t.pumpAndSettle();
    expect(checked(t), isTrue);
    expect(find.textContaining('无法读取菜谱'), findsNothing);
    await tap(t, find.byType(BackButton));
    final delayed = api.pendingDetail = Completer<Json>();
    await tap(t, find.text('洋葱炒鸡蛋').first);
    await t.pump(const Duration(seconds: 16));
    expect(api.detailReads, 2);
    await tap(t, find.byType(BackButton));
    api.body = 2;
    delayed.complete(api.dish);
    await t.pumpAndSettle();
    expect(find.byType(RecipeView), findsNothing);
    expect(find.textContaining('加载新版'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('library stays independent of a single meal', (t) async {
    final api = Kitchen()..plans.remove('2');
    await mount(t, api);
    await tap(t, find.text('菜谱'));
    expect(find.byTooltip('切换本餐'), findsNothing);
    await tap(t, find.text('洋葱炒鸡蛋').first);
    await tap(t, find.byTooltip('标记第4步'));
    await tap(t, find.byType(BackButton));
    expect(find.text('洋葱炒鸡蛋'), findsOneWidget);
    expect(find.text('本餐菜谱'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'another member adds soup while reading and a completed table leaves the cooking choice intact',
    (t) async {
      final api = Kitchen();
      api.plans['1'] = meal('1', 'dinner', items: [egg('少盐')]);
      api.plans['3'] = {
        ...meal('3', 'breakfast', items: [egg('')]),
        'status': 'completed',
      };
      await start(t, api);
      expect(find.text('汤'), findsNothing);
      api.plans['1'] = meal('1', 'dinner', items: [egg('少盐'), soup]);
      await t.pump(const Duration(seconds: 16));
      await t.pumpAndSettle();
      expect(find.text('汤'), findsOneWidget);
      expect(find.text('本餐备注 · 少盐'), findsOneWidget);
      await tap(t, find.byType(BackButton));
      await tap(t, find.text('早餐'));
      await tap(t, find.text('菜谱'));
      expect(find.byTooltip('切换本餐'), findsNothing);
      await tap(t, find.byTooltip('搜索菜谱'));
      await t.enterText(find.byType(TextField), '鸡蛋');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('汤'), findsNothing);
      expect(find.text('搜索结果'), findsOneWidget);
      expect(find.text('本餐菜谱'), findsNothing);
      await tap(t, find.text('取消'));
      expect(find.text('汤'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'empty plan routes to the right table and no meals still allows lookup',
    (t) async {
      final api = Kitchen()..plans.clear();
      await mount(t, api);
      await tap(t, find.text('菜谱'));
      expect(find.byTooltip('切换本餐'), findsNothing);
      expect(find.text('全部菜谱'), findsNothing);
      api.plans['1'] = meal('1', 'dinner');
      await t.drag(find.text('洋葱炒鸡蛋'), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(find.textContaining('去菜单加菜'), findsNothing);
      await tap(t, find.text('餐桌'));
      await tap(t, find.text('去选菜'));
      expect(find.byTooltip('选择洋葱炒鸡蛋'), findsOneWidget);
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.text('加入餐桌'));
      expect(find.widgetWithText(FilledButton, '确认'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('one return after three switches, restores step and last dish', (
    t,
  ) async {
    final api = Kitchen();
    await start(t, api);
    expect(find.text('本餐备注 · 少盐'), findsOneWidget);
    await tap(t, find.text('食材清单'));
    await tap(t, find.byType(Checkbox));
    await t.ensureVisible(find.text('调味'));
    await t.pumpAndSettle();
    final y = t.getTopLeft(find.text('调味')).dy;
    await swipe(t, -250);
    expect(find.textContaining('待补充菜谱'), findsOneWidget);
    expect(find.text('本餐备注 · 不加葱'), findsOneWidget);
    await swipe(t, -250);
    expect(find.textContaining('待补充菜谱'), findsOneWidget);
    await tap(t, find.text('洋葱炒鸡蛋'));
    expect(t.getTopLeft(find.text('调味')).dy, closeTo(y, 2));
    await t.drag(find.byType(RecipeView), const Offset(0, 1450));
    await t.pumpAndSettle();
    expect(checked(t), isTrue);
    expect(find.text('调料'), findsNothing);
    await swipe(t, -250);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, find.text('查看菜谱'));
    expect(find.text('本餐备注 · 不加葱'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('same dish in another meal and library has separate progress', (
    t,
  ) async {
    await start(t, Kitchen());
    await tap(t, find.byType(Checkbox));
    await tap(t, find.byType(BackButton));
    await tap(t, find.text('夜宵'));
    await tap(t, find.text('查看菜谱'));
    expect(find.text('本餐备注 · 多葱'), findsOneWidget);
    expect(checked(t), isFalse);
    await tap(t, find.byType(BackButton));
    await tap(t, find.text('菜谱'));
    await tap(t, find.text('洋葱炒鸡蛋'));
    expect(find.textContaining('本餐备注'), findsNothing);
    expect(checked(t), isFalse);
    await tap(t, find.byType(BackButton));
    await tap(t, find.text('餐桌'));
    await tap(t, find.text('晚餐'));
    await tap(t, find.text('查看菜谱'));
    expect(checked(t), isTrue);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'note edits and resume keep progress until explicit body upgrade',
    (t) async {
      final api = Kitchen();
      await start(t, api);
      await tap(t, find.byType(Checkbox));
      api.plans['1']!['items'] = [egg('少油')];
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await t.drag(find.byType(RecipeView), const Offset(0, 1450));
      await t.pumpAndSettle();
      expect(find.text('本餐备注 · 少油'), findsOneWidget);
      expect(checked(t), isTrue);
      api.body = 2;
      expect(find.byTooltip('刷新'), findsNothing);
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(find.textContaining('加载新版'), findsNothing);
      await tap(t, find.byType(BackButton));
      await tap(t, find.text('洋葱炒鸡蛋').first);
      expect(checked(t), isTrue);
      await tap(t, find.textContaining('加载新版'));
      expect(checked(t), isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final event in ['跳过', '放弃', '开饭']) {
    testWidgets('remote $event preserves text until explicit exit', (t) async {
      final api = Kitchen();
      await start(t, api);
      await tap(t, find.byType(Checkbox));
      if (event == '放弃') {
        api.plans.remove('1');
      } else if (event == '开饭') {
        api.plans['1']!['status'] = 'completed';
      } else {
        api.plans['1']!['items'] = [
          {...egg('少盐'), 'is_skipped': true},
          soup,
        ];
      }
      await t.pump(const Duration(seconds: 16));
      await t.pumpAndSettle();
      expect(find.text('调味'), findsOneWidget);
      expect(checked(t), isTrue);
      if (event == '开饭') {
        expect(find.text('单独查阅'), findsNothing);
        expect(find.textContaining('知道了'), findsNothing);
      } else {
        await tap(t, find.text('单独查阅'));
        expect(checked(t), isFalse);
      }
      await tap(t, find.byType(BackButton));
      if (event == '跳过') {
        await tap(t, find.text('查看菜谱'));
        expect(find.text('本餐备注 · 不加葱'), findsOneWidget);
      } else {
        await tap(t, find.text('菜谱'));
        expect(find.text('夜宵'), findsNothing);
        expect(find.byTooltip('切换本餐'), findsNothing);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
