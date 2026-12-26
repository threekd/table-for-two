import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../design/recipe_style.dart';
import '../../design/feedback.dart';

import 'package:timezone/data/latest_all.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import 'entry_ui.dart';
import 'invitation_sheet.dart';
import '../recipes/appearance.dart';
import '../recipes/library.dart';
import 'account_api.dart';
import 'connect_page.dart';
import 'discovery.dart';
import 'scan_page.dart';
import 'settings_page.dart';

enum Stage { restore, connect, create, login, setup, join, reset, home }

class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});
  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  late final AccountApi api = ref.read(accountApiProvider);
  final code = TextEditingController(),
      name = TextEditingController(),
      zone = TextEditingController(text: 'Asia/Shanghai'),
      username = TextEditingController(),
      password = TextEditingController(),
      link = TextEditingController();
  final confirm = TextEditingController();
  TextEditingController? invalid;
  Appearance appearance = Appearance.journal;
  String? priorOrigin, knownName, knownOrigin, priorUser;
  Stage source = Stage.connect;
  Stage stage = Stage.restore;
  bool busy = false;
  String? loginNotice;
  String? error, origin, inviteToken, family, issued, expiry;
  Session? session;
  int generation = 0;
  Future<bool>? checking;

  Future<bool> verify(Session caller) async {
    final active = session;
    if (!mounted ||
        active == null ||
        caller.origin != active.origin ||
        caller.token != active.token ||
        caller.profile['household']?['instance_key'] !=
            active.profile['household']?['instance_key'] ||
        !setEquals(caller.features, active.features)) {
      return false;
    }
    final current = generation;
    final task = checking ??= inspectFeatures(active, current);
    try {
      return await task && current == generation && mounted;
    } finally {
      if (identical(task, checking)) checking = null;
    }
  }

  Future<bool> inspectFeatures(Session active, int current) async {
    try {
      final features = await api.capabilities(active);
      if (!mounted || current != generation || session == null) return false;
      if (setEquals(active.features, features)) return true;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        generation++;
        session = Session(
          active.origin,
          active.token,
          session!.profile,
          features,
        );
        issued = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('服务功能已变化，已返回可用首页')));
      return false;
    } on AccountError catch (e) {
      if (e.status == 401) {
        if (mounted && current == generation) await clear();
        return false;
      }
      rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    api.verifyWrite = verify;
    loadStyle();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) restore();
    });
  }

  Future<void> loadStyle() async {
    try {
      final value = await LocalAppearance().read();
      if (mounted) setState(() => appearance = value.theme);
    } catch (_) {
      /* Keep journal when preferences are unavailable. */
    }
  }

  @override
  void dispose() {
    api.verifyWrite = null;
    for (final c in [code, name, zone, username, password, link, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      invalid = null;
      error = null;
    });
    try {
      await action();
    } on AccountError catch (e) {
      if (!mounted) return;
      if (e.status == 401 && (session != null || stage == Stage.restore)) {
        await clear();
      }
      if (stage != Stage.home && e.message.contains('用户名已')) invalid = username;
      if (stage == Stage.create && e.message.contains('初始化码')) {
        stage = Stage.setup;
        invalid = code;
      }
      error = e.message;
    } on Exception {
      error = '未完成操作，请检查设备存储和网络后重试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void go(Stage next) {
    if (!mounted) return;
    loginNotice = null;
    invalid = null;
    if (next != Stage.create && next != Stage.setup) {
      name.clear();
      zone.text = 'Asia/Shanghai';
      code.clear();
    }
    if (next == Stage.home) {
      knownName = session!.household;
      knownOrigin = origin;
    }
    confirm.clear();
    password.clear();
    link.clear();
    if (!((next == Stage.reset && stage == Stage.login) ||
        (next == Stage.login && stage == Stage.reset) ||
        (next == Stage.setup && stage == Stage.create) ||
        (next == Stage.create && stage == Stage.setup))) {
      username.clear();
    }
    if (next != Stage.join) {
      inviteToken = null;
      family = null;
    }
    issued = null;
    expiry = null;
    error = null;
    setState(() => stage = next);
  }

  Future<void> restore() => run(() async {
    final saved = await api.saved();
    origin = saved?['origin'];
    final token = saved?['token'];
    if (origin == null || token == null) {
      go(Stage.connect);
      return;
    }
    if (saved?['profile'] is Json && saved?['features'] is List) {
      final local = Session(
        origin!,
        token,
        saved!['profile'],
        Set<String>.from(saved['features']),
      );
      if (local.profile['household']?['instance_key'] ==
              saved['instance_key'] &&
          api.cacheFor(local) != null) {
        session = local;
        go(Stage.home);
        final seq = generation;
        try {
          final fresh = await api.restore(origin!, token);
          if (!mounted || seq != generation || session?.token != token) return;
          if (!setEquals(fresh.features, local.features)) {
            Navigator.of(context).popUntil((r) => r.isFirst);
            generation++;
          }
          session = fresh;
        } on AccountError catch (e) {
          if (!mounted || seq != generation) return;
          if (e.status == 401 || e.status == 403) {
            await clear();
            return;
          }
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('暂时无法连接，正在显示本机缓存')));
        }
        return;
      }
    }
    session = await api.restore(origin!, token);
    go(Stage.home);
  });

  Future<void> clear() async {
    generation++;
    checking = null;
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    if (session != null) {
      knownName = session!.household;
      knownOrigin = origin;
    }
    session = null;
    loadStyle();
    go(Stage.login);
    await api.remember(origin!);
    await api.forgetCaches();
  }

  Future<void> openInvite([String initial = '']) async {
    if (busy) return;
    final result = await showModalBottomSheet<CheckedInvite>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Theme(
        data: RecipeStyle.theme(appearance),
        child: InvitationSheet(
          api,
          ref.read(probeProvider),
          origin ?? defaultServer,
          initial,
        ),
      ),
    );
    if (!mounted || result == null) return;
    source = stage;
    priorOrigin = origin;
    priorUser = username.text;
    origin = result.link.origin;
    inviteToken = result.link.token;
    family = result.family;
    go(Stage.join);
  }

  Future<void> scan() async {
    final value = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            Theme(data: RecipeStyle.theme(appearance), child: const ScanPage()),
      ),
    );
    if (mounted && value != null) await openInvite(value);
  }

  Future<void> special(String raw) async {
    FocusScope.of(context).unfocus();
    final invite = parseInvitation(raw);
    final address = endpoint(
      Uri.tryParse(raw)?.removeFragment().toString() ?? '',
    )?.origin;
    final reset = address != null && resetToken(raw, address) != null;
    if (invite == null && !reset) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请检查链接是否完整')));
      return;
    }
    if (!await confirmNote(
          context,
          title: reset ? '发现密码重置链接' : '发现餐桌邀请',
          explanation: '来自 $address\n请核对服务器地址。',
          action: reset ? '重置密码' : '使用邀请',
          keep: '取消',
        ) ||
        !mounted) {
      return;
    }
    if (!reset) {
      await openInvite(raw);
      return;
    }
    if ((origin ?? defaultServer).isNotEmpty &&
        address != (origin ?? defaultServer)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先连接发出重置链接的服务器')));
      return;
    }
    priorOrigin = origin;
    source = Stage.connect;
    origin = address;
    go(Stage.reset);
    link.text = raw;
  }

  void fail(TextEditingController target, String message) {
    setState(() {
      error = message;
      invalid = target;
    });
  }

  Future<void> back() async {
    if (busy) return;
    if (stage == Stage.create) {
      go(Stage.setup);
      return;
    }
    if (stage == Stage.setup &&
        (code.text.isNotEmpty ||
            name.text.isNotEmpty ||
            zone.text != 'Asia/Shanghai')) {
      if (!await confirmNote(
            context,
            title: '放弃创建餐桌？',
            explanation: '本次填写的初始化资料将被清除。',
            action: '放弃创建',
          ) ||
          !mounted) {
        return;
      }
    }
    if (stage == Stage.join || stage == Stage.reset) {
      final joined = stage == Stage.join;
      origin = priorOrigin;
      go(source);
      if (joined && source == Stage.login) username.text = priorUser ?? '';
    } else {
      go(Stage.connect);
    }
  }

  void next() {
    if (code.text.trim().isEmpty) return fail(code, '请输入部署者提供的初始化码');
    if (name.text.trim().isEmpty || name.text.trim().runes.length > 100) {
      return fail(name, '餐桌名称需要 1～100 个字符');
    }
    go(Stage.create);
  }

  Future<void> chooseZone() async {
    zones.initializeTimeZones();
    final all = tz.timeZoneDatabase.locations.keys.toList()..sort();
    var search = '';
    final selection = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (_, update) {
          final items = all
              .where((item) => item.toLowerCase().contains(search))
              .toList();
          return SheetFrame(
            header: const SheetTitle('家庭时区'),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索时区，如 Shanghai',
                  ),
                  onChanged: (v) =>
                      update(() => search = v.trim().toLowerCase()),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(items[i]),
                      selected: zone.text == items[i],
                      onTap: () => Navigator.pop(ctx, items[i]),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted && selection != null) setState(() => zone.text = selection);
  }

  void validate() {
    if (busy) return;
    if (stage == Stage.reset) {
      if (resetToken(link.text, origin!) == null) {
        return fail(link, '请使用当前服务器发出的完整重置链接');
      }
    } else if (username.text.trim().isEmpty ||
        username.text.trim().runes.length > 40) {
      return fail(username, '用户名需要 1～40 个字符');
    }
    if (password.text.isEmpty) return fail(password, '请输入密码');
    if (stage != Stage.login) {
      if (password.text.runes.length < 12 || password.text.runes.length > 128) {
        return fail(password, '密码需要 12～128 个字符');
      }
      if (confirm.text != password.text) return fail(confirm, '两次输入的密码不一致');
    }
    if (stage == Stage.reset) {
      consume();
    } else {
      submit();
    }
  }

  Future<void> submit() => run(() async {
    if (username.text.trim().isEmpty || password.text.isEmpty) {
      throw const AccountError('请输入用户名和密码');
    }
    if (stage != Stage.login && password.text.runes.length < 12) {
      throw const AccountError('密码至少需要 12 个字符');
    }
    final data = <String, dynamic>{
      'username': username.text.trim(),
      'password': password.text,
    };
    var path = 'sessions';
    if (stage == Stage.create) {
      path = 'bootstrap';
      data.addAll({
        'household_name': name.text.trim(),
        'timezone': zone.text.trim(),
        'bootstrap_code': code.text.trim(),
      });
    } else if (stage == Stage.join) {
      path = 'invitations/redeem';
      data['token'] = inviteToken!;
    }
    session = await api.authenticate(origin!, path, data);
    go(Stage.home);
  });

  Future<void> issue() => run(() async {
    final current = generation;
    final result = await api.call(
      origin!,
      'admin/invitations',
      session: session,
    );
    if (!mounted || current != generation) return;
    issued = '$origin/#invite=${result["token"]}';
    expiry = DateTime.parse(result['grant']['expires_at'])
        .toLocal()
        .toString()
        .substring(0, 16);
  });

  Future<void> consume() => run(() async {
    final token = resetToken(link.text, origin!);
    if (token == null) throw const AccountError('请使用当前服务器发出的完整重置链接');
    if (password.text.runes.length < 12 || password.text.runes.length > 128) {
      throw const AccountError('新密码需要 12～128 个字符');
    }
    await api.call(
      origin!,
      'password-resets/consume',
      data: {'token': token, 'new_password': password.text},
    );
    await clear();
    if (mounted) setState(() => loginNotice = '密码已重置，请重新登录');
  });

  Future<void> settings([
    ReadingOptions? display,
    ValueChanged<ReadingOptions>? change,
    int draftCount = 0,
    VoidCallback? reviewDraft,
  ]) async {
    final current = generation;
    final active = session!;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          familyOnly:
              display == null &&
              active.features.contains('wishes') &&
              active.admin,
          draftCount: draftCount,
          reviewDraft: reviewDraft,
          passwordFinished: (success) async {
            if (!mounted || generation != current) return;
            final login = session!.profile['member']['username'] as String?;
            await clear();
            if (!mounted || stage != Stage.login) return;
            setState(() {
              username.text = login ?? '';
              loginNotice = success ? '密码已修改，请使用新密码重新登录' : '登录已失效，请重新登录并核对修改结果';
            });
          },
          display: display,
          onDisplayChanged: change,
          api: api,
          session: active,
          onExpired: () async {
            if (mounted && generation == current) await clear();
          },
          onUpdate: (s) {
            if (mounted && generation == current && session != null) {
              setState(() {
                session = s;
                api.storeProfile(s).catchError((Object _) {});
                issued = null;
              });
            }
          },
        ),
      ),
    );
  }

  Future<void> logout() => run(() async {
    await api.call(
      origin!,
      'sessions/current',
      session: session,
      method: 'DELETE',
    );
    await clear();
  });

  Widget field(
    String label,
    TextEditingController c,
    String icon,
    IconData fallback, {
    bool secret = false,
    bool paste = false,
    bool last = false,
    List<String>? fills,
  }) => EntryField(
    label,
    c,
    PenIcon(icon, fallback, size: 21),
    key: ObjectKey(c),
    secret: secret,
    paste: paste,
    submit: last ? validate : null,
    fills: fills,
    error: invalid == c ? error : null,
    changed: (value) {
      if (c == link) {
        final url = sharedLink(value);
        if (url != null && url != value) link.text = url;
      }
      if (invalid == null ||
          invalid == c ||
          invalid == confirm && c == password) {
        setState(() {
          error = null;
          invalid = null;
        });
      }
    },
  );
  Widget entry() {
    if (stage == Stage.connect) {
      return ConnectPage(
        initialAddress: origin,
        onScan: scan,
        onPaste: openInvite,
        special: special,
        blocked: busy,
        onConnected: (address, empty) async {
          if (busy) return;
          setState(() => busy = true);
          try {
            final saved = await api.saved();
            if (saved?['token'] == null) await api.remember(address);
          } catch (_) {
            /* A transient preference error must not prevent login. */
          }
          if (!mounted) return;
          busy = false;
          origin = address;
          go(empty ? Stage.setup : Stage.login);
        },
      );
    }
    final login = stage == Stage.login,
        reset = stage == Stage.reset,
        restorePage = stage == Stage.restore,
        setup = stage == Stage.setup,
        joining = stage == Stage.join;
    final title = switch (stage) {
      Stage.restore => busy ? '恢复登录' : '重新连接餐桌',
      Stage.setup => '创建我们的餐桌',
      Stage.create => '创建管理员账号',
      Stage.login => '欢迎回来',
      Stage.join => '加入餐桌',
      Stage.reset => '重置密码',
      _ => '',
    };
    final button = switch (stage) {
      Stage.join => '创建账号并加入',
      Stage.reset => '确认重置密码',
      Stage.create => '创建餐桌',
      _ => '登录',
    };
    return PopScope(
      canPop: restorePage && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) back();
      },
      child: EntryFrame(
        title,
        [
          if (loginNotice != null)
            entryNote(loginNotice!, success: !loginNotice!.contains('失效')),
          if (restorePage) ...[
            if (!busy) ...[
              EntryAction('重新连接', restore),
              TextButton(
                onPressed: () => go(Stage.connect),
                child: const Text('切换服务器'),
              ),
            ] else
              const Center(child: CircularProgressIndicator()),
          ] else if (setup) ...[
            const Text('第 1 步 · 设置餐桌', textAlign: TextAlign.center),
            field('初始化码', code, 'lock', Icons.key, secret: true, paste: true),
            const Text('由服务器部署者提供', style: TextStyle(fontSize: 13)),
            field('餐桌名称', name, 'bowl', Icons.restaurant),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const PenIcon('clock', Icons.schedule),
              title: const Text('家庭时区'),
              subtitle: Text(
                zone.text == 'Asia/Shanghai' ? '中国标准时间（UTC+8）' : zone.text,
              ),
              trailing: const Text('更改'),
              onTap: chooseZone,
            ),
            EntryAction('下一步', next, arrow: true),
          ] else ...[
            if (stage == Stage.create)
              Text('第 2 步 · ${name.text.trim()}', textAlign: TextAlign.center),
            AbsorbPointer(
              absorbing: busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (reset) ...[
                    const Text('请向餐桌管理员索取一次性重置链接。'),
                    const ExpansionTile(
                      title: Text('管理员如何找回密码？'),
                      children: [Text('请在服务器终端使用管理员密码重置工具。')],
                    ),
                    field(
                      '重置链接',
                      link,
                      'link',
                      Icons.link,
                      secret: true,
                      paste: true,
                    ),
                  ] else
                    field(
                      '用户名',
                      username,
                      'profile',
                      Icons.person_outline,
                      fills: const [AutofillHints.username],
                    ),
                  field(
                    login
                        ? '密码'
                        : reset
                        ? '新密码'
                        : '设置密码',
                    password,
                    'lock',
                    Icons.lock_outline,
                    secret: true,
                    last: login,
                    fills: [
                      login
                          ? AutofillHints.password
                          : AutofillHints.newPassword,
                    ],
                  ),
                  if (!login) ...[
                    if (invalid != password)
                      const Text('至少 12 个字符', style: TextStyle(fontSize: 13)),
                    field(
                      '确认密码',
                      confirm,
                      'lock',
                      Icons.lock_outline,
                      secret: true,
                      last: true,
                    ),
                  ],
                  if (error != null && invalid == null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          error!,
                          style: const TextStyle(color: rust),
                        ),
                      ),
                    ),
                  if (login)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {
                          priorOrigin = origin;
                          source = stage;
                          go(Stage.reset);
                        },
                        child: const Text('忘记密码？'),
                      ),
                    ),
                  EntryAction(
                    busy ? (login ? '登录中…' : '提交中…') : button,
                    validate,
                    loading: busy,
                  ),
                  if (login)
                    TextButton(
                      onPressed: openInvite,
                      child: const Text('使用邀请'),
                    ),
                  if (joining)
                    TextButton(
                      onPressed: () {
                        knownOrigin = origin;
                        knownName = family;
                        go(Stage.login);
                      },
                      child: const Text('已有账号，去登录'),
                    ),
                ],
              ),
            ),
          ],
          if (restorePage && error != null) entryNote(error!),
        ],
        back: restorePage ? null : back,
        full: login,
        invitation: joining,
        table: joining
            ? family
            : login && knownOrigin == origin
            ? knownName
            : null,
        server: origin == null ? null : hostLabel(origin!),
      ),
    );
  }

  Widget primary(String text, VoidCallback action) =>
      EntryAction(text, busy ? null : action);
  @override
  Widget build(BuildContext context) {
    if (stage != Stage.home) {
      return Theme(data: RecipeStyle.theme(appearance), child: entry());
    }
    final panel = Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Brand(width: 120),
                PaperTitle(session!.household),
                const SizedBox(height: 18),
                Text(
                  '${session!.nickname} · ${session!.admin ? "管理员" : "家庭成员"}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18),
                ),
                if (!session!.features.contains('wishes') || session!.admin)
                  TextButton(
                    onPressed: settings,
                    child: Text(
                      session!.features.contains('wishes') ? '餐桌管理' : '账号与设置',
                    ),
                  ),
                if (session!.admin && issued == null) primary('邀请加入餐桌', issue),
                if (issued != null) ...[
                  const SizedBox(height: 18),
                  Center(
                    child: QrImageView(
                      data: issued!,
                      size: 210,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  Text('仅限一人使用，$expiry 前有效', textAlign: TextAlign.center),
                  primary(
                    '复制邀请链接',
                    () => run(() async {
                      await Clipboard.setData(ClipboardData(text: issued!));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制邀请链接')),
                        );
                      }
                    }),
                  ),
                  TextButton(
                    onPressed: () => setState(() => issued = null),
                    child: const Text('收起邀请'),
                  ),
                ],
                if (!session!.features.contains('wishes'))
                  TextButton(onPressed: logout, child: const Text('退出登录')),

                if (busy) const LinearProgressIndicator(),
                if (error != null) entryNote(error!),
              ],
            ),
          ),
        ),
      ),
    );
    final current = generation;
    final active = session!;
    return RecipeLibrary(
      key: ValueKey(current),
      onVerify: () => verify(active),
      session: session!,
      api: api,
      account: panel,
      onProfile: settings,
      onHousehold: (household) {
        if (!mounted || generation != current || session == null) return;
        final s = session!;
        final updated = Session(s.origin, s.token, {
          ...s.profile,
          'household': household,
        }, s.features);
        setState(() {
          session = updated;
          issued = null;
        });
        api.storeProfile(updated).catchError((Object _) {});
      },
      onExpired: () async {
        if (mounted && current == generation) await clear();
      },
    );
  }
}
