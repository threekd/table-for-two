part of 'settings_page.dart';

const _faces = {
  'rice-smile': '微笑',
  'rice-shy': '害羞',
  'rice-happy': '开心',
  'rice-sleepy': '困倦',
};
Widget _rice(String? preset, double size, [String? id]) => ClipOval(
  child: SvgPicture.asset(
    '$artRoot/brand/${_faces.containsKey(preset) ? preset : (int.tryParse(id ?? '')?.isEven == true ? 'rice-shy' : 'rice-smile')}.svg',
    width: size,
    height: size,
  ),
);

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
  String action, {
  String cancel = '取消',
  bool danger = true,
}) async =>
    await _choice(
      context,
      title,
      message,
      action,
      cancel: cancel,
      danger: danger,
    ) ??
    false;
Future<bool?> _choice(
  BuildContext context,
  String title,
  String message,
  String action, {
  String cancel = '取消',
  Widget? comparison,
  bool danger = true,
}) async {
  final theme = Theme.of(context);
  return await showDialog<bool>(
    context: context,
    builder: (ctx) => Theme(
      data: theme,
      child: AlertDialog(
        title: Text(
          title,
          textAlign: TextAlign.center,
          style: RecipeStyle.of(context).heading(21),
        ),
        content: comparison ?? Text(message, textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancel),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(
                    backgroundColor: const Color(0xffa53e29),
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}

class _Profile extends StatefulWidget {
  const _Profile(this.host);
  final SettingsPage host;
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  SettingsPage get host => widget.host;
  late Session active = host.session;
  late ReadingOptions display = host.display!;
  Json get member => active.profile['member'];
  bool wake = false, busy = false, savingWake = false;
  int? bytes;
  @override
  void initState() {
    super.initState();
    loadOptions();
    refresh();
  }

  Future<void> refresh() async {
    final before = active;
    if (member['rev'] == null) return;
    try {
      final data = await host.api.call(
        active.origin,
        'me',
        method: 'GET',
        session: active,
      );
      if (mounted &&
          active == before &&
          data['member']?['rev'] != member['rev']) {
        apply(data);
      }
    } on AccountError catch (e) {
      if (e.status == 401 && mounted) await host.onExpired();
    }
  }

  void apply(Json data) {
    if (!mounted) return;
    setState(
      () =>
          active = Session(active.origin, active.token, data, active.features),
    );
    host.onUpdate(active);
  }

  Future<void> loadOptions() async {
    final size = await host.api.cacheFor(active)?.sizeBytes();
    bool? current;
    try {
      if (Platform.isAndroid) {
        current = await SharedPreferencesAsync().getBool('reading.wake');
      }
    } on Exception {
      current = null;
    }
    if (mounted) {
      setState(() {
        bytes = size;
        wake = current ?? wake;
      });
    }
  }

  void toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          content: Text(message),
        ),
      );
  }

  Future<void> edit(BuildContext page, bool photo) async {
    final theme = Theme.of(page);
    final result = await showModalBottomSheet<String>(
      context: page,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => Theme(
        data: theme,
        child: _EditProfile(host.api, active, photo, apply, host.onExpired),
      ),
    );
    if (result != null) toast(result);
  }

  Future<void> appearance(BuildContext page, {bool focusSize = false}) async {
    await Navigator.push<void>(
      page,
      MaterialPageRoute(
        builder: (_) => AppearanceSheet(
          fullPage: true,
          focusSize: focusSize,
          initial: display,
          showTheme: true,
          onChanged: (v) {
            if (mounted) {
              setState(() => display = v);
              host.onDisplayChanged?.call(v);
            }
          },
        ),
      ),
    );
    if (mounted) loadOptions();
  }

  Future<void> cache() async {
    if (!await _confirm(
          context,
          '清理本机缓存？',
          '移除本机图片和离线副本，保留餐桌数据、草稿和阅读偏好。',
          '确认清理',
        ) ||
        !mounted) {
      return;
    }
    await host.api.cacheFor(active)?.invalidate('');
    if (!mounted) return;
    await loadOptions();
    toast(bytes == 0 ? '已清理本机缓存' : '缓存已刷新');
  }

  Future<void> signOut() async {
    final count = host.draftCount;
    if (count > 0) {
      final decision = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('还有 $count 道菜未提交'),
          content: const Text('退出后，本机选菜清单和口味备注将被清空，已保存的家庭记录不受影响。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('去处理'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('仍然退出'),
            ),
          ],
        ),
      );
      if (!mounted || decision == null) return;
      if (!decision) {
        Navigator.pop(context);
        host.reviewDraft?.call();
        return;
      }
    } else if (!await _confirm(
          context,
          '退出登录？',
          '将退出当前设备上的账号，已保存的餐桌记录不受影响。',
          '确认退出',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      while (mounted) {
        try {
          await host.api.call(
            active.origin,
            'sessions/current',
            session: active,
            method: 'DELETE',
          );
          break;
        } on AccountError catch (e) {
          if (!mounted) return;
          if (e.status == 401) break;
          if (e.status != null && e.status! < 500) {
            toast(e.message);
            return;
          }
          final choice = await showDialog<int>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('暂时无法连接服务器'),
              content: const Text('仅退出本机将清除此设备上的登录信息，服务器会话可能仍然有效。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 1),
                  child: const Text('仅退出本机'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 2),
                  child: const Text('重新尝试'),
                ),
              ],
            ),
          );
          if (choice == null) return;
          if (choice == 1) break;
        }
      }
      if (mounted) await host.onExpired();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: RecipeStyle.theme(display.theme),
    child: Builder(
      builder: (page) {
        final s = RecipeStyle.of(page);
        Widget row(
          String icon,
          IconData fallback,
          String title,
          VoidCallback action, {
          String? value,
          Widget? trailing,
        }) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: PenIcon(icon, fallback),
          title: Text(title, style: s.heading(18)),
          trailing:
              trailing ??
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (value != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(page).width * .32,
                      ),
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: s.muted),
                      ),
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
          onTap: action,
        );
        Widget group(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Swash(
              color: s.accent,
              child: Text(text, style: s.heading(19)),
            ),
          ),
        );
        Future<void> toggle(bool v) async {
          if (savingWake) return;
          setState(() {
            savingWake = true;
            wake = v;
          });
          try {
            await SharedPreferencesAsync().setBool('reading.wake', v);
          } on Exception {
            if (mounted) {
              setState(() => wake = !v);
              toast('未能保存常亮偏好');
            }
          } finally {
            if (mounted) setState(() => savingWake = false);
          }
        }

        return PopScope(
          canPop: !busy,
          child: Scaffold(
            appBar: AppBar(centerTitle: true, title: const PaperTitle('个人设置')),
            body: SafeArea(
              child: AbsorbPointer(
                absorbing: busy,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
                  children: [
                    Center(
                      child: Semantics(
                        button: true,
                        label: '更换头像',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => edit(page, true),
                          child: Stack(
                            children: [
                              AccountPortrait(
                                api: host.api,
                                session: active,
                                id: member['avatar']?['id'],
                                radius: 44,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: CircleAvatar(
                                  radius: 15,
                                  backgroundColor: s.marker,
                                  foregroundColor: s.ink,
                                  child: const PenIcon(
                                    'camera',
                                    Icons.camera_alt_outlined,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '登录名 · ${member["username"] ?? active.nickname}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: s.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 18),
                    const PaperRule(),
                    row(
                      'profile',
                      Icons.person_outline,
                      '昵称',
                      () => edit(page, false),
                      value: active.nickname,
                    ),
                    row(
                      'lock',
                      Icons.lock_outline,
                      '修改密码',
                      () => Navigator.push(
                        page,
                        MaterialPageRoute<void>(
                          builder: (_) => Theme(
                            data: Theme.of(page),
                            child: _ChangePassword(host, active),
                          ),
                        ),
                      ),
                    ),
                    const PaperRule(),
                    group('外观与阅读'),
                    row(
                      'palette',
                      Icons.palette_outlined,
                      '视觉主题',
                      () => appearance(page),
                      value: display.theme.label,
                    ),
                    row(
                      'type',
                      Icons.text_fields,
                      '菜谱字号',
                      () => appearance(page, focusSize: true),
                      value: display.size.label,
                    ),
                    if (Platform.isAndroid)
                      row(
                        'sun',
                        Icons.light_mode_outlined,
                        '阅读时保持常亮',
                        () => toggle(!wake),
                        trailing: Switch(
                          value: wake,
                          activeTrackColor: s.painted
                              ? const Color(0xff819d79)
                              : s.ink,
                          activeThumbColor: Colors.white,
                          onChanged: toggle,
                        ),
                      ),
                    if (host.api.cacheFor(active) != null) ...[
                      const PaperRule(),
                      group('本机存储'),
                      row(
                        'trash',
                        Icons.cleaning_services_outlined,
                        '清理本机缓存',
                        cache,
                        value: bytes == null
                            ? '—'
                            : bytes == 0
                            ? '0 MB'
                            : bytes! < 104858
                            ? ' <0.1 MB'
                            : '${(bytes! / 1048576).toStringAsFixed(1)} MB',
                      ),
                    ],
                    const SizedBox(height: 32),
                    FractionallySizedBox(
                      widthFactor: .82,
                      child: OutlinedButton(
                        onPressed: busy ? null : signOut,
                        child: Text(busy ? '正在退出…' : '退出登录'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
