import 'package:material_ui/material_ui.dart';

enum Appearance {
  journal('便签手账'),
  minimal('现代极简');

  final String label;
  const Appearance(this.label);
}

@immutable
class RecipeStyle extends ThemeExtension<RecipeStyle> {
  final bool painted;
  final Color paper, ink, muted, accent, marker, portion, rule;
  final String? font;
  const RecipeStyle({
    required this.painted,
    required this.paper,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.marker,
    required this.portion,
    required this.rule,
    this.font,
  });
  static const journal = RecipeStyle(
    painted: true,
    paper: Color(0xfffff7f5),
    ink: Color(0xff3b2019),
    muted: Color(0xff775e56),
    accent: Color(0xffffd6d2),
    marker: Color(0xffffe695),
    portion: Color(0xffdaefc8),
    rule: Color(0xff997469),
    font: 'MaShanZheng',
  );
  static const minimal = RecipeStyle(
    painted: false,
    paper: Colors.white,
    ink: Color(0xff131313),
    muted: Color(0xff575757),
    accent: Color(0xffeeeeee),
    marker: Colors.transparent,
    portion: Color(0xffebebeb),
    rule: Color(0xffdedede),
  );
  static RecipeStyle of(BuildContext context) =>
      Theme.of(context).extension<RecipeStyle>() ?? journal;
  static ThemeData theme(Appearance choice) {
    final s = choice == Appearance.journal ? journal : minimal;
    return ThemeData(
      scaffoldBackgroundColor: s.paper,
      extensions: [s],
      colorScheme: ColorScheme.light(
        surface: s.paper,
        onSurface: s.ink,
        primary: s.ink,
        onPrimary: Colors.white,
        onSurfaceVariant: s.muted,
        secondaryContainer: s.accent,
      ),
      dividerColor: s.rule,
      appBarTheme: AppBarTheme(
        backgroundColor: s.paper,
        foregroundColor: s.ink,
        scrolledUnderElevation: 0,
      ),
    );
  }

  TextStyle heading(double size) => TextStyle(
    fontSize: size,
    fontFamily: font,
    fontWeight: painted ? FontWeight.normal : FontWeight.w700,
    color: ink,
    height: 1.24,
  );
  @override
  RecipeStyle copyWith({
    bool? painted,
    Color? paper,
    Color? ink,
    Color? muted,
    Color? accent,
    Color? marker,
    Color? portion,
    Color? rule,
    String? font,
  }) => RecipeStyle(
    painted: painted ?? this.painted,
    paper: paper ?? this.paper,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    accent: accent ?? this.accent,
    marker: marker ?? this.marker,
    portion: portion ?? this.portion,
    rule: rule ?? this.rule,
    font: font ?? this.font,
  );
  @override
  RecipeStyle lerp(RecipeStyle? other, double t) =>
      other == null || t < .5 ? this : other;
}

class Swash extends StatelessWidget {
  final Widget child;
  final Color color;
  final bool underline;
  const Swash({
    super.key,
    required this.color,
    required this.child,
    this.underline = false,
  });
  @override
  Widget build(BuildContext context) {
    final ink = RecipeStyle.of(context);
    return CustomPaint(
      painter: _Stroke(color, ink.painted, underline),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: underline ? 4 : 10,
          vertical: 4,
        ),
        child: child,
      ),
    );
  }
}

class _Stroke extends CustomPainter {
  final Color color;
  final bool brush, underline;
  const _Stroke(this.color, this.brush, this.underline);
  @override
  void paint(Canvas c, Size s) {
    if (!brush) {
      c.drawRect(Offset.zero & s, Paint()..color = color);
      return;
    }
    final w = s.width, h = s.height;
    final y = underline ? h * .7 : h * .09;
    for (var i = 0; i < 3; i++) {
      final p = Path()
        ..moveTo(1 + i * 1.8, h - 3 - i.toDouble())
        ..quadraticBezierTo(-3 + i * 2, y + 5, w * .13, y + 2 - i.toDouble())
        ..lineTo(w * .89, y - 1 + i * 1.1)
        ..quadraticBezierTo(w + 6 - i * 2, y, w - 1 - i.toDouble(), h - 6)
        ..quadraticBezierTo(w * .92, h + 1, w * .74, h - 3 + i.toDouble())
        ..lineTo(w * .08, h - i.toDouble())
        ..close();
      c.drawPath(p, Paint()..color = color.withValues(alpha: color.a * .47));
    }
  }

  @override
  bool shouldRepaint(_Stroke old) =>
      old.color != color || old.brush != brush || old.underline != underline;
}

class RecipeHeading extends StatelessWidget {
  final String text;
  const RecipeHeading(this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Swash(
        color: s.marker,
        underline: true,
        child: Text(text, style: s.heading(30)),
      ),
    );
  }
}

class PaperRule extends StatelessWidget {
  const PaperRule({super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 1),
    painter: _Rule(RecipeStyle.of(context)),
  );
}

class _Rule extends CustomPainter {
  final RecipeStyle style;
  const _Rule(this.style);
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = style.rule
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    if (!style.painted) {
      canvas.drawLine(Offset.zero, Offset(size.width, 0), pen);
      return;
    }
    for (double x = 0; x < size.width; x += 6) {
      final y = x % 5 * .12;
      canvas.drawLine(Offset(x, y), Offset(x + 1.15, y + .12), pen);
    }
  }

  @override
  bool shouldRepaint(_Rule old) => old.style != style;
}
