import 'package:flutter_test/flutter_test.dart';
import 'package:table_for_two/design/dish_picture.dart';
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
  Uri? historyRequest;
  final Json rankedDish = {'id': '1', 'name': '炒蛋'};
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
      historyRequest = uri;
      filter = uri.queryParameters['dish_id'];
      return {
        'items': [
          {...record, 'meal_id': '1', 'dishes': record['items']},
        ],
      };
    }
    if (path.startsWith('journal/stats')) {
      return {
        'ranking': [rankedDish],
        'days': {},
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
          if (api is RatingRecords) 'item_ratings',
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

class ExtendedRecords extends Records {
  final notes = <Json>[];
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path.startsWith('journal/stats')) {
      return {
        'total': 1,
        'wishes': 2,
        'first': '2026-01-01',
        'days': {'2026-01-01': 1},
        'ranking': [
          {
            'id': '1',
            'name': '炒蛋',
            'count': 1,
            'cover_id': '41',
            'cutout_id': '42',
          },
        ],
      };
    }
    if (path == 'journal/1/writing') {
      expect(data!['rev'], record['rev']);
      expect(method, 'PUT');
      notes.add({...data, 'author': '我', 'mine': true});
      record['rev']++;
    }
    if (path == 'journal/1' || path == 'journal/1/writing') {
      return {
        'meal': record,
        'writing': notes,
        'pictures': <String, dynamic>{},
      };
    }
    final result = await super.call(
      origin,
      path,
      method: method,
      data: data,
      session: session,
    );
    if (Uri.parse(path).path == 'journal') result['total'] = 1;
    return result;
  }
}

class RatingRecords extends ExtendedRecords {
  int saves = 0;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path.endsWith('/rating')) {
      saves++;
      expect(method, 'PUT');
      final item = path.split('/')[3];
      notes.removeWhere((r) => r['item_id'] == item && r['mine'] == true);
      if (data!['after'] != null) {
        notes.add({
          'item_id': item,
          'topic': 'rating',
          'author': '我',
          'mine': true,
          ...data['after'] as Json,
        });
      }
      record['rev']++;
      if (lose) throw const AccountError('回执丢失');
      return super.call(origin, 'journal/1');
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
  testWidgets(
    'timeline counts regular dishes only and puts rice below the rating',
    (t) async {
      final api = ExtendedRecords();
      api.record['items'][0]['writing'] = [
        {
          'topic': 'rating',
          'stars': 4,
          'body': '',
          'item_id': '1',
          'author': '家人',
        },
      ];
      api.record['items'][1] = {
        ...api.soup,
        'is_simple': true,
        'name': '米饭',
        'note': '两小碗',
        'cutout': {'id': '42'},
      };
      await start(t, api);
      await tap(t, find.text('食记'));
      expect(find.text('1 道'), findsOneWidget);
      expect(find.text('两小碗'), findsNothing);
      expect(find.text('其他'), findsNothing);
      expect(
        t.getTopLeft(find.text('米饭')).dy,
        greaterThan(t.getBottomLeft(find.text('★★★★☆')).dy),
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is DishPicture && w.cutout == '42' && w.width == 32,
        ),
        findsOneWidget,
      );
      await tap(t, find.text('米饭'));
      expect(find.text('食记详情'), findsOneWidget);
    },
  );

  testWidgets(
    'simple-only timeline wraps on a small screen without a dish count',
    (t) async {
      final api = ExtendedRecords();
      api.record['items'][0] = {...egg('一杯'), 'name': '牛奶', 'is_simple': true};
      api.record['items'][1] = {
        ...api.soup,
        'name': '自制全麦紫薯红枣燕麦核桃馒头',
        'is_simple': true,
      };
      await start(t, api);
      t.view.physicalSize = const Size(320, 720);
      await tap(t, find.text('食记'));
      expect(find.textContaining(RegExp(r'\d+ (道|项)')), findsNothing);
      expect(find.text('一杯'), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is DishPicture && w.width == 42),
        findsNWidgets(2),
      );
      expect(
        t.getTopLeft(find.textContaining('紫薯')).dy,
        greaterThan(t.getBottomLeft(find.text('牛奶')).dy),
      );
    },
  );

  testWidgets('mixed meal offers ratings only for ordinary dishes', (t) async {
    final api = RatingRecords();
    api.record['items'][1] = {
      ...api.soup,
      'name': '米饭',
      'note': '两小碗',
      'is_simple': true,
    };
    api.notes.add({
      'mine': false,
      'author': '家人',
      'item_id': '2',
      'topic': 'rating',
      'stars': 3,
      'body': '有些硬',
    });
    await start(t, api);
    t.view.physicalSize = const Size(320, 670);
    await tap(t, find.text('餐桌'));
    expect(find.byTooltip('炒蛋4 星'), findsOneWidget);
    expect(find.byTooltip('米饭4 星'), findsNothing);
    expect(find.text('其他'), findsOneWidget);
    expect(find.text('有些硬'), findsNothing);
    await tap(t, find.text('米饭'));
    expect(find.text('有些硬'), findsNothing);
    expect(find.text('写烹饪心得'), findsNothing);
    expect(find.text('写评价'), findsNothing);
    expect(find.text('味道怎么样？'), findsNothing);
    expect(find.text('添加成品照'), findsOneWidget);
    await back(t);
    await tap(t, find.text('食记详情 ›'));
    expect(find.text('其他'), findsOneWidget);
    await tap(t, find.text('米饭'));
    expect(find.text('编辑评价'), findsNothing);
    expect(find.text('写评价'), findsNothing);
  });

  testWidgets(
    'simple breakfast keeps existing lessons without prompting for more',
    (t) async {
      final api = RatingRecords();
      for (final i in api.record['items']) {
        i['is_simple'] = true;
        api.notes.add({
          'mine': i['id'] == '1',
          'author': '家人',
          'item_id': i['id'],
          'topic': 'lesson',
          'body': '提前泡好',
        });
      }
      await start(t, api);
      await tap(t, find.text('餐桌'));
      expect(find.text('其他'), findsNothing);
      expect(find.text('评价'), findsNothing);
      final arrows = find.byIcon(Icons.chevron_right);
      expect(arrows, findsNWidgets(2));
      expect(t.getCenter(arrows.first).dx, t.getCenter(arrows.last).dx);
      await tap(t, find.text('汤'));
      expect(find.text('提前泡好'), findsOneWidget);
      expect(find.text('写烹饪心得'), findsNothing);
      await back(t);
      await tap(t, find.text('炒蛋'));
      expect(find.text('编辑烹饪心得'), findsOneWidget);
    },
  );

  testWidgets(
    'compact table keeps partner rating read only and protects inline draft',
    (t) async {
      final api = RatingRecords();
      api.notes.add({
        'mine': false,
        'author': '家人',
        'item_id': '1',
        'topic': 'rating',
        'stars': 3,
        'body': '再辣点',
      });
      await start(t, api);
      t.view.physicalSize = const Size(320, 670);
      await tap(t, find.text('餐桌'));
      expect(find.text('再辣点'), findsOneWidget);
      await tap(t, find.text('评价').first);
      await t.enterText(find.byType(TextField).last, '好吃');
      await tap(t, find.text('评价').last);
      await tap(t, find.text('继续编辑'));
      await tap(t, find.byTooltip('炒蛋4 星'));
      await tap(t, find.text('完成'));
      expect(api.notes.first['stars'], 3);
      expect(api.notes.last['stars'], 4);
      expect(api.notes.last['body'], '好吃');
      await tap(t, find.text('好吃'));
      await tap(t, find.byTooltip('清除我的评价'));
      await tap(t, find.text('清除'));
      expect(api.notes.single['body'], '再辣点');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'served table edits inline, keeps text and reconciles lost acknowledgement',
    (t) async {
      final api = RatingRecords();
      await start(t, api);
      await tap(t, find.text('餐桌'));
      expect(find.text('已完成 ✓'), findsOneWidget);
      await t.tap(find.byTooltip('炒蛋3 星'));
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.byTooltip('炒蛋4 星'));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(api.saves, 1);
      await tap(t, find.text('评价'));
      expect(find.byType(BottomSheet), findsNothing);
      await t.enterText(find.byType(TextField).last, '刚刚好');
      await t.pumpAndSettle();
      api.lose = true;
      await tap(t, find.text('完成'));
      expect(find.text('刚刚好'), findsOneWidget);
      expect(api.notes.single['stars'], 4);
      await tap(t, find.byTooltip('炒蛋5 星'));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(api.notes.single['body'], '刚刚好');
      expect(api.notes.single['stars'], 5);
      await tap(t, find.text('刚刚好'));
      await t.enterText(find.byType(TextField).last, '不保存');
      await tap(t, find.text('取消'));
      await tap(t, find.text('放弃修改'));
      expect(find.text('刚刚好'), findsOneWidget);
    },
  );

  testWidgets('keyword, range, clear and cancel keep previous state', (
    t,
  ) async {
    final api = ExtendedRecords();
    await start(t, api);
    await tap(t, find.text('餐桌'));
    await tap(t, find.text('食记'));
    await tap(t, find.byTooltip('筛选食记'));
    await t.enterText(find.byType(TextField).first, ' 辣椒 ');
    await t.pumpAndSettle();
    await tap(t, find.textContaining('自定义日期范围'));
    await tap(t, find.text('1').last);
    await tap(t, find.text('确定'));
    await tap(t, find.text('晚餐').last);
    await tap(t, find.text('有照片').last);
    await tap(t, find.text('查看食记').last);
    expect(api.historyRequest!.queryParameters, containsPair('q', '辣椒'));
    expect(
      api.historyRequest!.queryParameters,
      containsPair('content', 'photos'),
    );
    expect(
      api.historyRequest!.queryParameters,
      containsPair('kinds', 'dinner'),
    );
    expect(
      api.historyRequest!.queryParameters,
      containsPair('from', '2026-01-01'),
    );
    await tap(t, find.byTooltip('筛选食记'));
    await tap(t, find.text('重置'));
    await back(t);
    expect(find.text('辣椒'), findsOneWidget);
    await tap(t, find.text('清空筛选'));
    expect(api.historyRequest!.queryParameters.containsKey('q'), isFalse);
    expect(find.text('食记日历'), findsNothing);
    expect(find.byTooltip('补记'), findsOneWidget);
  });
  testWidgets('compact journal, calendar month jump and prefilled backfill', (
    t,
  ) async {
    final api = ExtendedRecords();
    await start(t, api);
    await tap(t, find.text('餐桌'));
    t.view.physicalSize = const Size(320, 610);
    t.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await tap(t, find.text('食记'));
    expect(find.byTooltip('餐桌足迹'), findsNothing);
    await tap(t, find.textContaining('我们一起吃过'));
    await tap(t, find.byTooltip('食记日历'));
    await tap(t, find.textContaining('2026年1月').last);
    await tap(t, find.byIcon(Icons.chevron_left).last);
    await tap(t, find.text('12月'));
    await tap(t, find.text('18'));
    await tap(t, find.textContaining('补记这一天'));
    expect(find.text('2025-12-18'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('menu opens dish history and returns to the same selection', (
    t,
  ) async {
    final api = Records();
    await start(t, api);
    await tap(t, find.byTooltip('选择洋葱炒鸡蛋'));
    await tap(t, find.text('洋葱炒鸡蛋'));
    expect(find.text('查看菜谱'), findsNothing);
    await tap(t, find.text('查看本菜食记'));
    expect(api.filter, '1');
    expect(find.text('历次制作记录'), findsOneWidget);
    expect(find.textContaining('一起吃过 1 次'), findsOneWidget);
    await tap(t, find.textContaining('2026-01-01 · 晚餐'));
    expect(find.text('食记详情'), findsOneWidget);
    await back(t);
    await back(t);
    expect(find.text('查看本菜食记'), findsOneWidget);
    await back(t);
    expect(find.text('已选 1 道菜'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('timeline keeps both authors and star-only ratings', (t) async {
    final api = ExtendedRecords();
    api.record['items'][0] = {
      ...api.record['items'][0] as Json,
      'writing': [
        {
          'topic': 'rating',
          'author': '小林',
          'stars': 5,
          'body': '下次还想吃',
          'item_id': '1',
        },
        {
          'topic': 'rating',
          'author': '小周',
          'stars': 4,
          'body': '',
          'item_id': '1',
        },
      ],
    };
    await start(t, api);
    await tap(t, find.text('食记'));
    expect(find.text('炒蛋'), findsOneWidget);
    expect(find.text('小林'), findsOneWidget);
    expect(find.text('小周'), findsOneWidget);
    expect(find.text('★★★★☆'), findsOneWidget);
    expect(find.text('下次还想吃', findRichText: true), findsOneWidget);
  });
  testWidgets('two star-only reviews share one line and keep dish navigation', (
    t,
  ) async {
    final api = ExtendedRecords();
    api.record['items'][0] = {
      ...api.record['items'][0] as Json,
      'writing': [
        for (final stars in [4, 5])
          {
            'topic': 'rating',
            'stars': stars,
            'body': '',
            'item_id': '1',
            'author': '成员$stars',
          },
      ],
    };
    await start(t, api);
    await tap(t, find.text('食记'));
    final first = find.text('★★★★☆');
    final second = find.text('★★★★★');
    expect(t.getTopLeft(first).dy, t.getTopLeft(second).dy);
    expect(t.getTopLeft(first).dx, lessThan(t.getTopLeft(second).dx));
    expect(find.text('成员4'), findsNothing);
    await tap(t, first);
    expect(find.text('味道怎么样？'), findsOneWidget);
  });
  testWidgets('daily diary, dish review, lesson and history', (t) async {
    final api = ExtendedRecords();
    await start(t, api);
    await tap(t, find.text('食记'));
    expect(find.text('汤'), findsOneWidget);
    await tap(t, find.text('炒蛋'));
    await tap(t, find.text('写日记'));
    await t.enterText(find.byType(TextField).first, '周末一起开饭');
    await tap(t, find.text('保存日记'));
    expect(api.notes.single['topic'], 'diary');
    await tap(t, find.text('炒蛋'));
    await tap(t, find.text('写评价'));
    await tap(t, find.byTooltip('4 星'));
    await tap(t, find.text('保存评价'));
    expect(api.notes.last['stars'], 4);
    await tap(t, find.text('写烹饪心得'));
    await t.enterText(find.byType(TextField).first, '提前关火');
    await tap(t, find.text('保存烹饪心得'));
    expect(api.notes.last['item_id'], '1');
    await tap(t, find.textContaining('查看历次'));
    expect(find.textContaining('一起吃过 1 次'), findsOneWidget);
    await back(t);
    await back(t);
    expect(find.text('我们的日记'), findsOneWidget);
  });
  testWidgets('calendar, footprints and return to timeline', (t) async {
    final api = ExtendedRecords();
    api.record['items'][0]['cover'] = {'id': '41'};
    api.record['items'][0]['cutout'] = {'id': '42'};
    Finder art(double width) => find.byWidgetPredicate(
      (w) =>
          w is DishPicture &&
          w.width == width &&
          w.cover == '41' &&
          w.cutout == '42',
    );
    await start(t, api);
    await tap(t, find.text('食记'));
    expect(find.byTooltip('餐桌足迹'), findsNothing);
    await tap(t, find.textContaining('我们一起吃过'));
    await tap(t, find.byTooltip('食记日历'));
    await tap(t, find.text('回到今天'));
    await back(t);
    await tap(t, find.textContaining('我们一起吃过'));
    await tap(t, find.text('本月'));
    expect(art(48), findsOneWidget);
    await tap(t, find.text('1. 炒蛋'));
    expect(art(66), findsOneWidget);
    await tap(t, find.textContaining('2026-01-01 · 晚餐'));
    expect(find.text('食记详情'), findsOneWidget);
    await back(t);
    await back(t);
    await back(t);
    expect(find.byTooltip('补记'), findsOneWidget);
    await tap(t, find.byTooltip('补记'));
    expect(find.text('保存这顿饭'), findsOneWidget);
  });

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
      await tap(t, find.text('餐次名称与整餐备注'));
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
    expect(find.text('确认开饭'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('journal picker uses current art after selection and reopening', (
    t,
  ) async {
    final api = Records();
    api.rankedDish.addAll({'cover_id': '41', 'cutout_id': '42'});
    await start(t, api);
    await tap(t, find.text('食记'));
    await tap(t, find.byTooltip('筛选食记'));
    await tap(t, find.text('选择菜品'));
    DishPicture picture() => t.widget<DishPicture>(
      find.byWidgetPredicate((w) => w is DishPicture && w.width == 52),
    );
    expect(picture().cover, '41');
    expect(picture().cutout, '42');
    await tap(t, find.text('炒蛋').last);
    expect(picture().cutout, '42');
    await tap(t, find.text('确定（1）'));
    api.rankedDish['cutout_id'] = '43';
    await tap(t, find.text('添加菜品'));
    expect(picture().cutout, '43');
    expect(find.text('确定（1）'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'filter keeps complete meal and correction confirms archived links once',
    (t) async {
      final api = Records()..lose = true;
      await start(t, api);
      await tap(t, find.text('食记'));
      await tap(t, find.byTooltip('筛选食记'));
      await tap(t, find.text('选择菜品'));
      await tap(t, find.text('炒蛋').last);
      await tap(t, find.text('确定（1）'));
      await tap(t, find.text('查看食记'));
      expect(api.filter, '1');
      expect(find.text('汤'), findsOneWidget);
      await tap(t, find.text('汤'));
      await tap(t, find.text('更正这顿饭'));
      await tap(t, find.byTooltip('移出汤'));
      await tap(t, find.text('预览更正'));
      expect(find.textContaining('想喝汤（已归档）'), findsOneWidget);
      expect(api.commits, 0);
      await tap(t, find.text('解除关联并保存'));
      expect(api.commits, 1);
      expect(find.text('实做 · 1 道'), findsOneWidget);
      await back(t);
      expect(find.text('炒蛋'), findsWidgets);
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
