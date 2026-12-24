import 'package:material_ui/material_ui.dart';

import '../../design/bowls.dart';
import '../../design/recipe_style.dart';
import 'account_api.dart';
import 'settings_page.dart';

class HomeDrawer extends StatelessWidget {
  const HomeDrawer({
    super.key,
    required this.api,
    required this.session,
    required this.profile,
    required this.pool,
    required this.server,
    required this.appearance,
  });
  final AccountApi api;
  final Session session;
  final VoidCallback? profile;
  final VoidCallback pool, server, appearance;

  @override
  Widget build(BuildContext context) {
    final member = session.profile['member'];
    void open(VoidCallback next) {
      Navigator.pop(context);
      next();
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            ListTile(
              leading: AccountPortrait(
                api: api,
                session: session,
                id: member?['avatar']?['id'],
                radius: 22,
              ),
              title: Text(
                member?['nickname'] ?? '个人设置',
                style: RecipeStyle.of(context).heading(21),
              ),
              subtitle: Text(session.household),
              trailing: const Icon(Icons.chevron_right),
              onTap: profile == null ? null : () => open(profile!),
            ),
            const PaperRule(),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('许愿池'),
              onTap: () => open(pool),
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('主题与阅读设置'),
              onTap: () => open(appearance),
            ),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('服务器设置'),
              onTap: () => open(server),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('关于应用'),
              onTap: () {
                Navigator.pop(context);
                showAboutDialog(
                  context: context,
                  applicationName: 'Table for Two',
                  applicationVersion: const String.fromEnvironment(
                    'TFT_APP_VERSION',
                    defaultValue: '开发版',
                  ),
                  applicationIcon: const CustomPaint(
                    size: Size(58, 34),
                    painter: Bowls(),
                  ),
                );
              },
            ),
            const SizedBox(height: 40),
            const Center(
              child: CustomPaint(size: Size(132, 78), painter: Bowls()),
            ),
            Center(
              child: Text(
                'Table for Two',
                style: RecipeStyle.of(context).heading(20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ServerPage extends StatefulWidget {
  const ServerPage(this.api, this.session, this.panel, {super.key});
  final AccountApi api;
  final Session session;
  final ValueNotifier<Widget> panel;
  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> {
  String? status;
  @override
  void initState() {
    super.initState();
    check();
  }

  Future<void> check() async {
    setState(() => status = null);
    try {
      final info = await widget.api.call(
        widget.session.origin,
        'instance',
        method: 'GET',
      );
      if (mounted) {
        setState(
          () => status =
              info['instance_key'] ==
                  widget.session.profile['household']['instance_key']
              ? '已连接'
              : '餐桌已更换，请重新登录',
        );
      }
    } catch (_) {
      if (mounted) setState(() => status = '暂时无法连接');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('服务器设置')),
    body: SafeArea(
      child: Column(
        children: [
          ListTile(
            title: Text(widget.session.origin),
            subtitle: Text(status ?? '检查连接中…'),
            trailing: IconButton(
              tooltip: '重新检查连接',
              onPressed: status == null ? null : check,
              icon: const Icon(Icons.refresh),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: widget.panel,
              builder: (_, panel, _) => panel,
            ),
          ),
        ],
      ),
    ),
  );
}
