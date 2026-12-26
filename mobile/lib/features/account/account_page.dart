import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../design/bowls.dart';
import '../recipes/appearance.dart';
import '../recipes/library.dart';
import 'account_api.dart';
import 'connect_page.dart';
import 'discovery.dart';
import 'scan_page.dart';
import 'settings_page.dart';

enum Stage { restore, connect, create, login, paste, join, reset, home }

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
  Stage stage = Stage.restore;
  bool busy = false;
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) restore();
    });
  }

  @override
  void dispose() {
    api.verifyWrite = null;
    for (final c in [code, name, zone, username, password, link]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on AccountError catch (e) {
      if (!mounted) return;
      if (e.status == 401 && (session != null || stage == Stage.restore)) {
        await clear();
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
    name.clear();
    zone.text = 'Asia/Shanghai';
    code.clear();
    password.clear();
    link.clear();
    username.clear();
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
    session = null;
    go(Stage.login);
    await api.remember(origin!);
    await api.forgetCaches();
  }

  Future<void> inspect(String raw) => run(() async {
    final parsed = parseInvitation(raw);
    if (parsed == null) throw const AccountError('邀请链接格式不正确');
    final state = await ref.read(probeProvider)(endpoint(parsed.origin)!);
    if (state != ConnectionStatus.ready) {
      throw AccountError(
        state == ConnectionStatus.empty ? '这张餐桌尚未创建' : state.message,
      );
    }
    final info = await api.call(
      parsed.origin,
      'invitations/inspect',
      data: {'token': parsed.token},
    );
    origin = parsed.origin;
    inviteToken = parsed.token;
    family = info['household_name'];
    go(Stage.join);
  });

  Future<void> scan() async {
    final raw = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    if (raw != null && mounted) {
      go(Stage.paste);
      await inspect(raw);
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
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('密码已重置，请重新登录')));
    }
  });

  Future<void> settings([
    ReadingOptions? display,
    ValueChanged<ReadingOptions>? change,
  ]) async {
    final current = generation;
    final active = session!;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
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

  Widget field(String label, TextEditingController c, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TextField(
          controller: c,
          obscureText: secret,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: label,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );

  Widget primary(String text, VoidCallback action) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: FilledButton(
      onPressed: busy ? null : action,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(text, style: const TextStyle(fontSize: 17)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (stage == Stage.connect) {
      return ConnectPage(
        initialAddress: origin,
        onScan: scan,
        onPaste: () => go(Stage.paste),
        onConnected: (address, empty) {
          origin = address;
          go(empty ? Stage.create : Stage.login);
        },
      );
    }
    final title = switch (stage) {
      Stage.restore => '恢复登录',
      Stage.create => '创建我们的餐桌',
      Stage.login => '欢迎回来',
      Stage.paste => '使用邀请',
      Stage.reset => '重置密码',
      Stage.join => '加入餐桌',
      Stage.home => session!.household,
      Stage.connect => '',
    };
    final panel = Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 410),
              child: AbsorbPointer(
                absorbing: busy,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: Brand(width: 145)),
                    const SizedBox(height: 15),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (origin != null && stage != Stage.paste)
                      Text(origin!, textAlign: TextAlign.center),
                    if (stage == Stage.restore && !busy) ...[
                      primary('重新连接', restore),
                      TextButton(
                        onPressed: () => go(Stage.connect),
                        child: const Text('切换服务器'),
                      ),
                    ],
                    if (stage == Stage.paste) ...[
                      field('邀请链接', link),
                      primary('检查邀请', () => inspect(link.text)),
                      TextButton(onPressed: scan, child: const Text('扫描邀请二维码')),
                    ],
                    if (stage == Stage.reset) ...[
                      const Text('请向管理员索取单次重置链接。管理员请在服务器终端重置。'),
                      field('重置链接', link, secret: true),
                      field('新密码（至少 12 个字符）', password, secret: true),
                      primary('确认重置密码', consume),
                      TextButton(
                        onPressed: () => go(Stage.login),
                        child: const Text('返回登录'),
                      ),
                    ],
                    if (stage == Stage.create) ...[
                      field('初始化码', code, secret: true),
                      field('餐桌名称', name),
                      field('家庭时区', zone),
                    ],
                    if (stage == Stage.join)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          '确认加入「$family」',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if ([
                      Stage.create,
                      Stage.login,
                      Stage.join,
                    ].contains(stage)) ...[
                      field('用户名', username),
                      field(
                        stage == Stage.login ? '密码' : '设置密码（至少 12 个字符）',
                        password,
                        secret: true,
                      ),
                      primary(
                        stage == Stage.login
                            ? '登录'
                            : stage == Stage.create
                            ? '创建餐桌'
                            : '创建账号并加入',
                        submit,
                      ),
                      if (stage == Stage.login)
                        TextButton(
                          onPressed: () => go(Stage.paste),
                          child: const Text('使用邀请'),
                        ),
                      if (stage == Stage.login)
                        TextButton(
                          onPressed: () => go(Stage.reset),
                          child: const Text('忘记密码'),
                        ),
                      if (stage == Stage.join)
                        TextButton(
                          onPressed: () => go(Stage.login),
                          child: const Text('已有账号，去登录'),
                        ),
                    ],
                    if (stage == Stage.home) ...[
                      const SizedBox(height: 18),
                      Text(
                        '${session!.nickname} · ${session!.admin ? "管理员" : "家庭成员"}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 18),
                      ),
                      TextButton(
                        onPressed: settings,
                        child: const Text('账号与设置'),
                      ),
                      if (session!.admin && issued == null)
                        primary('邀请加入餐桌', issue),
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
                            await Clipboard.setData(
                              ClipboardData(text: issued!),
                            );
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
                      TextButton(onPressed: logout, child: const Text('退出登录')),
                    ] else if (stage != Stage.restore)
                      TextButton(
                        onPressed: () => go(Stage.connect),
                        child: const Text('返回连接页'),
                      ),
                    if (busy) const LinearProgressIndicator(),
                    if (error != null)
                      Text(
                        error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xff9a3b27)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (stage != Stage.home) return panel;
    final current = generation;
    final active = session!;
    return RecipeLibrary(
      key: ValueKey(current),
      onVerify: () => verify(active),
      session: session!,
      api: api,
      account: panel,
      onProfile: settings,
      onExpired: () async {
        if (mounted && current == generation) await clear();
      },
    );
  }
}
