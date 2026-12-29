import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/meals/meals.dart';
import 'package:table_for_two/features/wishes/wishes.dart';
import 'package:table_for_two/features/journal/records.dart';
import 'package:table_for_two/features/recipes/recipes.dart';

void main() {
  test('two mobile sessions share a real isolated FastAPI table', () async {
    final python = Platform.isWindows
        ? '.venv/Scripts/python.exe'
        : '.venv/bin/python';
    final server = await Process.start(
      File('../server/$python').absolute.path,
      ['tests/meal_fixture.py'],
      workingDirectory: '../server',
      environment: {'PYTHONPATH': '.', 'PYTHONUTF8': '1'},
    );
    server.stderr.transform(utf8.decoder).listen(stderr.write);
    addTearDown(() async {
      await server.stdin.close();
      expect(await server.exitCode, 0);
    });
    final config = jsonDecode(
      await server.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first,
    );
    final origin = 'http://127.0.0.1:${config["port"]}';
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final api = AccountApi(dio, const FlutterSecureStorage());
    final instance = await api.call(origin, 'instance', method: 'GET');
    MealApi member(String key) => MealApi(
      api,
      Session(origin, config[key], {
        'household': {'instance_key': instance['instance_key']},
      }),
    );
    final a = member('a'), b = member('b');
    final create = Creation({
      'kind': 'dinner',
      'items': [
        {'dish_id': '1', 'note': '少盐'},
        {'dish_id': '2'},
      ],
    }, {});
    api.verifyWrite = (_) async => false;
    await expectLater(
      a.create(create),
      throwsA(
        isA<AccountError>().having((e) => e.code, 'code', 'session_changed'),
      ),
    );
    expect((await b.list()).meals, isEmpty);
    api.verifyWrite = (session) async =>
        (await api.capabilities(session)).contains('meal_table');
    final first = await a.create(create);
    expect(first.rev, 1);
    final other = await b.get(first.id);
    expect(other.items.first.note, '少盐');
    final late = await b.create(Creation({'kind': 'late_night'}, {}));
    final result = await b.patch(other, {
      'edit': [
        {'item_id': other.items.last.id, 'is_skipped': true},
      ],
      'add': [
        {'dish_id': '3'},
      ],
    });
    expect(result.count, 2);
    expect((await a.create(create)).rev, 2);
    await expectLater(
      a.patch(first, {'note': 'stale'}),
      throwsA(
        isA<AccountError>().having((e) => e.code, 'code', 'revision_conflict'),
      ),
    );
    final fresh = await a.get(first.id);
    final restored = await a.patch(fresh, {
      'edit': [
        {'item_id': fresh.items[1].id, 'is_skipped': false},
      ],
    });
    expect(restored.count, 3);
    expect((await a.list()).meals.length, 2);
    await b.abandon(restored);
    await a.abandon(restored);
    expect((await b.list()).meals.single.id, late.id);
    expect((await a.get(late.id)).count, 0);
    final firstTable = MealTable(a, () async {});
    addTearDown(firstTable.dispose);
    final memberA = Wishes(
      Journal(firstTable, RecipeRepository(api, a.session)),
      (_) async {},
      (_) async {},
    );
    final wish = await memberA.create({'name': '鸡蛋'});
    await expectLater(
      memberA.convert(wish, '鸡蛋', false),
      throwsA(
        isA<AccountError>().having((e) => e.relatedIds, 'duplicate', ['1']),
      ),
    );
    final linked = await memberA.change(wish, {'dish_id': '1'});
    final next = await a.create(
      Creation({
        'kind': 'lunch',
        'items': [
          {'dish_id': '1'},
        ],
      }, {}),
    );
    final photo = await api.uploadImage(
      a.session,
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    final done = await a.complete(
      next,
      [
        {'dish_id': '3'},
        {'dish_id': '1', 'note': '少盐'},
      ],
      [photo],
    );
    expect(done.active, false);
    expect(done.photos, [photo]);
    final replay = await b.complete(next, [
      {'dish_id': '1'},
    ], []);
    expect(replay.rev, done.rev);
    expect(replay.names, ['青菜', '鸡蛋']);
    expect(replay.photos, [photo]);
    expect((await b.get(next.id)).items.last.note, '少盐');
    expect((await b.list(active: true)).meals.single.id, late.id);
    final table = MealTable(b, () async {});
    addTearDown(table.dispose);
    final journal = Journal(table, RecipeRepository(api, b.session));
    final card = (await journal.page(dish: '1')).items.single;
    expect(card.cover, photo);
    expect(card.dishes.length, 2);
    expect((await journal.detail(card.id)).photos, [photo]);
    final bare = await journal.save(done, {
      'rev': done.rev,
      'photo_ids': [],
    }, photos: true);
    expect((await journal.page()).items.single.cover, isNull);
    final data = <String, dynamic>{
      'rev': bare.rev,
      'meal_date': '2020-04-02',
      'actual_items': [
        {'dish_id': '3'},
      ],
    };
    final memberB = Wishes(journal, (_) async {}, (_) async {});
    final shared = (await memberB.page()).items.singleWhere(
      (w) => w.id == linked.id,
    );
    expect(shared.state, 'pending');
    expect(shared.dish?.id, '1');
    final stale = await journal.preview(bare, data);
    final fulfilled = await memberA.change(linked, {
      'state': 'fulfilled',
      'fulfilled_item_id': bare.items.last.id,
    });
    expect(fulfilled.meal, done.id);
    await expectLater(
      journal.save(bare, {
        ...data,
        'impact_token': stale['impact_token'],
        'confirmed': true,
      }, photos: false),
      throwsA(
        isA<AccountError>().having((e) => e.code, 'reason', 'impact_changed'),
      ),
    );
    final preview = await journal.preview(bare, data);
    expect(preview['requires_confirmation'], true);
    final corrected = await journal.save(bare, {
      ...data,
      'impact_token': preview['impact_token'],
      'confirmed': true,
    }, photos: false);
    expect((await journal.page(dish: '1')).items, isEmpty);
    expect(
      (await journal.page(
        start: '2020-04-02',
        end: '2020-04-02',
      )).items.single.id,
      done.id,
    );
    final replayed = await a.complete(next, [
      {'dish_id': '1'},
    ], []);
    expect(replayed.rev, corrected.rev);
    expect(replayed.names, ['青菜']);
    final unlinked = await memberB.get(wish.id);
    expect(unlinked.item, isNull);
    expect(unlinked.date, fulfilled.date);
    final restore = <String, dynamic>{
      'rev': corrected.rev,
      'actual_items': [
        {'dish_id': '1'},
        {'dish_id': '3'},
      ],
    };
    final impact = await journal.preview(corrected, restore);
    final restoredMeal = await journal.save(corrected, {
      ...restore,
      'impact_token': impact['impact_token'],
      'confirmed': false,
    }, photos: false);
    expect(restoredMeal.items.first.id, bare.items.last.id);
    expect((await memberA.get(wish.id)).item, isNull);
    final empty = await a.complete(late, [
      {'dish_id': '1'},
    ], []);
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final added = await api.uploadImage(b.session, bytes);
    await journal.save(empty, {
      'rev': empty.rev,
      'photo_ids': [added],
    }, photos: true);
    expect(
      (await journal.page(dish: '1')).items
          .firstWhere((c) => c.id == late.id)
          .cover,
      added,
    );
    expect((await a.get(late.id)).photos, [added]);
    expect(await journal.recipes.image(added, original: true), bytes);
  });
}
