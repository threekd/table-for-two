import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../design/bowls.dart';
import '../recipes/library.dart';
import 'account_api.dart';
import 'connect_page.dart';
import 'discovery.dart';
import 'scan_page.dart';

enum Stage { restore, connect, create, login, paste, join, home }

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) restore();
    });
  }

  @override
  void dispose() {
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
    session = await api.restore(origin!, token);
    go(Stage.home);
  });

  Future<void> clear() async {
    session = null;
    go(Stage.login);
    await api.remember(origin!);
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
    final result = await api.call(
      origin!,
      'admin/invitations',
      session: session,
    );
    issued = '$origin/#invite=${result["token"]}';
    expiry = DateTime.parse(result['grant']['expires_at'])
        .toLocal()
        .toString()
        .substring(0, 16);
  });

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
                    const Center(
                      child: CustomPaint(size: Size(145, 84), painter: Bowls()),
                    ),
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
    return RecipeLibrary(
      session: session!,
      api: api,
      account: panel,
      onExpired: clear,
    );
  }
}
