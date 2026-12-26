import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import 'account_api.dart';
import 'discovery.dart';
import 'settings_page.dart';
import '../updates/channel.dart';
import '../updates/about.dart';

import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
part 'family.dart';

final _offline = Expando<bool>();

class HomeDrawer extends StatelessWidget {
  const HomeDrawer({
    super.key,
    required this.api,
    required this.session,
    required this.profile,
    required this.family,
    required this.server,
    required this.appearance,
    required this.updates,
  });
  final Updates updates;
  final AccountApi api;
  final Session session;
  final VoidCallback? profile;
  final VoidCallback server, appearance, family;

  @override
  Widget build(BuildContext context) {
    final member = session.profile['member'];
    final style = RecipeStyle.of(context);
    void open(VoidCallback next) {
      Navigator.pop(context);
      next();
    }

    Widget entry(
      String name,
      IconData icon,
      String title,
      VoidCallback action, {
      Widget? badge,
      Color? tint,
    }) => InkWell(
      onTap: () => open(action),
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Swash(
              color: tint ?? style.accent,
              child: PenIcon(name, icon, size: 27),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: style.heading(19))),
            if (badge != null) Flexible(flex: 0, child: badge),
            const PenIcon('right', Icons.chevron_right, size: 19),
          ],
        ),
      ),
    );
    final compact = MediaQuery.sizeOf(context).height < 700;
    return Drawer(
      width: (MediaQuery.sizeOf(context).width * .84).clamp(0, 360).toDouble(),
      backgroundColor: style.paper,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (ctx, c) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: compact ? 12 : 26,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        InkWell(
                          onTap: profile == null ? null : () => open(profile!),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Row(
                              children: [
                                AccountPortrait(
                                  api: api,
                                  session: session,
                                  id: member?['avatar']?['id'],
                                  radius: compact ? 26 : 32,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        member?['nickname'] ??
                                            member?['username'] ??
                                            '我',
                                        style: style.heading(23),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        session.household,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: style.muted,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Swash(
                                        color: style.marker,
                                        child: const Text('个人设置'),
                                      ),
                                    ],
                                  ),
                                ),
                                const PenIcon(
                                  'right',
                                  Icons.chevron_right,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const PaperRule(),
                        const SizedBox(height: 8),
                        entry(
                          'palette',
                          Icons.palette_outlined,
                          '主题与阅读',
                          appearance,
                        ),
                        entry(
                          'home',
                          Icons.home_outlined,
                          '餐桌与成员',
                          family,
                          tint: style.marker,
                        ),
                        const PaperRule(),
                        entry(
                          'server',
                          Icons.dns_outlined,
                          '服务器设置',
                          server,
                          tint: const Color(0xffd7e7eb),
                          badge: _offline[session] == true
                              ? const Icon(Icons.cloud_off_outlined, size: 18)
                              : null,
                        ),
                        entry(
                          'info',
                          Icons.info_outline,
                          '关于应用',
                          () {
                            final theme = Theme.of(context);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => Theme(
                                  data: theme,
                                  child: AppAbout(updates),
                                ),
                              ),
                            );
                          },
                          tint: Colors.transparent,
                          badge: ListenableBuilder(
                            listenable: updates,
                            builder: (_, child) => updates.next == null
                                ? const SizedBox.shrink()
                                : Swash(
                                    color: style.marker,
                                    child: Text(
                                      updates.ready
                                          ? '待安装'
                                          : updates.busy
                                          ? '下载中'
                                          : updates.bytes > 0
                                          ? '已暂停'
                                          : '有新版本',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          Brand(width: compact ? 112 : 144),
                          Text(
                            'Table for Two',
                            style: style.heading(23),
                            textAlign: TextAlign.center,
                          ),
                          Text(
                            '一日三餐，两人四季。',
                            style: TextStyle(fontSize: 13, color: style.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ServerPage extends StatefulWidget {
  const ServerPage(this.api, this.session, {super.key});
  final AccountApi api;
  final Session session;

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
      final state = classify(info);
      final same =
          state == ConnectionStatus.ready &&
          info['instance_key'] ==
              widget.session.profile['household']['instance_key'];
      _offline[widget.session] = !same;
      if (mounted) {
        setState(
          () => status = same
              ? '已连接'
              : state == ConnectionStatus.ready ||
                    state == ConnectionStatus.empty
              ? '餐桌已更换，请重新登录'
              : state.message,
        );
      }
    } catch (_) {
      _offline[widget.session] = true;
      if (mounted) setState(() => status = '暂时无法连接');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(centerTitle: true, title: const PaperTitle('服务器设置')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Center(child: Brand(width: 114)),
          const SizedBox(height: 10),
          Center(
            child: Text(
              widget.session.household,
              style: RecipeStyle.of(context).heading(24),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 22),
          const PaperRule(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: PenIcon(
              status == null || status == '已连接' ? 'wifi' : 'offline',
              Icons.cloud_outlined,
            ),
            title: const Text('连接状态'),
            subtitle: Text(status ?? '检查连接中…'),
            trailing: IconButton(
              tooltip: '重新检查连接',
              onPressed: status == null ? null : check,
              icon: const PenIcon('refresh', Icons.refresh),
            ),
          ),
          const PaperRule(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const PenIcon('server', Icons.dns_outlined),
            title: const Text('服务器地址'),
            subtitle: SelectableText(widget.session.origin),
            trailing: IconButton(
              tooltip: '复制服务器地址',
              icon: const PenIcon('copy', Icons.copy),
              onPressed: () async {
                var notice = '已复制服务器地址';
                try {
                  await Clipboard.setData(
                    ClipboardData(text: widget.session.origin),
                  );
                } on PlatformException {
                  notice = '复制失败，请长按地址复制';
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(notice)));
                }
              },
            ),
          ),
          const PaperRule(),
          const SizedBox(height: 16),
          Text(
            '如需切换服务器，请在个人设置退出登录，再从登录页返回连接页。',
            style: TextStyle(color: RecipeStyle.of(context).muted, height: 1.6),
          ),
        ],
      ),
    ),
  );
}
