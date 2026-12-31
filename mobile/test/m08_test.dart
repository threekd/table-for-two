import 'dart:io';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:table_for_two/features/account/read_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/menu/menu_index.dart';
import 'package:table_for_two/features/menu/menu_page.dart';
import 'package:table_for_two/features/menu/selection.dart';
import 'package:table_for_two/features/menu/favorites.dart';
import 'package:table_for_two/features/recipes/recipes.dart';

import 'menu_test.dart' show MenuApi, logged, example;

Json fixture(int count) => {
  'categories': [
    for (int i = 0; i < 4; i++) {'id': '$i', 'name': '想吃点$i'},
  ],
  'tags': [
    {'id': '1', 'name': '清淡'},
    {'id': '2', 'name': '面点'},
  ],
  'items': [
    for (int i = 0; i < count; i++)
      {
        ...example,
        'id': '$i',
        'name': i == 1
            ? '鸡蛋'
            : i == 3
            ? '洋葱炒鸡蛋'
            : '菜品$i',
        'category': {'id': '${i * 4 ~/ count}', 'name': '想吃点${i * 4 ~/ count}'},
        'tags': ifTags(i),
        'ingredients': ['鸡蛋'],
        'cover': null,
        'cutout': null,
      },
  ],
};
List<Json> ifTags(int i) => [
  if (i.isEven) {'id': '1', 'name': '清淡'},
];

class Local extends MenuApi {
  int count = 0;
  int size = 40;
  @override
  Future<Json> menuSnapshot(
    Session s, {
    bool all = false,
    bool force = false,
    void Function(Json)? stale,
  }) async {
    count++;
    return fixture(size);
  }
}

class ConditionalApi extends AccountApi {
  ConditionalApi(Dio dio) : super(dio, const FlutterSecureStorage());
  final memory = ReadCache('test', disk: false);
  @override
  ReadCache cacheFor(Session s) => memory;
}

void main() {
  test(
    'use a complete member snapshot on 304 and merge concurrent requests',
    () async {
      final dio = Dio();
      final api = ConditionalApi(dio);
      final menu = jsonDecode(
        File('../contracts/menu-snapshot.json').readAsStringSync(),
      ) as Json;
      var reads = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            reads++;
            if (reads > 1) {
              expect(o.headers['If-None-Match'], '"${menu['menu_version']}"');
            }
            h.resolve(
              Response(
                requestOptions: o,
                statusCode: reads == 1 ? 200 : 304,
                data: reads == 1 ? menu : null,
              ),
            );
          },
        ),
      );
      final data = await api.menuSnapshot(logged);
      expect(MenuIndex(data).dishes.length, 2);
      expect(await api.menuSnapshot(logged), data);
      expect(reads, 1);
      final next = await Future.wait([
        api.menuSnapshot(logged, force: true),
        api.menuSnapshot(logged, force: true),
      ]);
      expect(next, [data, data]);
      expect(reads, 2);
      await api.memory.updateFavorite('2', false);
      final updated = (await api.memory.peek('snapshot:1:menu'))!.value;
      expect(updated['menu_version'], isNull);
      expect(updated['favorite_count'], 0);
      dio.close();
    },
  );

  testWidgets(
    '300 dishes at 320dp, large type, offline selection and cross-group jump',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = Local()..size = 300;
      final draft = MenuDraft();
      final favorites = Favorites(
        RecipeRepository(
          api,
          Session(logged.origin, logged.token, logged.profile, {
            ...logged.features,
            'menu_snapshot',
          }),
        ),
        () async {},
      );
      await t.pumpWidget(
        MaterialApp(
          theme: RecipeStyle.theme(Appearance.journal),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Scaffold(
              body: MenuPage(
                favorites: favorites,
                onLibrary: () {},
                onRecipe: (_) {},
                draft: draft,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('想吃点3').first);
      await t.pumpAndSettle();
      expect(find.text('菜品225'), findsOneWidget);
      await t.tap(find.byTooltip('选择菜品225'));
      await t.pumpAndSettle();
      expect(draft.contains('225'), isTrue);
      await t.tap(find.text('想吃点0').first);
      await t.pumpAndSettle();
      expect(find.text('菜品0'), findsOneWidget);
      expect(api.count, 1);
    },
  );
  test('menu match and selection revalidation', () {
    final data = MenuIndex(fixture(1000));
    expect(data.match('鸡蛋', {}, null).take(3).map((d) => d.id), [
      '1',
      '3',
      '0',
    ]);
    expect(data.match('鸡蛋', {'1'}, null).length, 500);
    final draft = MenuDraft()..toggle(data.dishes.first);
    draft.picks.first.note = '少盐';
    draft.reconcile(data.dishes.skip(1).toList());
    expect(draft.blocked, isTrue);
    draft.reconcile(data.dishes);
    expect(draft.blocked, isFalse);
    expect(draft.picks.first.note, '少盐');
  });
  testWidgets('jump, filter and restore without network reads', (t) async {
    final api = Local();
    final favorites = Favorites(
      RecipeRepository(
        api,
        Session(logged.origin, logged.token, logged.profile, {
          ...logged.features,
          'menu_snapshot',
        }),
      ),
      () async {},
    );
    await t.pumpWidget(
      MaterialApp(
        theme: RecipeStyle.theme(Appearance.journal),
        home: Scaffold(
          body: MenuPage(
            favorites: favorites,
            onLibrary: () {},
            onRecipe: (_) {},
            draft: MenuDraft(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('想吃点3').first);
    await t.pumpAndSettle();
    expect(find.text('菜品30'), findsOneWidget);
    await t.tap(find.text('标签'));
    await t.pumpAndSettle();
    final tag = find.text('清淡');
    Swash wash(Finder label) =>
        t.widget<Swash>(find.ancestor(of: label, matching: find.byType(Swash)));
    final disabled = find.text('面点');
    expect(wash(disabled).color.a, greaterThan(0));
    expect(wash(disabled).color.a, lessThan(wash(tag).color.a));
    expect(
      t.widget<TextButton>(find.widgetWithText(TextButton, '面点')).onPressed,
      isNull,
    );
    expect(find.text('可选择多个标签'), findsNothing);
    expect(find.text('清淡 20'), findsNothing);
    expect(t.widget<Text>(tag).style!.fontFamily, 'MenuKai');
    expect(t.widget<Text>(tag).style!.fontSize, 18);
    Future<TestGesture> hold(Finder label) async {
      final gesture = await t.startGesture(t.getCenter(label));
      await t.pump(const Duration(milliseconds: 150));
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      return gesture;
    }

    final disabledColor = wash(disabled).color;
    final blocked = await hold(disabled);
    expect(wash(disabled).color, disabledColor);
    await blocked.up();
    await t.pumpAndSettle();
    final idle = wash(tag).color;
    final press = await hold(tag);
    expect(wash(tag).color, isNot(idle));
    final button = t.widget<TextButton>(find.widgetWithText(TextButton, '清淡'));
    expect(button.style!.splashFactory, NoSplash.splashFactory);
    expect(
      button.style!.overlayColor!.resolve({WidgetState.pressed}),
      Colors.transparent,
    );
    await press.up();
    await t.pumpAndSettle();
    expect(t.widget<Text>(tag).style!.fontWeight, FontWeight.w600);
    expect(wash(tag).color, RecipeStyle.journal.accent);
    await t.tap(find.text('查看 20 道菜'));
    await t.pumpAndSettle();
    expect(wash(tag).color, RecipeStyle.journal.accent);
    final cancel = await hold(tag);
    expect(wash(tag).color, isNot(RecipeStyle.journal.accent));
    await cancel.cancel();
    await t.pumpAndSettle();
    expect(wash(tag).color, RecipeStyle.journal.accent);
    await t.tap(find.text('清空筛选'));
    await t.pumpAndSettle();
    expect(find.text('菜品30'), findsOneWidget);
    expect(api.count, 1);
  });
}
