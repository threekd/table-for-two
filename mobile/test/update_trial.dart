// Isolated local device rehearsal, deliberately excluded from production builds.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/updates/about.dart';
import 'package:table_for_two/features/updates/channel.dart';

Future<void> main() async {
  if (!rehearsal) throw StateError('Use the dedicated update test package');
  WidgetsFlutterBinding.ensureInitialized();
  final api = ProviderContainer().read(accountApiProvider);
  const origin = 'http://127.0.0.1:18182';
  final saved = await api.saved();
  final session = saved == null
      ? await api.authenticate(origin, 'sessions', {
          'username': 'trial',
          'password': 'local-test-only-802',
        })
      : await api.restore(origin, saved['token']);
  final updates = Updates(api, session);
  await updates.check();
  runApp(MaterialApp(home: AppAbout(updates)));
}
