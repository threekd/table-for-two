import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../recipes/recipes.dart';
import 'account_api.dart';

class AccountPortrait extends StatefulWidget {
  final Session session;
  final AccountApi api;
  final String? id;
  final double radius;
  const AccountPortrait({
    super.key,
    required this.api,
    required this.session,
    required this.id,
    this.radius = 16,
  });
  @override
  State<AccountPortrait> createState() => _PortraitState();
}

class _PortraitState extends State<AccountPortrait> {
  Future<Uint8List>? image;
  @override
  void didUpdateWidget(AccountPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.session != widget.session) {
      image = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id, radius = widget.radius;
    if (id == null) {
      return Icon(Icons.account_circle_outlined, size: radius * 2);
    }
    return CircleAvatar(
      radius: radius,
      child: FutureBuilder<Uint8List>(
        future: image ??= RecipeRepository(
          widget.api,
          widget.session,
        ).thumbnail(id),
        builder: (_, shot) => shot.hasData
            ? ClipOval(
                child: Image.memory(
                  shot.data!,
                  width: radius * 2,
                  height: radius * 2,
                  fit: BoxFit.cover,
                ),
              )
            : const Icon(Icons.person_outline),
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  final Session session;
  final AccountApi api;
  final Future<void> Function() onExpired;
  final ValueChanged<Session> onUpdate;
  const SettingsPage({
    super.key,
    required this.session,
    required this.api,
    required this.onExpired,
    required this.onUpdate,
  });
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Session active = widget.session;
  final nick = TextEditingController(),
      name = TextEditingController(),
      zone = TextEditingController(),
      current = TextEditingController(),
      password = TextEditingController();
  String? avatar, error, notice, next, reset;
  String section = '个人资料';
  List<Json> items = [];
  bool busy = false;
  Json get member => active.profile['member'];
  Json get family => active.profile['household'];
  bool get listing => section == '家庭成员' || section == '邀请记录';
  void fill() {
    nick.text = active.nickname;
    avatar = member['avatar']?['id'];
    name.text = active.household;
    zone.text = family['timezone'] ?? '';
  }

  @override
  void initState() {
    super.initState();
    fill();
  }

  @override
  void dispose() {
    for (final c in [nick, name, zone, current, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<Json> request(String path, {String method = 'GET', Json? data}) =>
      widget.api.call(
        active.origin,
        path,
        method: method,
        session: active,
        data: data,
      );
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = notice = null;
    });
    try {
      await action();
    } on AccountError catch (e) {
      if (mounted && e.status == 401) {
        await widget.onExpired();
        return;
      }
      error = e.message;
    } on Exception {
      error = '操作未完成，请检查网络或相册权限。提交后请先重新加载确认结果。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void update(Json data) {
    if (!mounted) return;
    active = Session(active.origin, active.token, data, active.features);
    widget.onUpdate(active);
    fill();
  }

  Future<void> choose() => run(() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    if (image == null || !mounted) return;
    if (await image.length() > 15 * 1024 * 1024) {
      throw const AccountError('图片不能超过 15 MiB');
    }
    avatar = await widget.api.uploadAvatar(active, await image.readAsBytes());
    notice = '已预览，保存后生效';
  });
  Future<void> save() => run(() async {
    if (section == '修改密码') {
      if (current.text.isEmpty ||
          password.text.runes.length < 12 ||
          password.text.runes.length > 128) {
        throw const AccountError('请输入当前密码及 12～128 个字符的新密码');
      }
      await request(
        'me/password',
        method: 'POST',
        data: {'current_password': current.text, 'new_password': password.text},
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('密码已修改，请重新登录')));
        await widget.onExpired();
      }
      return;
    }
    if (section == '个人资料') {
      update(
        await request(
          'me',
          method: 'PATCH',
          data: {
            'rev': member['rev'],
            'nickname': nick.text.trim(),
            'avatar_id': avatar,
          },
        ),
      );
    } else {
      final result = await request(
        'admin/household',
        method: 'PATCH',
        data: {
          'rev': family['rev'],
          'name': name.text.trim(),
          'timezone': zone.text.trim(),
        },
      );
      update({...active.profile, 'household': result});
    }
    notice = '已保存设置';
  });
  Future<void> load([String? cursor]) async {
    final path = section == '家庭成员' ? 'admin/members' : 'admin/invitations';
    final page = await request(
      cursor == null
          ? path
          : '$path?cursor=${Uri.encodeQueryComponent(cursor)}',
    );
    items = [if (cursor != null) ...items, ...rows(page, 'items')];
    next = page['next_cursor'];
  }

  void select(String label) {
    setState(() {
      section = label;
      items = [];
      reset = notice = error = next = null;
      current.clear();
      password.clear();
      fill();
    });
    if (listing) run(load);
  }

  Future<void> issue(Json user) => run(() async {
    reset = null;
    final result = await request(
      'admin/members/${user["id"]}/password-resets',
      method: 'POST',
    );
    reset = '${active.origin}/#reset=${result["token"]}';
    notice = '仅发送给 ${user["username"]}，30 分钟内限用一次';
  });
  Future<void> revoke(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('撤销这份邀请？'),
        content: const Text('链接和二维码将立即失效。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('撤销邀请'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await run(() async {
      await request('admin/invitations/$id', method: 'DELETE');
      if (mounted) widget.onUpdate(active);
      await load();
      notice = '邀请已撤销';
    });
  }

  Widget input(
    String label,
    TextEditingController controller, {
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: TextField(
      controller: controller,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );
  Widget entry(Json row) {
    if (section == '家庭成员') {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(row['nickname']),
        subtitle: Text('@${row["username"]}'),
        trailing: row['is_admin']
            ? const Text('管理员')
            : TextButton(
                onPressed: () => issue(row),
                child: const Text('生成重置链接'),
              ),
      );
    }
    const labels = {
      'active': '有效',
      'used': '已加入',
      'expired': '已过期',
      'revoked': '已撤销',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('#${row["id"]} · ${labels[row["status"]]}'),
      subtitle: Text(
        '到期 ${DateTime.parse(row["expires_at"]).toLocal().toString().substring(0, 16)}',
      ),
      trailing: row['status'] == 'active'
          ? TextButton(
              onPressed: () => revoke(row['id']),
              child: const Text('撤销'),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('账号与设置')),
    body: SafeArea(
      child: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(active.origin),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final t in [
                  '个人资料',
                  '修改密码',
                  if (active.admin) ...['家庭设置', '家庭成员', '邀请记录'],
                ])
                  ChoiceChip(
                    label: Text(t),
                    selected: section == t,
                    onSelected: (selected) {
                      if (selected) select(t);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 20),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (notice != null) Text(notice!),
            if (section == '个人资料') ...[
              Center(
                child: AccountPortrait(
                  api: widget.api,
                  session: active,
                  id: avatar,
                  radius: 38,
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(onPressed: choose, child: const Text('更换头像')),
                  if (avatar != null)
                    TextButton(
                      onPressed: () => setState(() => avatar = null),
                      child: const Text('移除头像'),
                    ),
                ],
              ),
              Text('登录名 · ${member["username"] ?? ""}'),
              input('昵称', nick),
            ] else if (section == '修改密码') ...[
              const Text('修改后所有设备都需要重新登录。'),
              input('当前密码', current, secret: true),
              input('新密码（至少 12 个字符）', password, secret: true),
            ] else if (section == '家庭设置') ...[
              Text('服务地址 · ${family["server_url"]}'),
              input('餐桌名称', name),
              input('家庭时区', zone),
            ] else ...[
              if (reset != null)
                FilledButton(
                  onPressed: () => run(() async {
                    await Clipboard.setData(ClipboardData(text: reset!));
                    notice = '重置链接已复制，请仅发送给对应成员';
                  }),
                  child: const Text('复制重置链接'),
                ),
              if (!busy && items.isEmpty && error == null) const Text('暂无记录'),
              for (final row in items) entry(row),
              if (next != null)
                TextButton(
                  onPressed: () => run(() => load(next)),
                  child: const Text('加载更多'),
                ),
            ],
            if (!listing)
              FilledButton(
                onPressed: save,
                child: Text(section == '修改密码' ? '修改并重新登录' : '保存设置'),
              ),
            if (section != '修改密码')
              TextButton(
                onPressed: () => run(() async {
                  if (listing) {
                    await load();
                  } else {
                    update(await request('me'));
                  }
                  notice = '已重新加载';
                }),
                child: const Text('重新加载'),
              ),
          ],
        ),
      ),
    ),
  );
}
