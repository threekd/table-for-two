import 'package:table_for_two/features/meals/meal_fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';

import 'menu_test.dart' show MenuApi, logged;

Json meal(String id, String kind, {List<Json> items = const []}) => {
  'id': id,
  'rev': 1,
  'meal_date': '2026-01-01',
  'kind': kind,
  'status': 'active',
  'created_at': '2026-01-01T12:00:00.000Z',
  'item_count': items.length,
  'dish_names': [for (final i in items) i['name']],
  'items': items,
};
Json egg(String note) => {
  'id': '1',
  'dish_id': '1',
  'name': '洋葱炒鸡蛋',
  'is_listed': true,
  'has_steps': true,
  'is_skipped': false,
  'note': note,
};

class Plans extends MenuApi {
  final plans = <String, Json>{};
  final keys = <String>[];
  int patches = 0;
  bool lose = false;
  int completions = 0;
  bool lostCompletion = false;
  bool uploadFails = false;
  Json? completedBody;
  @override
  Future<String> uploadImage(Session session, List<int> bytes) async {
    if (uploadFails) throw const AccountError('timeout');
    return '7';
  }

  @override
  Future<Json> createMeal(Session session, String key, Json data) async {
    keys.add(key);
    expect(data['kind'], 'dinner');
    final result = plans.putIfAbsent(
      '1',
      () => meal('1', 'dinner', items: [egg('')]),
    );
    if (lose) {
      lose = false;
      throw const AccountError('timeout');
    }
    return result;
  }

  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (!path.startsWith('meals')) {
      return super.call(
        origin,
        path,
        method: method,
        data: data,
        session: session,
      );
    }
    final uri = Uri.parse(path);
    if (uri.path == 'meals') {
      reads++;
      return {
        'household_today': '2026-01-01',
        'items': uri.queryParameters.containsKey('before_date')
            ? []
            : plans.values.toList(),
      };
    }
    final id = uri.pathSegments[1];
    if (uri.path.endsWith('/abandon')) {
      plans.remove(id);
      return {};
    }
    final row = plans[id]!;
    if (uri.path.endsWith('/complete')) {
      completions++;
      if (data!['rev'] != row['rev']) {
        throw const AccountError('冲突', 409, 'revision_conflict');
      }
      completedBody = data;
      row['status'] = 'completed';
      row['rev']++;
      if (lostCompletion) throw const AccountError('timeout');
    }
    if (method == 'PATCH') {
      patches++;
      if (data!['rev'] != row['rev']) {
        throw const AccountError('冲突', 409, 'revision_conflict');
      }
      row['rev']++;
      if (data['edit'] != null) {
        row['items'] = [
          {...row['items'][0] as Json, ...data['edit'][0] as Json},
        ];
        row['item_count'] = (row['items'] as List)
            .where((e) => e['is_skipped'] != true)
            .length;
      }
      if (data['add'] != null) {
        row['items'] = [egg(data['add'][0]['note'] ?? '')];
        row['item_count'] = 1;
      }
    }
    return row;
  }
}

Future<void> mount(WidgetTester tester, Plans api) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RecipeLibrary(
        api: api,
        session: Session(logged.origin, logged.token, logged.profile, {
          ...logged.features,
          'meal_table',
        }),
        account: const Text('账号'),
        onExpired: () async {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

void main() {
  test('meal suggestion follows the household clock', () {
    final time = DateTime.utc(2026, 1, 1, 4);
    expect(suggestedKind('Asia/Shanghai', instant: time), 'lunch');
    expect(suggestedKind('UTC', instant: time), 'late_night');
  });
  testWidgets('empty table makes ordering the primary action', (t) async {
    await mount(t, Plans());
    await tap(t, find.text('餐桌'));
    expect(find.widgetWithText(FilledButton, '去菜单点餐'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '新建餐次'), findsOneWidget);
    await tap(t, find.text('去菜单点餐'));
    expect(find.text('洋葱炒鸡蛋'), findsOneWidget);
  });
  testWidgets('previewing another meal does not change the destination', (
    t,
  ) async {
    final api = Plans();
    api.plans['1'] = meal('1', 'dinner', items: [egg('原备注')]);
    api.plans['2'] = meal(
      '2',
      'lunch',
      items: [
        {...egg('预览午餐'), 'dish_id': '2', 'name': '小炒茄子'},
      ],
    );
    await mount(t, api);
    await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
    await tap(t, find.text('加入餐桌'));
    await tap(t, find.byTooltip('选中晚餐'));
    expect(find.text('查看餐桌'), findsOneWidget);
    expect(find.text('预览午餐'), findsNothing);
    await tap(t, find.text('已有 1 道').first);
    expect(find.text('预览午餐'), findsOneWidget);
    expect(find.text('查看餐桌'), findsOneWidget);
    expect(api.patches, 0);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('all skipped can be restored on a small phone', (t) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = Plans();
    api.plans['1'] = meal(
      '1',
      'dinner',
      items: [
        {...egg('少糖'), 'is_skipped': true},
      ],
    )..['item_count'] = 0;
    await mount(t, api);
    await tap(t, find.text('餐桌'));
    expect(find.text('确认开饭'), findsNothing);
    await tap(t, find.text('恢复'));
    expect(find.text('确认开饭'), findsOneWidget);
    expect(api.patches, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'abandon needs confirmation, leaves the draft and selects another meal',
    (tester) async {
      final api = Plans();
      api.plans['1'] = meal('1', 'dinner');
      api.plans['2'] = meal('2', 'late_night');
      await mount(tester, api);
      await tap(tester, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(tester, find.text('餐桌'));
      await tap(tester, find.byTooltip('餐次操作'));
      await tap(tester, find.text('放弃餐次'));
      await tap(tester, find.text('保留餐次'));
      expect(api.plans.length, 2);
      await tap(tester, find.byTooltip('餐次操作'));
      await tap(tester, find.text('放弃餐次'));
      await tap(tester, find.text('确认放弃'));
      expect(api.plans.keys.single, '2');
      expect(find.text('今天 · 01月01日'), findsOneWidget);
      expect(find.text('夜宵'), findsOneWidget);
      await tap(tester, find.text('菜单'));
      expect(find.text('已选 1 道菜'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'lost creation response reuses the same key and clears only on success',
    (tester) async {
      final api = Plans()..lose = true;
      await mount(tester, api);
      await tap(tester, find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(tester, find.text('加入餐桌'));
      await tap(tester, find.text('新建晚餐并加入 1 道'));
      expect(api.keys.length, 1);
      await tap(tester, find.text('用原请求核对'));
      expect(api.keys.length, 2);
      expect(api.keys.toSet().length, 1);
      expect(find.byTooltip('编辑洋葱炒鸡蛋'), findsOneWidget);
      await tap(tester, find.text('菜单'));
      expect(find.text('加入餐桌'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'changing draft destination does not modify saved meals until confirmation',
    (tester) async {
      final api = Plans();
      api.plans['1'] = meal('1', 'dinner');
      api.plans['2'] = meal('2', 'late_night');
      await mount(tester, api);
      await tap(tester, find.text('餐桌'));
      await tap(tester, find.text('去选菜'));
      expect(find.text('菜单'), findsNothing);
      await tap(tester, find.byTooltip('选择洋葱炒鸡蛋'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('夜宵'));
      await tap(tester, find.text('去选菜'));
      await tap(tester, find.text('取消'));
      await tap(tester, find.text('去选菜'));
      await tap(tester, find.text('把 1 道改到夜宵'));
      await tap(tester, find.text('加入餐桌'));
      expect(api.patches, 0);
      await tap(tester, find.text('加入夜宵 · 1 道'));
      expect(api.plans['1']!['item_count'], 0);
      expect(api.plans['2']!['item_count'], 1);
      expect(find.byTooltip('编辑洋葱炒鸡蛋'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'stale notes require a second explicit save and background stops polling',
    (tester) async {
      final api = Plans();
      api.plans['1'] = meal('1', 'dinner', items: [egg('原备注')]);
      await mount(tester, api);
      await tap(tester, find.text('餐桌'));
      await tap(tester, find.byTooltip('编辑洋葱炒鸡蛋'));
      await tap(tester, find.text('口味备注'));
      await tester.enterText(find.byType(TextField).last, '少盐');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text('继续编辑'));
      expect(find.text('少盐'), findsOneWidget);
      expect(api.patches, 0);
      api.plans['1']!['rev'] = 2;
      api.plans['1']!['items'] = [egg('对方的备注')];
      await tap(tester, find.text('保存备注'));
      expect(find.textContaining('对方的备注'), findsWidgets);
      expect(find.text('少盐'), findsOneWidget);
      expect(api.patches, 1);
      await tap(tester, find.text('使用我的备注'));
      expect(api.patches, 2);
      expect(find.text('少盐'), findsOneWidget);
      final before = api.reads;
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(api.reads, before + 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 30));
      expect(api.reads, before + 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(api.reads, before + 4);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
