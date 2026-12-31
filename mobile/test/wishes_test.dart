import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';

import 'journal_test.dart' show Records, back;
import 'meals_test.dart' show tap;
import 'menu_test.dart' show logged;

class PoolApi extends Records {
  Json wish = {'id': '1', 'rev': 1, 'name': '想吃鸡蛋', 'state': 'pending'};
  final extra = <Json>[];
  int created = 0;
  bool lostWish = false;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    if (uri.path == 'wishes') {
      if (method == 'POST') {
        created++;
        wish = {...wish, ...data!};
        if (lostWish) throw const AccountError('timeout');
        return wish;
      }
      final q = uri.queryParameters;
      return {
        'items': [
          if ((q['archived'] == 'true') == (wish['archived_at'] != null) &&
              (q['state'] == null || q['state'] == wish['state']))
            wish,
          ...extra,
        ],
      };
    }
    if (uri.path == 'wishes/1') {
      if (method == 'PATCH') {
        if (data!['rev'] != wish['rev']) {
          throw const AccountError('冲突', 409, 'revision_conflict');
        }
        wish = {...wish, ...data, 'rev': wish['rev'] + 1};
        if (data.containsKey('archived')) {
          wish['archived_at'] = data['archived'] ? 'now' : null;
        }
        if (data['dish_id'] != null) wish['dish'] = dish;
        if (data['state'] == 'fulfilled') {
          wish['fulfilled_date'] = '2026-01-01';
          if (data['fulfilled_item_id'] == '1') {
            wish['dish'] = dish;
            wish['meal_id'] = '1';
          }
        }
      }
      return wish;
    }
    if (uri.path == 'wishes/1/create-dish') {
      throw const AccountError('已存在', 409, 'name_taken', [], ['1']);
    }
    if (uri.path == 'journal') {
      return {
        'items': [
          {
            'meal_id': '1',
            'meal_date': '2026-01-01',
            'kind': 'dinner',
            'dishes': [
              {'dish_id': '1', 'item_id': '1', 'name': '炒蛋'},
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

Future<void> start(WidgetTester t, PoolApi api) async {
  t.view.physicalSize = const Size(390, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: RecipeLibrary(
        api: api,
        session: Session(logged.origin, logged.token, logged.profile, {
          ...logged.features,
          'meal_table',
          'journal',
          'wishes',
        }),
        account: const Text('账号'),
        onExpired: () async {},
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> pool(WidgetTester t) async {
  await tap(t, find.text('许愿'));
  expect(find.text('许愿池'), findsOneWidget);
  expect(find.text('保存愿望'), findsOneWidget);
}

void main() {
  testWidgets(
    'legacy wishes group with pending above fulfilled without filters',
    (t) async {
      final api = PoolApi();
      api.wish['state'] = 'learning';
      api.extra.add({
        'id': '2',
        'name': '鱼',
        'state': 'fulfilled',
        'rev': 1,
        'fulfilled_date': '2026-01-01',
      });
      await start(t, api);
      await pool(t);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('学习中'), findsNothing);
      final positions = [
        '待实现',
        '想吃鸡蛋',
        '已实现',
        '鱼',
      ].map((s) => t.getTopLeft(find.text(s)).dy).toList();
      expect(positions, orderedEquals([...positions]..sort()));
      await tap(t, find.text('想吃鸡蛋'));
      expect(find.text('学习中'), findsNothing);
      expect(find.text('标记已实现'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('inline draft survives archive and prompts on leaving', (
    t,
  ) async {
    final api = PoolApi();
    await start(t, api);
    await pool(t);
    await t.enterText(find.byType(TextField).first, '红烧茄子');
    await tap(t, find.text('备注、链接和照片'));
    await t.enterText(find.byType(TextField).at(1), '微辣');
    await tap(t, find.text('收起补充信息'));
    expect(find.text('学习中'), findsNothing);
    await tap(t, find.byTooltip('愿望更多'));
    await tap(t, find.text('查看归档'));
    await back(t);
    expect(find.text('红烧茄子'), findsOneWidget);
    await back(t);
    expect(find.text('离开许愿？'), findsOneWidget);
    await tap(t, find.text('取消'));
    await tap(t, find.text('保存愿望'));
    expect(api.created, 1);
    expect(api.wish['note'], '微辣');
    expect(find.text('红烧茄子'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('待实现'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'wish shortcut opens meal directly and returns to fulfilled group',
    (t) async {
      final api = PoolApi();
      api.wish.addAll({
        'state': 'fulfilled',
        'fulfilled_date': '2026-01-01',
        'meal_id': '1',
        'fulfilled_item_id': '1',
      });
      await start(t, api);
      await pool(t);
      expect(find.text('待实现'), findsNothing);
      await tap(t, find.text('查看食记'));
      expect(find.text('食记详情'), findsOneWidget);
      await back(t);
      expect(find.text('愿望详情'), findsNothing);
      expect(find.text('已实现'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('narrow wish notes handle long text and archive navigation', (
    t,
  ) async {
    final api = PoolApi();
    api.wish.addAll({
      'name': '想吃的菜' * 20,
      'note': '多一点蒜' * 30,
      'source_url': 'https://example.com',
    });
    await start(t, api);
    t.view.physicalSize = const Size(320, 600);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pool(t);
    expect(find.byKey(const ValueKey('1')), findsOneWidget);
    await tap(t, find.byTooltip('愿望更多'));
    await tap(t, find.text('查看归档'));
    expect(find.text('还没有归档愿望'), findsOneWidget);
    await tap(t, find.byTooltip('返回当前愿望'));
    expect(find.text('许愿池'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'every tab returns from drawer and keeps its active destination',
    (t) async {
      final api = PoolApi();
      await start(t, api);
      for (final entry in ['菜单', '餐桌', '菜谱', '食记']) {
        await tap(t, find.text(entry).last);
        await tap(t, find.byTooltip('餐桌账号'));
        expect(find.text('许愿池'), findsNothing);
        expect(find.text('服务器设置'), findsOneWidget);
        await back(t);
        final marker = {
          '菜单': '今天想吃什么？',
          '餐桌': '查看食记',
          '菜谱': '搜索菜谱',
          '食记': '食记日历',
        }[entry]!;
        expect(
          entry == '食记'
              ? find.byTooltip('筛选食记')
              : entry == '菜谱'
              ? find.byTooltip(marker)
              : find.text(marker),
          findsOneWidget,
        );
      }
      await tap(t, find.byTooltip('餐桌账号'));
      await tap(t, find.text('服务器设置'));
      expect(find.byTooltip('重新检查连接'), findsOneWidget);
      await back(t);
      await tap(t, find.byTooltip('餐桌账号'));
      await tap(t, find.text('关于应用'));
      expect(find.text('Table for Two'), findsOneWidget);
      await back(t);
      await tap(t, find.byTooltip('筛选食记'));
      expect(find.textContaining('自定义日期范围'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'quick wish keeps search and selection, duplicated names need acknowledgement',
    (t) async {
      final api = PoolApi();
      await start(t, api);
      await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(t, find.byTooltip('搜索菜单'));
      await t.enterText(find.byType(TextField), '想吃鸡蛋');
      await t.pump(const Duration(milliseconds: 450));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('退出搜索'));
      await tap(t, find.text('许愿'));
      expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        '想吃鸡蛋',
      );
      await tap(t, find.text('保存愿望'));
      expect(api.created, 0);
      await tap(t, find.text('继续保存'));
      expect(api.created, 1);
      expect(find.text('许愿池'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      await back(t);
      expect(find.text('已选 1 道菜'), findsOneWidget);
      expect(find.text('想吃鸡蛋'), findsOneWidget);
      await tap(t, find.byTooltip('餐桌账号'));
      await tap(t, find.text('主题与阅读'));
      await tap(t, find.text('现代极简'));
      await back(t);
      expect(find.text('已选 1 道菜'), findsOneWidget);
      expect(find.text('想吃鸡蛋'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('a date-only wish links later without changing its date', (
    t,
  ) async {
    final api = PoolApi();
    api.wish.addAll({'state': 'fulfilled', 'fulfilled_date': '2020-01-01'});
    await start(t, api);
    await pool(t);
    await tap(t, find.text('想吃鸡蛋'));
    await tap(t, find.text('关联食记'));
    await tap(t, find.text('2026-01-01 · 晚餐'));
    await tap(t, find.text('炒蛋'));
    await tap(t, find.text('确认关联'));
    expect(api.wish['fulfilled_item_id'], '1');
    expect(api.wish['fulfilled_date'], '2020-01-01');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('link actual meal, view journal and return to the same wish', (
    t,
  ) async {
    final api = PoolApi();
    await start(t, api);
    await pool(t);
    await tap(t, find.text('想吃鸡蛋'));
    await tap(t, find.text('标记已实现'));
    await tap(t, find.text('关联食记'));
    await tap(t, find.text('2026-01-01 · 晚餐'));
    await tap(t, find.text('炒蛋'));
    await tap(t, find.text('保存实现记录'));
    expect(api.wish['fulfilled_item_id'], '1');
    await tap(t, find.text('查看食记'));
    expect(find.text('食记详情'), findsOneWidget);
    await back(t);
    expect(find.text('愿望详情'), findsOneWidget);
    await back(t);
    await back(t);
    expect(find.text('今天想吃什么？'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'duplicate conversion offers existing dish; archive and restore preserve state',
    (t) async {
      final api = PoolApi();
      await start(t, api);
      await pool(t);
      await tap(t, find.text('想吃鸡蛋'));
      expect(find.text('学习中'), findsNothing);
      await tap(t, find.text('创建下架菜品'));
      await tap(t, find.text('创建并关联'));
      await tap(t, find.text('关联已有菜品'));
      expect(api.wish['dish_id'], '1');
      await tap(t, find.text('归档愿望'));
      await tap(t, find.byTooltip('愿望更多'));
      await tap(t, find.text('查看归档'));
      await tap(t, find.text('想吃鸡蛋'));
      await tap(t, find.text('恢复愿望'));
      expect(api.wish['state'], 'pending');
      expect(api.wish['archived_at'], isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('edited content survives a version conflict', (t) async {
    final api = PoolApi();
    await start(t, api);
    await pool(t);
    await tap(t, find.text('想吃鸡蛋'));
    await tap(t, find.text('编辑'));
    await t.enterText(find.byType(TextField).at(1), '少盐');
    api.wish = {...api.wish, 'note': '少油', 'rev': 2};
    await tap(t, find.text('保存愿望'));
    expect(find.textContaining('少油'), findsOneWidget);
    expect(api.wish['note'], '少油');
    await tap(t, find.text('保留我的草稿'));
    await tap(t, find.text('保存愿望'));
    expect(api.wish['note'], '少盐');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'lost create response requires manual verification, not an automatic second write',
    (t) async {
      final api = PoolApi()..lostWish = true;
      await start(t, api);
      await tap(t, find.text('许愿'));
      await t.enterText(find.byType(TextField).first, '番茄汤');
      await tap(t, find.text('保存愿望'));
      expect(find.text('提交结果待核对'), findsOneWidget);
      expect(api.created, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
}
