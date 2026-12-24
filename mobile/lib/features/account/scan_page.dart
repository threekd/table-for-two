import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('扫描邀请二维码')),
    body: MobileScanner(
      errorBuilder: (context, error) =>
          const Center(child: Text('无法使用相机，请返回并粘贴邀请链接。')),
      onDetect: (capture) {
        if (done || !mounted) return;
        for (final code in capture.barcodes) {
          if (code.rawValue != null) {
            done = true;
            Navigator.pop(context, code.rawValue);
            return;
          }
        }
      },
    ),
  );
}
