import 'dart:async';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/recipes/appearance.dart';
import 'package:table_for_two/features/recipes/library.dart';
import 'package:table_for_two/features/meals/meals.dart';
import 'package:table_for_two/main.dart';

import 'cooking_test.dart' show swipe;
import 'wishes_test.dart' show PoolApi;
import 'journal_test.dart' show back;
import 'meals_test.dart' show meal, egg, tap;
import 'menu_test.dart' show logged;

const full = {'menu_filters', 'favorites', 'meal_table', 'journal', 'wishes'};

class Changing extends PoolApi {
  Set<String> available = full;
  String key = 'home', today = '2026-01-01';
  bool offline = false, cleared = false;
  Completer<Json>? pending;
  int waiting = 0;
  @override
  Future<Session> authenticate(String origin, String path, Json data) =>
      restore(origin, 'second');
  @override
  Future<Json?> saved() async => {
    'origin': logged.origin,
    'token': logged.token,
  };
  @override
  Future<void> remember(String origin, {String? token}) async {
    cleared = true;
  }

  @override
  Future<Session> restore(String origin, String token) async =>
      Session(origin, token, {
        'member': {'nickname': '桃子', 'is_admin': false},
        'household': {'name': '家', 'instance_key': key},
      }, available);
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'instance') {
      if (offline) throw const AccountError('离线');
      return {
        'initialized': true,
        'api_majors': [1],
        'instance_key': key,
        'features': available.toList(),
      };
    }
    if (path == 'dishes/1' && pending != null) {
      waiting++;
      return pending!.future;
    }
    if (path == 'sessions/current') return {};
    if (path == 'dishes/3') return {...dish, 'id': '3', 'name': soup['name']};
    final uri = Uri.parse(path);
    if (uri.path == 'meals') {
      final earlier = uri.queryParameters.containsKey('before_date');
      return {
        'household_today': today,
        'items': [
          for (final p in plans.values)
            if ((p['meal_date'] != today) == earlier) p,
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

class Large extends LocalAppearance {
  final Appearance theme;
  Large(this.theme);
  @override
  Future<ReadingOptions> read() async => (theme: theme, size: PrintSize.extra);
  @override
  Future<void> write(ReadingOptions value) async {}
}

Future<void> small(WidgetTester t, Changing api, Appearance theme) async {
  t.view.physicalSize = const Size(320, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetViewInsets);
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(1.6),
          padding: const EdgeInsets.only(top: 20, bottom: 18),
        ),
        child: child!,
      ),
      home: RecipeLibrary(
        api: api,
        session: await api.restore(logged.origin, logged.token),
        account: const SizedBox(),
        onExpired: () async {},
        preferences: Large(theme),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> resume(WidgetTester t) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

void main() {
  test('midnight keeps the selected one of two dinners', () async {
    final api = Changing();
    api.plans['1'] = meal('1', 'dinner', items: [egg('少盐')]);
    api.plans['2'] = meal('2', 'dinner', items: [egg('加葱')]);
    final table = MealTable(MealApi(api, logged), () async {});
    addTearDown(table.dispose);
    await table.refresh(select: '2');
    api.today = '2026-01-02';
    api.plans['3'] = {...meal('3', 'dinner'), 'meal_date': api.today};
    await table.refresh();
    expect(table.current?.id, '2');
    expect(table.cooking?.id, '2');
  });
  testWidgets(
    'offline resume, partial features, late detail and replaced household',
    (t) async {
      final api = Changing();
      await t.pumpWidget(
        ProviderScope(
          overrides: [accountApiProvider.overrideWithValue(api)],
          child: const MainApp(),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      api.offline = true;
      await resume(t);
      expect(find.text('已选 1 道菜'), findsOneWidget);
      api.offline = false;
      api.available = {'menu_filters', 'unknown'};
      await resume(t);
      expect(find.text('餐桌'), findsNothing);
      expect(find.byTooltip('收藏洋葱炒鸡蛋'), findsNothing);
      expect(find.text('菜单'), findsOneWidget);
      await tap(t, find.text('菜谱'));
      api.pending = Completer<Json>();
      await t.tap(find.text('洋葱炒鸡蛋').first);
      await t.pump();
      expect(api.waiting, 1);
      api.available = {};
      await resume(t);
      api.pending!.complete(api.dish);
      await t.pumpAndSettle();
      expect(find.text('我的菜谱'), findsOneWidget);
      expect(find.text('菜单'), findsNothing);
      api.key = 'elsewhere';
      await resume(t);
      expect(api.cleared, isTrue);
      await back(t);
      expect(find.text('洋葱炒鸡蛋'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'another account cannot replay the previous draft or expire from an old callback',
    (t) async {
      final api = Changing();
      await t.pumpWidget(
        ProviderScope(
          overrides: [accountApiProvider.overrideWithValue(api)],
          child: const MainApp(),
        ),
      );
      await t.pumpAndSettle();
      final previous = t.widget<RecipeLibrary>(find.byType(RecipeLibrary));
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.byTooltip('餐桌账号'));
      await tap(t, find.text('个人设置'));
      await t.ensureVisible(find.text('退出登录'));
      await tap(t, find.text('退出登录'));
      await tap(t, find.text('仍然退出'));
      await t.enterText(find.byType(TextField).first, 'second');
      await t.enterText(find.byType(TextField).last, 'test');
      await tap(t, find.text('登录'));
      await previous.onExpired();
      await t.pumpAndSettle();
      expect(await api.verifyWrite!(previous.session), isFalse);
      expect(
        t.widget<RecipeLibrary>(find.byType(RecipeLibrary)).session.token,
        'second',
      );
      await back(t);
      expect(find.text('已选 1 道菜'), findsNothing);
      expect(find.byTooltip('选择洋葱炒鸡蛋'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final theme in Appearance.values) {
    testWidgets('$theme small menu, keyboard, theme and submission', (t) async {
      final api = Changing()..plans.clear();
      await small(t, api, theme);
      for (final label in ['收藏洋葱炒鸡蛋', '选择洋葱炒鸡蛋']) {
        if (label.startsWith('收藏')) {
          await tap(t, find.text('洋葱炒鸡蛋').first);
        }
        final target = find.byTooltip(label);
        final size = t.getSize(target);
        expect(size.shortestSide, greaterThanOrEqualTo(48));
        expect(t.getSemantics(target).getSemanticsData().tooltip, label);
        await tap(t, target);
        if (label.startsWith('收藏')) {
          await back(t);
        }
      }
      await tap(t, find.text('荤菜'));
      await tap(t, find.text('只看收藏'));
      await tap(t, find.byTooltip('搜索菜单'));
      await t.enterText(find.byType(TextField), '洋葱');
      await t.pump(const Duration(milliseconds: 450));
      await t.pumpAndSettle();
      expect(api.last!.queryParameters['favorites_only'], 'true');
      await tap(t, find.byTooltip('退出搜索'));
      await tap(t, find.text('许愿'));
      await t.enterText(find.byType(TextField).first, '番茄汤');
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpAndSettle();
      await tap(t, find.text('保存愿望'));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(api.created, 1);
      expect(find.text('许愿池'), findsOneWidget);
      await back(t);
      await tap(t, find.byTooltip('餐桌账号'));
      await tap(t, find.text('主题与阅读'));
      await tap(t, find.text(theme == Appearance.journal ? '现代极简' : '便签手账'));
      await back(t);
      expect(find.text('洋葱'), findsOneWidget);
      expect(find.text('已选 1 道菜'), findsOneWidget);
      await tap(t, find.text('加入餐桌'));
      await tap(t, find.text('新建晚餐并加入 1 道'));
      expect(api.keys, hasLength(1));
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('$theme small target switch', (t) async {
      final api = Changing();
      api.plans['1'] = meal('1', 'dinner');
      api.plans['2'] = meal('2', 'late_night');
      await small(t, api, theme);
      await tap(t, find.text('餐桌'));
      await tap(t, find.text('去选菜'));
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await back(t);
      await tap(t, find.text('夜宵'));
      await tap(t, find.text('去选菜'));
      await tap(t, find.text('取消'));
      await tap(t, find.text('去选菜'));
      await tap(t, find.text('把 1 道改到夜宵'));
      await tap(t, find.text('加入餐桌'));
      await tap(t, find.text('加入夜宵 · 1 道'));
      expect(api.plans['1']!['item_count'], 0);
      expect(api.plans['2']!['item_count'], 1);
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('$theme small reading, review and journal', (t) async {
      final api = Changing();
      api.soup['dish_id'] = '3';
      api.soup['name'] = '香菇玉米山药胡萝卜竹荪炖老母鸡汤';
      api.plans['1'] = meal('1', 'dinner', items: [egg('少盐'), api.soup]);
      api.plans['2'] = meal('2', 'dinner');
      await small(t, api, theme);
      await tap(t, find.text('餐桌'));
      await tap(t, find.text('洋葱炒鸡蛋'));
      await tap(t, find.byTooltip('阅读设置'));
      await back(t);
      for (final x in [-200.0, 200.0, -200.0]) {
        await swipe(t, x);
      }
      await back(t);
      await tap(t, find.text('查看菜谱'));
      expect(find.text('本餐备注 · 清汤'), findsOneWidget);
      await back(t);
      await tap(t, find.text('确认开饭'));
      await tap(t, find.text('补一道菜'));
      await tap(t, find.text('素菜'));
      await tap(t, find.text('青菜'));
      var cancelled = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'),
        (call) async {
          cancelled = call.method == 'pickImage';
          return null;
        },
      );
      await tap(t, find.text('拍张合照（可选）'));
      expect(cancelled, isTrue);
      expect(find.text('确认开饭 · 3 道菜'), findsOneWidget);
      await tap(t, find.byTooltip('关闭核对'));
      await tap(t, find.text('放弃本次核对'));
      expect(api.completions, 0);
      await tap(t, find.text('确认开饭'));
      await tap(t, find.text('确认开饭 · 2 道菜'));
      await tap(t, find.text('查看食记'));
      await tap(t, find.text('洋葱炒鸡蛋'));
      await back(t);
      expect(find.text('食记详情'), findsOneWidget);
      await back(t);
      expect(find.text('查看食记'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
}
