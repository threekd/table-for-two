import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import 'channel.dart';

const _brand = Brand(width: 108);

Future<void> showUpdate(BuildContext context, Updates u) async {
  if (u.closed || u.next == null || !context.mounted) return;
  u.seen();
  await showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: u,
      builder: (ctx, _) {
        final r = u.next;
        final style = RecipeStyle.of(ctx);
        final fraction = r == null ? 0.0 : (u.bytes / r.size).clamp(0.0, 1.0);
        return AlertDialog(
          backgroundColor: style.paper,
          scrollable: true,
          title: Column(
            children: [
              _brand,
              Text(
                r == null
                    ? '检查更新'
                    : u.ready
                    ? '更新包已就绪'
                    : u.busy
                    ? u.progress
                    : '发现新版本',
                style: style.heading(24),
              ),
              if (r != null)
                Text(
                  u.name == r.name
                      ? 'v${u.name} +${u.code} → +${r.code} · ${(r.size / 1048576).toStringAsFixed(1)} MB'
                      : 'v${u.name} → ${r.label}',
                  style: TextStyle(fontSize: 14, color: style.muted),
                ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (r != null) ...[
                const PaperRule(),
                Text('这次更新了什么？', style: style.heading(18)),
                for (final text in r.notes) Text('· $text'),
                if (u.busy || u.bytes > 0) ...[
                  const SizedBox(height: 15),
                  LinearProgressIndicator(value: fraction),
                  Text(
                    '${(fraction * 100).floor()}% · ${(u.bytes / 1048576).toStringAsFixed(1)} / ${(r.size / 1048576).toStringAsFixed(1)} MB',
                  ),
                  if (u.busy && !u.ready) const Text('可切换应用或锁屏，下载完成后请返回安装。'),
                  if (u.busy && u.speed > 0)
                    Text('${u.speed.toStringAsFixed(1)} MB/s'),
                ],
              ],
              if (u.message.isNotEmpty) Text(u.message),
              if (u.ready) const Text('文件校验通过。首次安装可能需要允许此来源。'),
              const SizedBox(height: 14),
              if (r != null && !u.busy)
                FilledButton(
                  onPressed: () async {
                    final metered = !u.ready && await u.metered();
                    if (metered) {
                      if (!ctx.mounted) return;
                      final yes = await showDialog<bool>(
                        context: ctx,
                        builder: (d) => AlertDialog(
                          title: const Text('使用当前网络下载？'),
                          content: Text(
                            '当前可能正在使用移动数据，安装包约 ${(r.size / 1048576).ceil()} MB。',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(d),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: const Text('继续下载'),
                            ),
                          ],
                        ),
                      );
                      if (yes != true) return;
                    }
                    if (ctx.mounted) await u.transfer(allowMetered: metered);
                  },
                  child: Text(
                    u.ready
                        ? '立即安装'
                        : u.bytes > 0
                        ? '继续下载'
                        : '立即更新',
                  ),
                ),
              if (u.busy && !u.ready)
                TextButton(onPressed: u.pause, child: const Text('暂停下载')),
              if (!u.busy && !u.ready && u.bytes > 0)
                TextButton(onPressed: u.discard, child: const Text('取消下载')),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  u.busy
                      ? '收起'
                      : u.ready
                      ? '稍后安装'
                      : '稍后再说',
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class AppAbout extends StatefulWidget {
  final Updates updates;
  const AppAbout(this.updates, {super.key});
  @override
  State<AppAbout> createState() => _AboutState();
}

class _AboutState extends State<AppAbout> {
  Updates get u => widget.updates;
  String server = '';
  @override
  void initState() {
    super.initState();
    u
        .read('about')
        .then((data) {
          if (mounted) setState(() => server = data['release'] ?? '');
        })
        .catchError((_) {});
  }

  Future<void> records() => showDialog<void>(
    context: context,
    builder: (ctx) {
      final history = u.history();
      return AlertDialog(
        scrollable: true,
        title: const Text('版本更新记录'),

        content: FutureBuilder<List<BuildInfo>>(
          future: history,
          builder: (_, snap) {
            if (snap.hasError) return const Text('读取失败，请稍后重试');
            if (!snap.hasData) return const LinearProgressIndicator();
            if (snap.data!.isEmpty) return const Text('暂无版本记录');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in snap.data!) ...[
                  Text(
                    'v${r.name} · ${r.published.toString().split(' ').first}',
                    style: RecipeStyle.of(ctx).heading(18),
                  ),
                  for (final line in r.notes) Text('· $line'),
                  const PaperRule(),
                ],
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return Scaffold(
      appBar: AppBar(centerTitle: true, title: const PaperTitle('关于应用')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: u,
          builder: (_, child) => ListView(
            padding: const EdgeInsets.all(22),
            children: [
              const SizedBox(height: 24),
              const Center(child: _brand),
              Center(child: Text('Table for Two', style: style.heading(28))),
              const Center(child: Text('一日三餐，两人四季。')),
              Center(
                child: Text(
                  u.code > 0 ? 'v${u.name} +${u.code}' : u.name,
                  style: TextStyle(color: style.muted),
                ),
              ),
              const SizedBox(height: 22),
              const PaperRule(),
              if (u.enabled) ...[
                ListTile(
                  leading: const PenIcon("download", Icons.system_update),
                  title: const Text('检查更新'),
                  subtitle: Text(
                    u.checking
                        ? '正在检查…'
                        : u.busy
                        ? u.progress
                        : u.ready
                        ? '立即安装'
                        : u.next != null
                        ? '新版本 · ${u.next!.label}'
                        : u.message.isEmpty
                        ? '轻点检查可用版本'
                        : u.message,
                  ),
                  onTap: u.checking
                      ? null
                      : () {
                          if (u.next != null) {
                            showUpdate(context, u);
                          } else {
                            u.check(
                              manual: true,
                              prompt: () => showUpdate(context, u),
                            );
                          }
                        },
                  trailing: IconButton(
                    tooltip: '重新检查',
                    onPressed: u.checking || u.busy
                        ? null
                        : () => u.check(
                            manual: true,
                            prompt: () => showUpdate(context, u),
                          ),
                    icon: const Icon(Icons.refresh),
                  ),
                ),
                ListTile(
                  leading: const PenIcon("clock", Icons.history),
                  title: const Text('版本更新记录'),
                  trailing: const PenIcon(
                    'right',
                    Icons.chevron_right,
                    size: 18,
                  ),
                  onTap: records,
                ),
                SwitchListTile(
                  activeTrackColor: style.painted
                      ? const Color(0xff819d79)
                      : style.ink,
                  activeThumbColor: Colors.white,
                  title: const Text('自动检查更新'),
                  subtitle: const Text('每天最多自动检查一次'),
                  value: u.automatic,
                  onChanged: u.code > 0 ? u.toggle : null,
                ),
              ],
              ListTile(
                leading: const PenIcon("note", Icons.description_outlined),
                title: const Text('开源许可'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Table for Two',
                  applicationVersion: u.name,
                ),
              ),
              const PaperRule(),
              if (server.isNotEmpty)
                Center(
                  child: Text(
                    '服务器版本 $server',
                    style: TextStyle(color: style.muted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
