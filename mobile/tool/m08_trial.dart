// Profile-only USB trial against the local, seeded TestClient household.
import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';

Future<void> main() async {
  if (!kProfileMode) throw StateError('Profile only');
  WidgetsFlutterBinding.ensureInitialized();
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 6),
    ),
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (req, handler) {
        final uri = req.uri;
        if (uri.host != 'demo.invalid') throw StateError('Unexpected host');
        req.path = 'http://127.0.0.1:18108${uri.path}';
        req.followRedirects = false;
        handler.next(req);
      },
    ),
  );
  final api = AccountApi(dio, const FlutterSecureStorage());
  final session = await api.authenticate('https://demo.invalid', 'sessions', {
    'username': 'bob',
    'password': 'another-password',
  });
  int frames = 0, slow = 0, streak = 0, worst = 0;
  final taps = <int>[];

  final budget =
      1000000 /
      WidgetsBinding
          .instance
          .platformDispatcher
          .views
          .first
          .display
          .refreshRate;
  WidgetsBinding.instance.addTimingsCallback((batch) {
    for (final f in batch) {
      frames++;
      final start = f.timestampInMicroseconds(FramePhase.buildStart);
      while (taps.isNotEmpty && taps.first <= start) {
        final delay =
            f.timestampInMicroseconds(FramePhase.rasterFinish) -
            taps.removeAt(0);
        debugPrint('USB tapToRasterUs=$delay');
      }
      if (f.buildDuration.inMicroseconds > budget ||
          f.rasterDuration.inMicroseconds > budget) {
        slow++;
        streak++;
        if (streak > worst) worst = streak;
      } else {
        streak = 0;
      }
    }
    debugPrint('M08 frames=$frames over=$slow streak=$worst budget=$budget');
  });
  runApp(
    MaterialApp(
      theme: RecipeStyle.theme(Appearance.journal),
      home: Listener(
        onPointerUp: (event) {
          if (event.position.dy >
              WidgetsBinding
                          .instance
                          .platformDispatcher
                          .views
                          .first
                          .physicalSize
                          .height /
                      WidgetsBinding
                          .instance
                          .platformDispatcher
                          .views
                          .first
                          .devicePixelRatio -
                  68) {
            taps.add(Timeline.now);
          }
        },
        child: RecipeLibrary(
          api: api,
          session: session,
          account: const SizedBox(),
          onExpired: () async {},
          onVerify: () async => true,
        ),
      ),
    ),
  );
}
