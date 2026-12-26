import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import '../../design/feedback.dart';
import 'entry_ui.dart';
import 'discovery.dart';

const defaultServer = kDebugMode
    ? 'http://127.0.0.1:8000'
    : String.fromEnvironment('TFT_SERVER_URL');
String normalized(String raw) {
  final s = raw.trim();
  return s.isEmpty || s.contains('://') ? s : 'https://$s';
}

String? sharedLink(String text) {
  final links = RegExp(
    r"""https?://[^\s<>"'，。；、）】]+""",
    caseSensitive: false,
  ).allMatches(text).toList();
  return links.length == 1 ? links.single.group(0) : null;
}

String? addressError(String raw) {
  final value = normalized(raw);
  if (value.isEmpty) return '请输入服务器地址';
  if (endpoint(value) != null) return null;
  final u = Uri.tryParse(value);
  if (u != null && u.userInfo.isNotEmpty) return '请移除地址中的用户名和密码';
  if (u?.scheme == 'http') return '请使用 HTTPS 服务器地址';
  if (u != null && u.hasPort && (u.port < 1 || u.port > 65535)) {
    return '请检查服务器端口';
  }
  if (u != null && u.path.isNotEmpty && u.path != '/') return '请填写服务器根地址';
  return '请检查服务器地址格式';
}

class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({
    super.key,
    this.initialAddress,
    this.onConnected,
    this.onScan,
    this.onPaste,
    this.special,
    this.blocked = false,
  });
  final String? initialAddress;
  final void Function(String origin, bool empty)? onConnected;
  final VoidCallback? onScan, onPaste;
  final ValueChanged<String>? special;
  final bool blocked;
  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  late final initial = widget.initialAddress ?? defaultServer;
  late final address = TextEditingController(text: initial);
  ConnectionStatus? status;
  String? error;
  int sequence = 0, elapsed = 0;
  DateTime? start;
  Timer? slow;
  bool get busy => status == ConnectionStatus.checking;
  @override
  void dispose() {
    slow?.cancel();
    address.dispose();
    super.dispose();
  }

  void cancel() {
    sequence++;
    slow?.cancel();
    ref.invalidate(probeProvider);
    setState(() => status = null);
  }

  void change(String raw) {
    setState(() {
      error = null;
      status = null;
    });
    if (raw.contains('#invite=') || raw.contains('#reset=')) {
      final link = sharedLink(raw);
      address.text = initial;
      if (link == null || widget.special == null) {
        setState(() => error = '请只粘贴一条完整链接');
        return;
      }
      widget.special!(link);
    }
  }

  Future<void> connect() async {
    if (busy || widget.blocked) return;
    FocusScope.of(context).unfocus();
    final uri = endpoint(normalized(address.text));
    if (uri == null) {
      setState(() => error = addressError(address.text));
      return;
    }
    address.text = uri.origin;
    final id = ++sequence;
    start = DateTime.now();
    setState(() {
      error = null;
      elapsed = 0;
      status = ConnectionStatus.checking;
    });
    void schedule(int delay, int after) {
      slow = Timer(Duration(milliseconds: delay - after), () {
        if (!mounted || sequence != id) return;
        setState(() => elapsed = delay);
        if (delay < 8000) schedule(delay == 300 ? 3000 : 8000, delay);
      });
    }

    schedule(300, 0);
    var result = ConnectionStatus.failed;
    try {
      result = await ref.read(probeProvider)(uri);
    } on Exception {
      result = ConnectionStatus.failed;
    }
    if (!mounted || id != sequence) return;
    slow?.cancel();
    setState(() {
      status = result;
      elapsed = DateTime.now().difference(start!).inMilliseconds;
    });
    if (result == ConnectionStatus.ready || result == ConnectionStatus.empty) {
      widget.onConnected?.call(uri.origin, result == ConnectionStatus.empty);
    }
  }

  Future<void> details() async {
    var report =
        '服务器  ${hostLabel(address.text)}\n${status!.message}\n请求时间  $start\n耗时  $elapsed ms';
    try {
      final version = await const MethodChannel('table_for_two/updates')
          .invokeMapMethod('version');
      report += '\n应用版本  ${version?["name"]}';
    } on Exception {
      /* Other platforms may not provide version information. */
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SheetFrame(
        header: const SheetTitle('连接详情'),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(report),
              EntryAction('复制详情', () async {
                await Clipboard.setData(ClipboardData(text: report));
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('已复制连接详情')));
                }
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final empty = address.text.trim().isEmpty && widget.onScan != null;
    final failed =
        status != null &&
        !busy &&
        status != ConnectionStatus.ready &&
        status != ConnectionStatus.empty;
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && busy) cancel();
      },
      child: AbsorbPointer(
        absorbing: widget.blocked,
        child: EntryFrame(
          '连接到餐桌',
          [
            if (widget.onScan != null) ...[
              EntryAction(
                '扫描邀请二维码',
                busy ? null : widget.onScan,
                outline: !empty,
                icon: const PenIcon('scan', Icons.qr_code_scanner),
              ),
              TextButton(
                onPressed: busy ? null : widget.onPaste,
                child: const Text('粘贴邀请链接'),
              ),
              const Row(
                children: [
                  Expanded(child: PaperRule()),
                  Text('   或   '),
                  Expanded(child: PaperRule()),
                ],
              ),
            ],
            AbsorbPointer(
              absorbing: busy,
              child: EntryField(
                '服务器地址',
                address,
                const PenIcon('server', Icons.dns_outlined),
                url: true,
                changed: change,
                submit: connect,
                error: error,
                hint: 'https://food.example.com',
              ),
            ),
            if (initial.isNotEmpty && address.text != initial && !busy)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    address.text = initial;
                    change(initial);
                  },
                  child: const Text('恢复默认地址'),
                ),
              ),
            if (failed) entryNote(status!.message),
            EntryAction(
              busy
                  ? '连接中…'
                  : failed
                  ? '重试连接'
                  : '连接服务器',
              busy ? null : connect,
              outline: empty,
              loading: busy && elapsed >= 300,
              arrow: !busy && !failed,
              icon: failed ? const PenIcon('refresh', Icons.refresh) : null,
            ),
            if (failed)
              TextButton(onPressed: details, child: const Text('查看详情')),
            if (busy && elapsed >= 3000)
              const Center(child: Text('正在等待服务器响应…')),
            if (busy && elapsed >= 8000)
              TextButton(onPressed: cancel, child: const Text('取消连接')),
            if (widget.onConnected == null &&
                status != null &&
                !busy &&
                !failed)
              Text(status!.message),
          ],
          full: true,
          face: failed ? 4 : 1,
        ),
      ),
    );
  }
}
