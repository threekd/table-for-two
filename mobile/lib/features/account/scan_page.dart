import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../design/recipe_style.dart';
import 'account_api.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final camera = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  bool done = false, picking = false;
  String? message;
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  void accept(BarcodeCapture? capture, {bool photo = false}) {
    if (!mounted ||
        done ||
        (!photo && picking) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final values = {
      for (final b in capture?.barcodes ?? <Barcode>[])
        if (parseInvitation(b.rawValue ?? '') != null) b.rawValue!,
    };
    if (values.length != 1) {
      final text = values.isEmpty ? '未识别到餐桌邀请二维码' : '请只选择一个邀请二维码';
      if (message != text) setState(() => message = text);
      return;
    }
    done = true;
    Navigator.pop(context, values.single);
  }

  Future<void> gallery() async {
    if (picking || done) return;
    picking = true;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file != null && mounted) {
        accept(
          await camera.analyzeImage(file.path, formats: [BarcodeFormat.qrCode]),
          photo: true,
        );
      }
    } catch (_) {
      if (mounted) setState(() => message = '无法读取二维码，请重新选择或粘贴链接');
    } finally {
      picking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const PaperTitle('扫描邀请二维码')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: camera,
                  onDetect: accept,
                  errorBuilder: (_, error) => Paper(
                    Center(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            const Brand(face: 4, width: 110),
                            const PaperTitle('暂时无法扫码'),
                            const Text('请检查相机权限，或从相册选择二维码'),
                            if (Platform.isAndroid)
                              TextButton(
                                onPressed: () =>
                                    const MethodChannel('table_for_two/camera')
                                        .invokeMethod<void>('settings'),
                                child: const Text('前往系统设置'),
                              ),
                            TextButton(
                              onPressed: () async {
                                try {
                                  await camera.start();
                                } on Exception {
                                  if (mounted) {
                                    setState(() => message = '相机不可用');
                                  }
                                }
                              },
                              child: const Text('重新尝试'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder(
                  valueListenable: camera,
                  builder: (_, state, _) {
                    if (!state.isRunning || state.error != null) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: FractionallySizedBox(
                              widthFactor: .7,
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2,
                                    ),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const ColoredBox(
                          color: Colors.black54,
                          child: Text(
                            ' 将邀请二维码放入框内 ',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                        if (state.torchState != TorchState.unavailable)
                          IconButton.filled(
                            tooltip: '手电筒',
                            onPressed: camera.toggleTorch,
                            icon: Icon(
                              state.torchState == TorchState.on
                                  ? Icons.flashlight_on
                                  : Icons.flashlight_off,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          if (message != null) Text(message!, textAlign: TextAlign.center),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(onPressed: gallery, child: const Text('从相册选择')),
              TextButton(
                onPressed: () {
                  done = true;
                  Navigator.pop(context, '');
                },
                child: const Text('粘贴邀请链接'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
