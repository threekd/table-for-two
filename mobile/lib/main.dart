import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/account/account_page.dart';

import 'features/recipes/recipe_view.dart' show readingRoutes;

void main() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Ma Shan Zheng',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Table Menu Kai (subset of LXGW WenKai)',
    ], await rootBundle.loadString('assets/fonts/MenuKai-OFL.txt'));
  });
  runApp(const ProviderScope(child: MainApp()));
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorObservers: [readingRoutes],
      debugShowCheckedModeBanner: false,
      title: 'Table for Two',
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xfffff7f5),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff49281e))
            .copyWith(primary: const Color(0xff39251d)),
      ),
      home: const AccountPage(),
    );
  }
}
