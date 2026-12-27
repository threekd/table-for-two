import 'art.dart';
export 'art.dart';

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
      dividerColor: s.rule.withValues(alpha: .32),
      iconTheme: IconThemeData(color: s.ink),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: s.ink,
        actionTextColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: s.painted ? const Color(0xfffffaf1) : s.paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: s.painted ? const Color(0xfffffaf1) : s.paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 4,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          textStyle: s.heading(18),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          side: BorderSide(color: s.ink),
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: s.paper,
        showDragHandle: true,
        dragHandleColor: s.muted.withValues(alpha: .45),
        dragHandleSize: const Size(36, 4),
        modalBarrierColor: const Color(0x7533221b),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: s.paper,
        selectedColor: s.accent,
        side: BorderSide(color: s.rule.withValues(alpha: .5)),
        shape: const StadiumBorder(),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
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
  final double? horizontalPadding;
  final int? brush;
  const Swash({
    this.brush,
    super.key,
    required this.color,
    required this.child,
    this.underline = false,
    this.horizontalPadding,
  });
  @override
  Widget build(BuildContext context) {
    final ink = RecipeStyle.of(context);
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding ?? (underline ? 4 : 8),
        vertical: 4,
      ),
      child: child,
    );
    if (color.a == 0) return content;
    if (!ink.painted) return ColoredBox(color: color, child: content);
    final label = child is Text ? (child as Text).data ?? '' : '';
    final variant = label.codeUnits.fold<int>(0, (v, i) => v + i) % 4;
    final id = underline
        ? 4 + variant
        : child is Column
        ? 12 + variant
        : 8 + variant;
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: FractionallySizedBox(
            heightFactor: underline ? 0.30 : 1,
            alignment: Alignment.bottomCenter,
            child: Image.asset(
              '$artRoot/paper/${brush ?? id}.webp',
              fit: BoxFit.fill,
              color: color,
              excludeFromSemantics: true,
            ),
          ),
        ),
        content,
      ],
    );
  }
}

class PaperTitle extends StatelessWidget {
  const PaperTitle(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Swash(
        color: style.marker,
        underline: true,
        child: Text(title, style: style.heading(24)),
      ),
    );
  }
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

class NotePaper extends StatelessWidget {
  const NotePaper({super.key, required this.child, this.tint});
  final Widget child;
  final Color? tint;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10, bottom: 12),
          padding: const EdgeInsets.fromLTRB(12, 17, 12, 12),
          decoration: BoxDecoration(
            color:
                tint ??
                (s.painted ? const Color(0xfffff9ef) : null) ??
                Color.alphaBlend(Colors.white.withValues(alpha: .5), s.paper),
            image: s.painted ? paper(2) : null,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: s.rule.withValues(alpha: .22)),
            boxShadow: s.painted
                ? [
                    BoxShadow(
                      color: s.ink.withValues(alpha: .09),
                      blurRadius: 5,
                      offset: const Offset(1, 3),
                    ),
                  ]
                : null,
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
        if (s.painted) ...[
          Positioned(
            left: 6,
            right: 6,
            top: 7,
            child: Image.asset(
              '$artRoot/paper/29.webp',
              fit: BoxFit.fill,
              height: 6,
              color: tint ?? const Color(0xfffff9ef),
              excludeFromSemantics: true,
            ),
          ),
          const Tape(),
        ],
      ],
    );
  }
}
