import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';
import 'package:table_for_two/features/recipes/recipes.dart';
import 'package:table_for_two/features/menu/favorites.dart';
import 'package:table_for_two/features/menu/menu_page.dart';
import 'package:table_for_two/features/menu/selection.dart';

const logged = Session(
  'https://test.example',
  'token',
  {
    'household': {'name': '家'},
  },
  {'favorites', 'menu_filters'},
);
final example = jsonDecode(
  File('../contracts/dish-detail.json').readAsStringSync(),
) as Json;

class MenuApi extends AccountApi {
  MenuApi() : super(Dio(), const FlutterSecureStorage());
  bool liked = false, lost = false;
  int writes = 0, reads = 0;
  Uri? last;
  bool assigned = false;
  Json get dish => {
    ...example,
    'is_favorite': liked,
    if (assigned) 'category': {'id': '1', 'name': '荤菜'},
  };
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'categories') {
      return {
        'items': [
          {'id': '1', 'name': '荤菜'},
          {'id': '2', 'name': '素菜'},
        ],
      };
    }
    if (path == 'tags') {
      return {
        'items': [
          {'id': '2', 'name': '清淡'},
          {'id': '3', 'name': '快手'},
        ],
      };
    }
    if (path == 'dishes/1/favorite') {
      expect(method, 'PUT');
      expect(data!.length, 1);
      writes++;
      liked = data['is_favorite'];
      if (lost) throw const AccountError('timeout');
      return {'dish_id': '1', 'is_favorite': liked};
    }
    if (path == 'dishes/1') {
      reads++;
      return dish;
    }
    last = Uri.parse(path);
    final q = last!.queryParameters;
    return {
      'items': [
        if ((q['favorites_only'] != 'true' || liked) && q['category_id'] != '2')
          dish,
        if (q['category_id'] == '2' && q['favorites_only'] != 'true')
          {...dish, 'id': '2', 'name': '青菜'},
      ],
      'next_cursor': null,
    };
  }
}

void main() {
  testWidgets(
    'compact menu keeps search and ignores an older favorite response',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = MenuApi();
      final favorites = Favorites(RecipeRepository(api, logged), () async {});
      final first = favorites.beginRead();
      favorites.accept([
        Dish({...example, 'is_favorite': true}),
      ], favorites.beginRead());
      favorites.accept([Dish(example)], first);
      expect(favorites.value(Dish(example)), true);
      favorites.dispose();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: RecipeLibrary(
            api: api,
            session: logged,
            account: const Text('账号'),
            onExpired: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('搜索菜单'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '鸡蛋');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(api.last!.queryParameters['q'], '鸡蛋');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsOneWidget);
      expect(find.byTooltip('收藏洋葱炒鸡蛋'), findsNothing);
    },
  );

  testWidgets('old service keeps the library and sends no menu queries', (
    tester,
  ) async {
    final api = MenuApi();
    await tester.pumpWidget(
      MaterialApp(
        home: RecipeLibrary(
          api: api,
          session: Session(logged.origin, logged.token, logged.profile),
          account: const SizedBox(),
          onExpired: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.last.toString(), 'dishes');
    expect(find.text('我的菜谱'), findsOneWidget);
    expect(find.text('菜单'), findsNothing);
    await tester.tap(find.text('洋葱炒鸡蛋'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('收藏洋葱炒鸡蛋'), findsNothing);
  });

  testWidgets(
    'menu shares confirmed favorites with recipe and keeps the preview on return',
    (tester) async {
      final api = MenuApi()..lost = true;
      await tester.pumpWidget(
        MaterialApp(
          home: RecipeLibrary(
            api: api,
            session: logged,
            account: const Text('账号'),
            onExpired: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('今天想吃什么？'), findsOneWidget);
      expect(find.byTooltip('选择洋葱炒鸡蛋'), findsNothing);
      await tap(find.text('洋葱炒鸡蛋'));
      await tap(find.byTooltip('收藏洋葱炒鸡蛋'));
      expect(api.writes, 1);
      expect(api.reads, 1);
      expect(find.text('查看菜谱'), findsOneWidget);
      await tap(find.text('查看菜谱'));
      expect(find.text('菜单'), findsNothing);
      await tap(find.byTooltip('取消收藏洋葱炒鸡蛋'));
      expect(api.liked, false);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('查看菜谱'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.text('菜谱'));
      expect(find.text('我的菜谱'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('今天想吃什么？'), findsOneWidget);
    },
  );

  testWidgets(
    'filters, category and appearance preserve a private draft and notes',
    (tester) async {
      final api = MenuApi();
      final fav = Favorites(RecipeRepository(api, logged), () async {});
      final draft = MenuDraft();
      Future<void> mount(Appearance theme) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: RecipeStyle.theme(theme),
            home: Scaffold(
              body: MenuPage(
                favorites: fav,
                onLibrary: () {},
                onRecipe: (_) {},
                draft: draft,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      api.assigned = true;
      await mount(Appearance.journal);
      expect(find.text('未分类'), findsNothing);
      api.assigned = false;
      await tester.pumpWidget(const SizedBox());
      await mount(Appearance.journal);
      expect(find.text('未分类'), findsOneWidget);
      expect(api.last!.queryParameters['is_listed'], 'true');
      await tap(find.text('荤菜'));
      await tap(find.byTooltip('选择洋葱炒鸡蛋'));
      await tap(find.text('洋葱炒鸡蛋'));
      await tap(find.byTooltip('收藏洋葱炒鸡蛋'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.text('素菜'));
      await tap(find.byTooltip('选择青菜'));
      await tap(find.text('已选 2 道菜'));
      await tester.enterText(find.byType(TextFormField).first, '少盐');
      await tap(find.byTooltip('收起清单'));
      await tap(find.text('荤菜'));
      await tap(find.text('标签'));
      await tap(find.text('快手'));
      await tap(find.text('清淡'));
      await tap(find.text('查看结果'));
      expect(api.last!.queryParametersAll['tag_ids'], ['2', '3']);
      await tap(find.text('只看收藏'));
      await tap(find.text('洋葱炒鸡蛋'));
      await tap(find.byTooltip('取消收藏洋葱炒鸡蛋'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('洋葱炒鸡蛋'), findsNothing);
      expect(draft.note('1'), '少盐');
      await mount(Appearance.minimal);
      await tap(find.text('只看收藏'));
      expect(api.last!.queryParameters['category_id'], '1');
      expect(find.byTooltip('移除洋葱炒鸡蛋'), findsOneWidget);
      await tap(find.text('已选 2 道菜'));
      expect(find.text('少盐'), findsOneWidget);
      await tap(find.byTooltip('移除洋葱炒鸡蛋').last);
      expect(draft.length, 1);
      await tap(find.text('撤销'));
      expect(draft.note('1'), '少盐');
      expect(draft.picks.first.dish.id, '1');
      await tap(find.text('清空'));
      await tap(find.text('保留'));
      expect(draft.length, 2);
      await tap(find.text('清空'));
      await tap(find.text('确认清空'));
      expect(draft.length, 0);
      expect(api.writes, 2);
    },
  );
}
