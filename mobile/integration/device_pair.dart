// Debug-only entrypoint for server/tests/device_pair.py. The normal app never imports it.
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/meals/checklist.dart';
import 'package:table_for_two/features/meals/meals.dart';
import 'package:table_for_two/main.dart' as app;

const origin = 'http://127.0.0.1:18616';
const control = 'http://127.0.0.1:18617';
void check(bool value, String step) {
  if (!value) throw StateError(step);
}

Future<void> main() async {
  if (!kDebugMode || !const bool.fromEnvironment('PAIR_TEST')) return;
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('Table for Two · 双端验证中'))),
    ),
  );
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 60),
      followRedirects: false,
    ),
  );
  Future<String> signal(String step) async =>
      (await dio.get<String>('$control/$step')).data!;
  var stage = 'startup';
  try {
    final role = await signal('role');
    check(role == 'alice' || role == 'bob', 'role');
    final api = AccountApi(dio, const FlutterSecureStorage());
    final session = await api.authenticate(origin, 'sessions', {
      'username': role,
      'password': role == 'alice' ? 'password-for-tests' : 'another-password',
    });
    final meals = MealApi(api, session);
    Future<void> expectLost(Creation c) async {
      try {
        await meals.create(c);
      } on AccountError catch (e) {
        if (e.status == null) return;
        rethrow;
      }
      throw StateError('expected disconnect');
    }

    stage = 'pair';
    await signal('ready');
    if (role == 'alice') {
      final first = Creation({
        'kind': 'dinner',
        'items': [
          {'dish_id': '1'},
        ],
      }, {});
      stage = 'before';
      await signal('cut');
      await expectLost(first);
      await signal('restore');
      final dinner = await meals.create(first);
      final local = Checklist(dinner);
      stage = 'concurrent';
      await signal('dinner');
      await signal('soup');
      try {
        await meals.complete(dinner, local.actual, []);
        throw StateError('stale accepted');
      } on AccountError catch (e) {
        check(e.code == 'revision_conflict', 'conflict');
      }
      local.merge(await meals.get(dinner.id));
      check(
        local.needsReview &&
            local.rows.first.selected &&
            !local.rows.last.selected,
        'merge',
      );
      stage = 'after';
      final second = Creation({
        'kind': 'dinner',
        'items': [
          {'dish_id': '3'},
        ],
      }, {});
      await signal('lose');
      await expectLost(second);
      await signal('restore');
      final again = await meals.create(second);
      check(
        again.id != dinner.id && (await meals.list()).meals.length == 2,
        'replay',
      );
      await signal('verified');
    } else {
      await signal('dinner');
      final meal = (await meals.list()).meals.single;
      await meals.patch(meal, {
        'add': [
          {'dish_id': '2'},
        ],
      });
      await signal('soup');
      await signal('verified');
      check((await meals.list()).meals.length == 2, 'shared');
    }
    stage = 'restore';
    check(
      (await api.restore(origin, session.token)).nickname == session.nickname,
      'session',
    );
    await signal('pass');
    app.main();
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(child: Text('验证未通过 · $stage · ${e.runtimeType}')),
        ),
      ),
    );
    try {
      await signal('fail-$stage');
    } catch (_) {}
  } finally {
    dio.close(force: true);
  }
}
