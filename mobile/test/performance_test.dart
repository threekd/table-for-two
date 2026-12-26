import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/read_cache.dart';
import 'package:table_for_two/features/meals/meals.dart';
import 'package:table_for_two/features/recipes/recipes.dart';

import 'meals_test.dart' show Plans, mount, tap, meal, egg;
import 'menu_test.dart' show example;

const user = Session('https://test.invalid', 'token', {}, {'meal_overview'});

class LocalApi extends Plans {
  final local = ReadCache('test', disk: false);
  bool offline = false;
  int calls = 0;
  final pendingDish = Completer<Json>();
  @override
  ReadCache cacheFor(Session s) => local;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    calls++;
    if (offline) throw const AccountError('offline');
    if (path == 'dishes/1') return pendingDish.future;
    if (path.startsWith('meals/overview')) {
      if (Uri.parse(path).queryParameters['revision'] == 'stamp') {
        return {'revision': 'stamp'};
      }
      final m = meal('1', 'dinner', items: [egg('少盐')]);
      return {
        'revision': 'stamp',
        'current': {
          'household_today': m['meal_date'],
          'items': [m],
        },
        'earlier': {'household_today': m['meal_date'], 'items': []},
        'details': {'1': m},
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
  test('favorite updates the cached menu and existing recipe without losing offline content', () async {
    final cache = ReadCache('member', disk: false);
    const menu = 'dishes?is_listed=true';
    cache.put(menu, {
      'items': [
        {'id': '1', 'is_favorite': false},
      ],
    }, 0);
    cache.put('dishes/1', {'name': '可乐鸡翅', 'is_favorite': false}, 0);
    await cache.updateFavorite('1', true);
    final list = await cache.peek(menu);
    expect(list!.value['items'][0]['is_favorite'], true);
    expect((await cache.peek('dishes/1'))!.value, {
      'name': '可乐鸡翅',
      'is_favorite': true,
    });
  });
  test('stale cache is presented before refresh', () async {
    final api = LocalApi();
    api.local.put('dishes/1', {'name': '旧菜名'}, 0);
    String? old;
    final result = api.browse(
      user,
      'dishes/1',
      Duration.zero,
      stale: (raw) => old = raw['name'],
    );
    await Future<void>.delayed(Duration.zero);
    expect(old, '旧菜名');
    api.pendingDish.complete(example);
    expect((await result)['name'], example['name']);
    expect((await api.local.peek('dishes/1'))!.value['name'], example['name']);
  });
  test('cache scopes isolate server, household, member and session', () {
    final keys = <String>{};
    for (var i = 0; i <= 4; i++) {
      final key = ReadCache.namespace(
        i == 1 ? 'other' : 'server',
        i == 2 ? 'other' : 'home',
        i == 3 ? 'other' : 'neo',
        i == 4 ? 'other' : 'token',
      );
      expect(key.contains('token'), false);
      keys.add(key);
    }
    expect(keys.length, 5);
  });
  test(
    'same reads share a flight; offline recipe and image use cache',
    () async {
      final api = LocalApi();
      final repo = RecipeRepository(api, user);
      final jobs = [repo.detail('1'), repo.detail('1')];
      await Future<void>.delayed(Duration.zero);
      expect(api.calls, 1);
      api.pendingDish.complete(example);
      await Future.wait(jobs);
      api.offline = true;
      expect((await repo.detail('1')).name, example['name']);
      expect(api.calls, 1);
      await expectLater(
        repo.detail('1', force: true),
        throwsA(isA<AccountError>()),
      );
      await api.local.image('img', () async => Uint8List.fromList([5]));
      expect(
        (await api.local.image(
          'img',
          () => throw StateError('network'),
        )).single,
        5,
      );
    },
  );
  test('clear prevents late reads from restoring stale cache', () async {
    final api = LocalApi();
    final job = RecipeRepository(api, user).detail('1');
    await Future<void>.delayed(Duration.zero);
    await api.local.invalidate('');
    api.pendingDish.complete(example);
    await job;
    expect(await api.local.peek('dishes/1'), isNull);
  });
  test('one meal read, unchanged revision and offline hydration', () async {
    final api = LocalApi();
    final t = MealTable(MealApi(api, user), () async {});
    await t.refresh();
    expect(t.current?.id, '1');
    expect(api.calls, 1);
    await t.refreshIfStale();
    expect(api.calls, 1);
    await t.refresh();
    expect(api.calls, 2);
    expect(t.cooking?.items.first.note, '少盐');
    api.offline = true;
    final cold = MealTable(MealApi(api, user), () async {});
    await cold.refresh();
    expect(cold.current?.id, '1');
    expect(cold.error, isNotNull);
    t.dispose();
    cold.dispose();
  });
  testWidgets('quick navigation reuses the table without a loading bar', (
    t,
  ) async {
    final api = Plans();
    await mount(t, api);
    await tap(t, find.text('餐桌'));
    final reads = api.reads;
    await tap(t, find.text('菜谱'));
    await tap(t, find.text('菜单'));
    await tap(t, find.text('餐桌'));
    expect(api.reads, reads);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
