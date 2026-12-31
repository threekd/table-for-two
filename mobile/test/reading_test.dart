import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/dish_picture.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/menu/favorites.dart';
import 'package:table_for_two/features/recipes/appearance.dart';
import 'package:table_for_two/features/recipes/library.dart';
import 'package:table_for_two/features/recipes/recipes.dart';
import 'package:table_for_two/features/recipes/recipe_view.dart';

final example = jsonDecode(
  File('../contracts/dish-detail.json').readAsStringSync(),
) as Json;
const session = Session('https://test.example', 'testing', {
  'household': {'name': '测试餐桌'},
});

class Prefs extends LocalAppearance {
  ReadingOptions saved = defaults;
  @override
  Future<ReadingOptions> read() async => saved;
  @override
  Future<void> write(ReadingOptions value) async {
    saved = value;
  }
}

class Recipes extends AccountApi {
  Recipes() : super(Dio(), const FlutterSecureStorage());
  bool fail = true;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path.startsWith('dishes/')) {
      if (fail) {
        fail = false;
        throw const AccountError('failed');
      }
      return example;
    }
    return {
      'items': [example],
      'next_cursor': null,
    };
  }
}

void main() {
  test(
    'send query and cursor as URI parameters, authorize only local thumbnails',
    () async {
      final api = AccountApi(Dio(), const FlutterSecureStorage());
      final repo = RecipeRepository(api, session);
      api.client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            expect(r.uri.origin, session.origin);
            expect(r.headers['Authorization'], 'Bearer testing');
            expect(r.followRedirects, isFalse);
            if (r.uri.path.endsWith('/content')) {
              expect(r.uri.path, '/api/v1/media/9/content');
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: 200,
                  data: Uint8List.fromList([1, 2]),
                  headers: Headers.fromMap({
                    'content-type': ['image/webp'],
                  }),
                ),
              );
            } else {
              expect(r.uri.path, '/api/v1/dishes');
              expect(r.uri.queryParameters, {
                'q': '鸡蛋 + 盐&醋',
                'cursor': 'x.菜/?#',
              });
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: 200,
                  data: {'items': [], 'next_cursor': null},
                ),
              );
            }
          },
        ),
      );
      await repo.list(search: '鸡蛋 + 盐&醋', cursor: 'x.菜/?#');
      expect(await repo.thumbnail('9'), [1, 2]);
      await expectLater(
        repo.thumbnail('//other.example'),
        throwsA(isA<AccountError>()),
      );
    },
  );
  testWidgets(
    'preserve reading position, checkboxes and folds across themes, retry and reopen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = Prefs();
      final api = Recipes();
      final app = MaterialApp(
        home: RecipeLibrary(
          api: api,
          session: session,
          account: const SizedBox(),
          preferences: prefs,
          onExpired: () async {},
        ),
      );
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('洋葱炒鸡蛋'));
      await tap(find.textContaining('重试'));
      expect(find.byType(FavoriteButton), findsNothing);
      expect(find.byTooltip('阅读设置'), findsOneWidget);
      expect(find.text('Aa'), findsOneWidget);
      expect(find.text('主料'), findsOneWidget);
      expect(find.text('调料'), findsOneWidget);
      expect(find.text('能够均匀覆盖锅底'), findsOneWidget);
      expect(find.text('15+15ml'), findsOneWidget);
      expect(find.text('2 个（约 500g）'), findsOneWidget);
      await tap(find.text('食材清单'));
      await tap(find.byType(Checkbox).first);
      await tap(find.text('准备工作'));
      expect(find.byType(Checkbox), findsNothing);
      final list = find.byType(SingleChildScrollView).first;
      await tester.drag(list, const Offset(0, -325));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.text('调味')).dy;
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('洋葱炒鸡蛋')),
        findsOneWidget,
      );
      expect(before, inInclusiveRange(0, 720));
      await tap(find.byTooltip('阅读设置'));
      await tap(find.text('现代极简'));
      await tap(find.byTooltip('关闭'));
      expect(tester.getTopLeft(find.text('调味')).dy, closeTo(before, 6));
      await tap(find.byTooltip('阅读设置'));
      await tap(find.text('特大'));
      await tap(find.byTooltip('关闭'));
      expect(prefs.saved, (theme: Appearance.minimal, size: PrintSize.extra));
      await tester.drag(list, const Offset(0, 950));
      await tester.pumpAndSettle();
      await tap(find.text('准备工作'));
      expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, true);
      expect(find.text('调料'), findsNothing);
      await tap(find.byType(BackButton));
      await tap(find.text('洋葱炒鸡蛋'));
      expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, true);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('sticker failure falls back to cover; minimal prefers cover', (
    tester,
  ) async {
    final requests = <String>[];
    Future<Uint8List> load(String id) async {
      requests.add(id);
      throw const AccountError('unavailable');
    }

    Widget app(Appearance theme) => MaterialApp(
      theme: RecipeStyle.theme(theme),
      themeAnimationDuration: Duration.zero,
      home: Scaffold(
        body: DishPicture(cover: '1', cutout: '2', fetch: load),
      ),
    );
    await tester.pumpWidget(app(Appearance.journal));
    await tester.pumpAndSettle();
    expect(requests, ['2', '1']);
    expect(find.byTooltip('重新加载图片'), findsOneWidget);
    await tester.pumpWidget(app(Appearance.minimal));
    await tester.pumpAndSettle();
    expect(requests, ['2', '1', '1', '2']);
  });

  testWidgets(
    'narrow large type keeps long content and independent portions readable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final copy = jsonDecode(jsonEncode(example)) as Json;
      copy['name'] = '家常版洋葱炒鸡蛋和长标题的做法';
      final content = copy['recipe']['content'];
      content['ingredient_groups'][0]['items'][0]['raw'] = '非常长的食材用量说明' * 6;
      content['steps'] = [for (int i = 0; i < 10; i++) ...content['steps']];
      final dish = Dish(copy);
      await tester.pumpWidget(
        MaterialApp(
          theme: RecipeStyle.theme(Appearance.minimal),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Scaffold(body: RecipeView(dish: dish)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('非常长的食材'), findsOneWidget);
      await tester.tap(find.text('食材清单'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('调味').first,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('生抽 15ml'), findsNWidgets(10));
      expect(find.text('生抽 15ml', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
