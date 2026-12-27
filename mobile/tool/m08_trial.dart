// Profile-only USB trial against the local, seeded TestClient household.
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
  int frames = 0, slow = 0;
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
      if (f.buildDuration.inMicroseconds > budget ||
          f.rasterDuration.inMicroseconds > budget) {
        slow++;
      }
    }
    debugPrint('M08 frames=$frames over=$slow budget=$budget');
  });
  runApp(
    MaterialApp(
      theme: RecipeStyle.theme(Appearance.journal),
      home: RecipeLibrary(
        api: api,
        session: session,
        account: const SizedBox(),
        onExpired: () async {},
        onVerify: () async => true,
      ),
    ),
  );
}
