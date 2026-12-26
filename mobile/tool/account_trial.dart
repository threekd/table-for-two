import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/home_drawer.dart';
import 'package:table_for_two/features/account/settings_page.dart';
import 'package:table_for_two/features/recipes/appearance.dart';
import 'package:table_for_two/features/updates/channel.dart';

class Lab extends AccountApi {
  Lab() : super(Dio(), const FlutterSecureStorage());
  Json member = {
    'id': '1',
    'nickname': '小桃子',
    'username': 'demo',
    'is_admin': true,
    'rev': 1,
  };
  Session get active => Session('https://offline.invalid', 'demo', {
    'member': member,
    'household': household,
  });
  Json household = {'name': '两个人的小厨房', 'timezone': 'Asia/Shanghai', 'rev': 1};
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'admin/household') {
      if (method == 'PATCH') {
        household = {...household, ...?data, 'rev': household['rev'] + 1};
      }
      return household;
    }
    if (path == 'admin/members') {
      return {
        'items': [
          member,
          {
            'id': '2',
            'nickname': '小厨师',
            'username': 'cook',
            'is_admin': false,
            'avatar_preset': 'rice-happy',
          },
        ],
      };
    }
    if (path.startsWith('admin/invitations') ||
        path.endsWith('password-resets')) {
      if (method == 'GET') return {'items': []};
      return {
        'token': 'x' * 43,
        'grant': {
          'expires_at': DateTime.now()
              .toUtc()
              .add(
                path.endsWith('password-resets')
                    ? const Duration(minutes: 30)
                    : const Duration(days: 1),
              )
              .toIso8601String(),
        },
      };
    }
    if (path == 'me' && method == 'PATCH') {
      member = {...member, ...?data, 'rev': member['rev'] + 1};
    }
    return active.profile;
  }

  @override
  Future<String> uploadAvatar(Session session, List<int> bytes) async =>
      throw AccountError('离线样例');
}

void main() {
  final api = Lab();
  var display = defaults;
  final channel = Updates(api, api.active);
  final key = GlobalKey<ScaffoldState>();
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    key.currentState?.openDrawer();
  });
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: RecipeStyle.theme(Appearance.journal),
      home: StatefulBuilder(
        builder: (context, set) => Scaffold(
          key: key,
          appBar: AppBar(title: const Text('离线验收')),
          drawer: HomeDrawer(
            api: api,
            session: api.active,
            updates: channel,
            appearance: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => AppearanceSheet(
                  initial: display,
                  fullPage: true,
                  showTheme: true,
                  onChanged: (value) => set(() => display = value),
                ),
              ),
            ),
            family: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(
                    centerTitle: true,
                    title: const PaperTitle('餐桌与成员'),
                  ),
                  body: MemberDirectory(api, api.active, () async {}),
                ),
              ),
            ),
            server: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => ServerPage(api, api.active)),
            ),
            profile: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(
                  api: api,
                  session: api.active,
                  display: display,
                  onDisplayChanged: (value) => set(() => display = value),
                  onUpdate: (_) => set(() {}),
                  onExpired: () async {
                    Navigator.pop(context);
                  },
                  draftCount: 2,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
