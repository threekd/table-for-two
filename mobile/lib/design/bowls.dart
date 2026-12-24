import 'package:material_ui/material_ui.dart';

class Bowls extends CustomPainter {
  const Bowls();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200);
    const ink = Color(0xff48291f);
    final paint = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    void shape(Path path, Color fill) {
      canvas.drawPath(
        path,
        paint
          ..color = fill
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        path,
        paint
          ..color = ink
          ..style = PaintingStyle.stroke,
      );
    }

    canvas.drawOval(
      const Rect.fromLTWH(10, 100, 180, 16),
      paint..color = const Color(0xffffe4a1),
    );
    shape(
      Path()
        ..moveTo(100, 32)
        ..cubicTo(62, 4, 95, 1, 100, 15)
        ..cubicTo(111, -3, 135, 9, 100, 32)
        ..close(),
      const Color(0xffff8d83),
    );
    for (final x in [4.0, 102.0]) {
      canvas.save();
      canvas.translate(x, 0);
      for (final i in [35.0, 51.0]) {
        canvas.drawPath(
          Path()
            ..moveTo(i, 26)
            ..cubicTo(i - 7, 18, i + 6, 16, i, 9),
          paint..color = const Color(0xffb87144),
        );
      }
      shape(
        Path()
          ..moveTo(3, 60)
          ..quadraticBezierTo(4, 48, 15, 48)
          ..quadraticBezierTo(18, 36, 31, 40)
          ..quadraticBezierTo(38, 28, 50, 36)
          ..quadraticBezierTo(63, 28, 68, 42)
          ..quadraticBezierTo(80, 38, 82, 50)
          ..quadraticBezierTo(92, 50, 89, 60)
          ..close(),
        const Color(0xfffffdf6),
      );
      shape(
        Path()
          ..moveTo(3, 60)
          ..lineTo(89, 60)
          ..quadraticBezierTo(86, 87, 63, 97)
          ..lineTo(63, 103)
          ..quadraticBezierTo(46, 110, 29, 103)
          ..lineTo(29, 97)
          ..quadraticBezierTo(6, 87, 3, 60)
          ..close(),
        const Color(0xfffff9ef),
      );
      canvas.drawPath(
        Path()
          ..moveTo(27, 75)
          ..relativeQuadraticBezierTo(4, -7, 9, 0)
          ..moveTo(56, 75)
          ..relativeQuadraticBezierTo(4, -7, 9, 0)
          ..moveTo(41, 78)
          ..relativeQuadraticBezierTo(5, 7, 10, 0),
        paint,
      );
      for (final i in [21.0, 71.0]) {
        canvas.drawCircle(
          Offset(i, 78),
          4,
          paint
            ..style = PaintingStyle.fill
            ..color = const Color(0xffffb29f),
        );
      }
      canvas.drawPath(
        Path()
          ..moveTo(40, 95)
          ..relativeLineTo(-4, -4)
          ..moveTo(46, 95)
          ..relativeLineTo(0, -6)
          ..moveTo(52, 95)
          ..relativeLineTo(4, -4),
        paint
          ..style = PaintingStyle.stroke
          ..color = x < 50 ? const Color(0xff80a7bb) : const Color(0xffe58f95),
      );
      canvas.restore();
      paint.style = PaintingStyle.stroke;
    }
  }

  @override
  bool shouldRepaint(Bowls oldDelegate) => false;
}
