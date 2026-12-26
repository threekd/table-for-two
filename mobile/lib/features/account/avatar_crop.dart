part of 'settings_page.dart';

typedef _CropState = ({int turns, double zoom, Offset offset});
typedef _CropResult = ({Uint8List bytes, _CropState state});

class _Crop extends StatefulWidget {
  const _Crop(this.raw, this.initial);
  final Uint8List raw;
  final _CropState? initial;
  @override
  State<_Crop> createState() => _CropPageState();
}

class _CropPageState extends State<_Crop> {
  ui.Image? photo;
  bool failed = false;
  late int turns = widget.initial?.turns ?? 0;
  late double zoom = widget.initial?.zoom ?? 1;
  late Offset offset = widget.initial?.offset ?? Offset.zero;
  Offset anchor = Offset.zero;
  double original = 1;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    decode();
  }

  Future<void> decode() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.raw);
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        setState(() => photo = frame.image);
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    photo?.dispose();
    super.dispose();
  }

  Future<void> done() async {
    setState(() => saving = true);
    try {
      final rec = ui.PictureRecorder();
      _PhotoPainter(
        photo!,
        turns,
        zoom,
        offset,
        false,
      ).paint(Canvas(rec), const Size.square(512));
      final picture = rec.endRecording();
      final result = await picture.toImage(512, 512);
      picture.dispose();
      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      result.dispose();
      if (mounted) {
        Navigator.pop<_CropResult>(context, (
          bytes: data!.buffer.asUint8List(),
          state: (turns: turns, zoom: zoom, offset: offset),
        ));
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leadingWidth: 74,
      leading: TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      title: const PaperTitle('裁剪头像'),
      centerTitle: true,
      actions: [
        TextButton(
          onPressed: saving || failed || photo == null ? null : done,
          child: const Text('完成'),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: failed
                ? const Center(child: Text('无法处理照片，请返回重新选择'))
                : photo == null
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(
                    builder: (ctx, c) {
                      final side = c.biggest.shortestSide * .92;
                      Offset at(Offset pt) =>
                          (pt - c.biggest.center(Offset.zero)) / side;
                      return GestureDetector(
                        onScaleStart: (d) {
                          original = zoom;
                          anchor = (at(d.localFocalPoint) - offset) / zoom;
                        },
                        onScaleUpdate: (d) => setState(() {
                          zoom = (original * d.scale).clamp(1.0, 6.0);
                          final v = at(d.localFocalPoint) - anchor * zoom;
                          final im = photo!;
                          double bound(double pos, int axis) {
                            final m =
                                (axis * zoom / math.min(im.width, im.height) -
                                    1) /
                                2;
                            return pos.clamp(-m, m);
                          }

                          offset = Offset(
                            bound(v.dx, turns.isOdd ? im.height : im.width),
                            bound(v.dy, turns.isOdd ? im.width : im.height),
                          );
                        }),
                        child: CustomPaint(
                          size: c.biggest,
                          painter: _PhotoPainter(
                            photo!,
                            turns,
                            zoom,
                            offset,
                            true,
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('拖动或双指缩放调整头像'),
          ),
          Wrap(
            spacing: 20,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  turns = (turns + 1) % 4;
                  offset = Offset(-offset.dy, offset.dx);
                }),
                icon: const Icon(Icons.rotate_right),
                label: const Text('旋转'),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  turns = 0;
                  offset = Offset.zero;
                  zoom = 1;
                }),
                icon: const Icon(Icons.refresh),
                label: const Text('重置'),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    ),
  );
}

class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.image, this.turns, this.zoom, this.offset, this.mask);
  final ui.Image image;
  final int turns;
  final double zoom;
  final Offset offset;
  final bool mask;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final side = size.shortestSide * (mask ? 0.92 : 1);
    final scale = side * zoom / math.min(image.width, image.height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      center.dx + offset.dx * side,
      center.dy + offset.dy * side,
    );
    canvas.rotate(turns * math.pi / 2);
    canvas.scale(scale);
    canvas.drawImage(
      image,
      Offset(-image.width / 2, -image.height / 2),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
    if (mask) {
      final circle = Rect.fromCircle(center: center, radius: side / 2);
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addOval(circle),
        Paint()..color = Colors.black54,
      );
      canvas.drawOval(
        circle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_PhotoPainter old) => true;
}
