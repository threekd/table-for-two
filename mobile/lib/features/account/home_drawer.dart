import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import 'account_api.dart';
import 'settings_page.dart';
import '../updates/channel.dart';
import '../updates/about.dart';

class HomeDrawer extends StatelessWidget {
  const HomeDrawer({
    super.key,
    required this.api,
    required this.session,
    required this.profile,
    required this.pool,
    required this.server,
    required this.appearance,
    required this.updates,
  });
  final Updates updates;
  final AccountApi api;
  final Session session;
  final VoidCallback? profile;
  final VoidCallback pool, server, appearance;

  @override
  Widget build(BuildContext context) {
    final member = session.profile['member'];
    final style = RecipeStyle.of(context);
    Widget entry(
      IconData icon,
      String title,
      VoidCallback action, {
      Widget? trailing,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      leading: Swash(
        color: style.accent,
        child: Icon(icon, color: style.ink),
      ),
      title: Text(title, style: style.heading(20)),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: action,
    );
    void open(VoidCallback next) {
      Navigator.pop(context);
      next();
    }

    return Drawer(
      backgroundColor: style.paper,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            const SizedBox(height: 12),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              leading: AccountPortrait(
                api: api,
                session: session,
                id: member?['avatar']?['id'],
                radius: 32,
              ),
              title: Text(
                member?['nickname'] ?? '个人设置',
                style: RecipeStyle.of(context).heading(21),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    session.household,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (profile != null)
                    Swash(
                      color: style.marker,
                      underline: true,
                      child: const Text('个人设置'),
                    ),
                ],
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: profile == null ? null : () => open(profile!),
            ),
            const SizedBox(height: 20),
            const PaperRule(),
            entry(Icons.auto_awesome_outlined, '许愿池', () => open(pool)),
            entry(Icons.palette_outlined, '主题与阅读设置', () => open(appearance)),
            const PaperRule(),
            entry(Icons.dns_outlined, '服务器设置', () => open(server)),
            entry(
              Icons.info_outline,
              '关于应用',
              () {
                final nav = Navigator.of(context);
                final theme = Theme.of(context);
                nav.pop();
                nav.push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        Theme(data: theme, child: AppAbout(updates)),
                  ),
                );
              },
              trailing: ListenableBuilder(
                listenable: updates,
                builder: (_, child) => updates.next == null
                    ? const Icon(Icons.chevron_right)
                    : Swash(
                        color: RecipeStyle.of(context).marker,
                        child: const Text('新版本'),
                      ),
              ),
            ),
            const SizedBox(height: 40),
            const Center(child: Brand(width: 132)),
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
    appBar: AppBar(centerTitle: true, title: const PaperTitle('服务器设置')),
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
          if (widget.api.cacheFor(widget.session) != null)
            ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('清理本机缓存'),
              subtitle: const Text('移除本地图片和离线副本，保留餐桌数据和草稿'),
              onTap: () async {
                await widget.api.cacheFor(widget.session)?.invalidate('');
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('已清理本机缓存')));
                }
              },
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
