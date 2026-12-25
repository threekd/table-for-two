import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/bowls.dart';
import 'discovery.dart';

class ConnectPage extends ConsumerStatefulWidget {
  final String? initialAddress;
  final void Function(String origin, bool empty)? onConnected;
  final VoidCallback? onScan;
  final VoidCallback? onPaste;
  const ConnectPage({
    super.key,
    this.initialAddress,
    this.onConnected,
    this.onScan,
    this.onPaste,
  });
  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  late final address = TextEditingController(
    text:
        widget.initialAddress ??
        (kDebugMode
            ? 'http://127.0.0.1:8000'
            : const String.fromEnvironment('TFT_SERVER_URL')),
  );
  ConnectionStatus? status;
  String? error;
  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> connect() async {
    if (status == ConnectionStatus.checking) return;
    FocusScope.of(context).unfocus();
    final uri = endpoint(address.text);
    if (uri == null) {
      setState(() {
        error = '请输入完整的 HTTPS 服务器地址';
        status = null;
      });
      return;
    }
    setState(() {
      status = ConnectionStatus.checking;
      error = null;
    });
    final result = await ref.read(probeProvider)(uri);
    if (!mounted) return;
    setState(() => status = result);
    if (result == ConnectionStatus.empty || result == ConnectionStatus.ready) {
      widget.onConnected?.call(uri.origin, result == ConnectionStatus.empty);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = status == ConnectionStatus.checking;
    final connected =
        status == ConnectionStatus.empty || status == ConnectionStatus.ready;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 36),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 410),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: CustomPaint(size: Size(205, 120), painter: Bowls()),
                  ),
                  const Text(
                    'Table for Two',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 26,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 36),
                  const Text(
                    '连接到餐桌',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      decoration: TextDecoration.underline,
                      decorationColor: Color(0xffffdc8a),
                      decorationThickness: 5,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (widget.onScan != null) ...[
                    OutlinedButton.icon(
                      onPressed: busy ? null : widget.onScan,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('扫描邀请二维码'),
                    ),
                    TextButton(
                      onPressed: busy ? null : widget.onPaste,
                      child: const Text('粘贴邀请链接'),
                    ),
                    const SizedBox(height: 18),
                  ],
                  TextField(
                    controller: address,
                    enabled: !busy,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    onChanged: (_) => setState(() {
                      error = null;
                      status = null;
                    }),
                    onSubmitted: (_) => connect(),
                    decoration: InputDecoration(
                      labelText: '服务器地址',
                      hintText: 'https://food.example.com',
                      errorText: error,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: busy ? null : connect,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        busy
                            ? '连接中…'
                            : connected
                            ? '重新检查'
                            : status == null
                            ? '连接服务器'
                            : '重试连接',
                        style: const TextStyle(fontSize: 17),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      status?.message ?? '',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: connected
                            ? const Color(0xff396743)
                            : const Color(0xff913721),
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
