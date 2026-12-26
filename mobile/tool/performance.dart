// Isolated, deterministic Android navigation benchmark. No server or family data.
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kReleaseMode, debugPrint;
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';

import 'package:table_for_two/features/account/read_cache.dart';
import 'package:table_for_two/features/recipes/recipes.dart';

import 'visual_lab.dart';

class TimedApi extends LabApi {
  int reads = 0;
  bool offline = false;
  final cache = ReadCache("profile");
  @override
  ReadCache cacheFor(Session s) => cache;
  Future<void> latency() async {
    reads++;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (offline) throw const AccountError('offline');
    await latency();
    final uri = Uri.parse(path);
    if (uri.path.startsWith('dishes/')) {
      final rows = await super.call(origin, 'dishes', method: 'GET');
      return (rows['items'] as List).firstWhere(
        (d) => d['id'] == uri.pathSegments.last,
      );
    }
    if (uri.path == 'meals/overview') {
      return {
        'revision': 'snap',
        'current': await super.call(origin, 'meals', method: 'GET'),
        'earlier': await super.call(
          origin,
          'meals?before_date=today',
          method: 'GET',
        ),
        'details': {'0': meal(0)},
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

Future<void> main() async {
  if (kReleaseMode) throw StateError('Profile only');
  final api = TimedApi();
  runApp(
    MaterialApp(
      theme: RecipeStyle.theme(Appearance.journal),
      home: RecipeLibrary(
        api: api,
        session: Session(
          labSession.origin,
          labSession.token,
          labSession.profile,
          {...labSession.features, 'meal_overview'},
        ),
        account: const SizedBox(),
        onExpired: () async {},
        onVerify: () async {
          await api.latency();
          return true;
        },
      ),
    ),
  );
  final binding = WidgetsBinding.instance;
  await Future<void>.delayed(const Duration(seconds: 5));
  final view = binding.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  int id = 0;
  for (final round in [1, 2]) {
    final start = api.reads;
    for (final tab in [1, 2, 3, 0]) {
      final pos = Offset(
        size.width * (tab + .5) / 4,
        size.height - view.padding.bottom / view.devicePixelRatio - 30,
      );
      final before = api.reads;
      final clock = Stopwatch()..start();
      binding.handlePointerEvent(
        PointerDownEvent(position: pos, pointer: ++id),
      );
      binding.handlePointerEvent(PointerUpEvent(position: pos, pointer: id));
      await binding.endOfFrame;
      final ms = clock.elapsedMilliseconds;
      await Future<void>.delayed(const Duration(milliseconds: 1050));
      var index = -1;
      void walk(Element e) {
        final w = e.widget;
        if (w is IndexedStack && w.children.length == 4) index = w.index ?? -1;
        e.visitChildren(walk);
      }

      walk(binding.rootElement!);
      debugPrint(
        'P01 round=$round tab=$tab index=$index frame=$ms reads=${api.reads - before}',
      );
    }
    debugPrint('P01 round=$round requests=${api.reads - start}');
  }
  final photo = Uint8List(3 * 1024 * 1024 + 1)..last = 73;
  await api.cache.image('media/large', () async => photo);
  await (await api.cache.db).rawQuery('SELECT count(*) FROM entries');
  final cold = TimedApi()..offline = true;
  final image = await cold.cache.image(
    'media/large',
    () => throw StateError('image miss'),
  );
  debugPrint('P01 offline image=${image.length} marker=${image.last}');
  final repo = RecipeRepository(cold, labSession);
  final dishes = await repo.list();
  final first = await repo.detail(dishes.dishes.first.id);
  debugPrint(
    'P01 sqlite offline menu=${dishes.dishes.length} first=${first.id} reads=${cold.reads}',
  );
}
