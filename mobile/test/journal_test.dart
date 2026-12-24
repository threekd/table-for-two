import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';

import 'meals_test.dart' show Plans, meal, egg, tap;
import 'menu_test.dart' show logged;

class Records extends Plans {
  Records() {
    plans['1'] = {
      ...meal(
        '1',
        'dinner',
        items: [
          {...egg('少盐'), 'name': '炒蛋'},
          soup,
        ],
      ),
      'status': 'completed',
      'rev': 2,
    };
  }
  final soup = {...egg('清汤'), 'name': '汤', 'id': '2', 'dish_id': '2'};
  int previews = 0, commits = 0, puts = 0;
  bool conflict = false;
  String? filter;
  Json get record => plans['1']!;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path);
    if (uri.path == 'journal') {
      filter = uri.queryParameters['dish_id'];
      return {
        'items': [
          {...record, 'meal_id': '1', 'dishes': record['items']},
        ],
      };
    }
    if (path == 'journal/1') return {'meal': record};
    if (path.endsWith('/corrections/preview')) {
      previews++;
      final removed = (data!['actual_items'] as List).length == 1;
      return {
        'restorable': [],
        'impact_token': 'token$previews',
        'requires_confirmation': removed,
        'affected': [
          if (removed)
            {
              'name': '汤',
              'wishes': [
                {'name': '想喝汤', 'archived': true},
              ],
            },
        ],
      };
    }
    if (path.endsWith('/corrections/commit')) {
      commits++;
      expect(data!['impact_token'], 'token2');
      expect(data['confirmed'], isTrue);
      record['items'] = [record['items'][0]];
      record['rev']++;
      if (lose) throw const AccountError('丢回执');
      return record;
    }
    if (path.endsWith('/photos')) {
      puts++;
      expect(method, 'PUT');
      if (conflict) {
        record['rev']++;
        record['photos'] = [
          {'id': '8'},
        ];
        throw const AccountError('冲突', 409, 'revision_conflict');
      }
      expect(data!['rev'], record['rev']);
      record['photos'] = [
        for (final id in data['photo_ids']) {'id': id},
      ];
      record['rev']++;
      return record;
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

Future<void> start(WidgetTester t, Records api) async {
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
        }),
        account: const SizedBox(),
        onExpired: () async {},
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  testWidgets('first photo becomes cover only after explicit save', (t) async {
    final api = Records();
    api.record['photos'] = [
      {'id': '7'},
      {'id': '8'},
    ];
    await start(t, api);
    await tap(t, find.text('餐桌'));
    await tap(t, find.text('管理合照'));
    await tap(t, find.byTooltip('调整顺序').last);
    await tap(t, find.text('设为封面'));
    expect(api.puts, 0);
    await tap(t, find.text('保存合照'));
    expect(api.puts, 1);
    expect(api.record['photos'][0]['id'], '8');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'a note-only draft prompts before leaving and cancels without commit',
    (t) async {
      final api = Records();
      await start(t, api);
      await tap(t, find.text('餐桌'));
      await tap(t, find.text('查看食记'));
      await tap(t, find.text('更正这顿饭'));
      await t.enterText(find.byType(TextField).first, '新的餐名');
      await t.pumpAndSettle();
      await back(t);
      await tap(t, find.text('放弃修改'));
      expect(find.text('食记详情'), findsOneWidget);
      expect(api.commits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('completed table to record to renamed recipe returns twice', (
    t,
  ) async {
    final api = Records();
    await start(t, api);
    await tap(t, find.text('餐桌'));
    await tap(t, find.text('查看食记'));
    await tap(t, find.text('炒蛋'));
    expect(find.textContaining('记录时为「炒蛋」'), findsOneWidget);
    await back(t);
    expect(find.text('食记详情'), findsOneWidget);
    await back(t);
    expect(find.text('查看食记'), findsOneWidget);
    expect(find.text('开饭啦'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'filter keeps complete meal and correction confirms archived links once',
    (t) async {
      final api = Records()..lose = true;
      await start(t, api);
      await tap(t, find.text('食记'));
      await tap(t, find.text('按菜品筛选'));
      await tap(t, find.text('洋葱炒鸡蛋'));
      expect(api.filter, '1');
      await tap(t, find.text('炒蛋 · 汤'));
      await tap(t, find.text('更正这顿饭'));
      await tap(t, find.byTooltip('移出汤'));
      await tap(t, find.text('预览更正'));
      expect(find.textContaining('想喝汤（已归档）'), findsOneWidget);
      expect(api.commits, 0);
      await tap(t, find.text('解除关联并保存'));
      expect(api.commits, 1);
      expect(find.text('实做 · 1 道'), findsOneWidget);
      await back(t);
      expect(find.text('炒蛋'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'photo draft cannot overwrite another member on a stale revision',
    (t) async {
      final api = Records()..conflict = true;
      api.record['photos'] = [
        {'id': '7'},
      ];
      await start(t, api);
      await tap(t, find.text('餐桌'));
      await tap(t, find.text('管理合照'));
      await tap(t, find.byTooltip('移除合照'));

      await tap(t, find.text('保存合照'));
      await tap(t, find.text('确认移除'));
      expect(api.puts, 1);
      expect(find.text('我的草稿'), findsOneWidget);
      await tap(t, find.text('保留我的草稿，重新核对'));
      api.conflict = false;
      await tap(t, find.text('保存合照'));
      await tap(t, find.text('确认移除'));
      expect(api.puts, 2);
      expect(find.text('查看食记'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
