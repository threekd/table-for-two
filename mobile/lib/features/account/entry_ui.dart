import 'dart:async';
import 'dart:math' show sin, pi;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';

const rust = Color(0xffa53628);

class EntryFrame extends StatelessWidget {
  const EntryFrame(
    this.title,
    this.children, {
    super.key,
    this.back,
    this.full = false,
    this.face = 1,
    this.server,
    this.table,
    this.invitation = false,
  });
  final String title;
  final List<Widget> children;
  final VoidCallback? back;
  final bool full, invitation;
  final int face;
  final String? server, table;

  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    final small =
        MediaQuery.sizeOf(context).height < 700 ||
        MediaQuery.textScalerOf(context).scale(16) > 19;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final large = full && !small;
    final heading = Center(
      child: Swash(
        color: s.marker,
        underline: true,
        child: Text(
          title,
          style: s.heading(large ? 30 : 26),
          textAlign: TextAlign.center,
        ),
      ),
    );
    final info = Column(
      children: [
        if (table != null)
          Text(
            table!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
        if (server != null)
          SelectableText(
            server!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: s.muted),
          ),
      ],
    );
    return Scaffold(
      body: Paper(
        SafeArea(
          child: Column(
            children: [
              if (back != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: '返回',
                    onPressed: back,
                    icon: const PenIcon('back', Icons.arrow_back),
                  ),
                ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    key: ValueKey(title),
                    padding: EdgeInsets.fromLTRB(
                      MediaQuery.sizeOf(context).width < 360 ? 20 : 24,
                      typing ? 6 : 14,
                      MediaQuery.sizeOf(context).width < 360 ? 20 : 24,
                      24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!typing && !invitation) ...[
                            Center(child: _Welcome(face, large)),
                            const SizedBox(height: 14),
                          ],
                          heading,
                          const SizedBox(height: 8),
                          if (invitation)
                            NotePaper(
                              tint: const Color(0xffffefba),
                              child: Column(
                                children: [
                                  if (!typing) const Brand(width: 105),
                                  info,
                                ],
                              ),
                            )
                          else
                            info,
                          if (server != null && !invitation)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 15),
                              child: PaperRule(),
                            ),
                          ...children,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Welcome extends StatefulWidget {
  const _Welcome(this.face, this.large);
  final int face;
  final bool large;
  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome>
    with SingleTickerProviderStateMixin {
  late final AnimationController motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  Timer? timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    timer?.cancel();
    motion.stop();
    if (widget.large &&
        RecipeStyle.of(context).painted &&
        !MediaQuery.disableAnimationsOf(context)) {
      timer = Timer(const Duration(milliseconds: 600), () => motion.repeat());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.large ? 160.0 : 96.0;
    return Column(
      children: [
        if (widget.large && RecipeStyle.of(context).painted && widget.face == 1)
          SizedBox(
            width: w,
            height: w * .69,
            child: AnimatedBuilder(
              animation: motion,
              child: Brand(width: w),
              builder: (_, art) {
                // The original brand asset has a 100 x 67 viewBox, with the heart above y=18.
                final lift = sin(pi * motion.value);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      bottom: 3,
                      child: ClipRect(
                        clipper: const _BrandPart(false),
                        child: art,
                      ),
                    ),
                    Positioned.fill(
                      bottom: 3,
                      child: Transform.translate(
                        offset: Offset(0, -3 * lift),
                        child: ClipRect(
                          clipper: const _BrandPart(true),
                          child: art,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: CustomPaint(painter: _Steam(motion.value)),
                    ),
                  ],
                );
              },
            ),
          )
        else
          Brand(width: w, face: widget.face),
        if (widget.large)
          SvgPicture.asset(
            '$artRoot/brand/word.svg',
            width: 194,
            semanticsLabel: 'Table for Two',
          ),
      ],
    );
  }
}

class EntryField extends StatefulWidget {
  const EntryField(
    this.label,
    this.controller,
    this.icon, {
    super.key,
    this.secret = false,
    this.error,
    this.changed,
    this.submit,
    this.paste = false,
    this.hint,
    this.url = false,
    this.fixed = false,
    this.fills,
  });
  final String label;
  final TextEditingController controller;
  final Widget icon;
  final bool secret, paste, url, fixed;
  final String? error, hint;
  final ValueChanged<String>? changed;
  final VoidCallback? submit;
  final List<String>? fills;
  @override
  State<EntryField> createState() => _EntryFieldState();
}

class _EntryFieldState extends State<EntryField> with WidgetsBindingObserver {
  bool reveal = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && reveal) {
      setState(() => reveal = false);
    }
  }

  @override
  void didUpdateWidget(EntryField old) {
    super.didUpdateWidget(old);
    if (widget.error != null && widget.error != old.error) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.ensureVisible(context, alignment: .35);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget, c = w.controller, s = RecipeStyle.of(context);
    OutlineInputBorder line(Color color, [double width = 1.2]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              w.icon,
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  w.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          TextField(
            controller: c,
            obscureText: w.secret && !reveal,
            autofillHints: w.fills,
            enableSuggestions: false,
            autocorrect: false,
            keyboardType: w.url ? TextInputType.url : null,
            textInputAction: w.submit == null
                ? TextInputAction.next
                : TextInputAction.done,
            onChanged: w.changed,
            onSubmitted: w.submit == null ? null : (_) => w.submit!(),
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            decoration: InputDecoration(
              hintText: w.hint,
              filled: true,
              fillColor: Colors.white.withValues(alpha: .52),
              errorText: w.error,
              errorMaxLines: 4,
              errorStyle: const TextStyle(color: rust),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              enabledBorder: line(s.rule),
              focusedBorder: line(s.ink, 1.8),
              errorBorder: line(rust),
              focusedErrorBorder: line(rust, 1.8),
              suffixIcon: w.paste
                  ? IconButton(
                      tooltip: '粘贴',
                      icon: const PenIcon('copy', Icons.paste),
                      onPressed: () async {
                        final value = (await Clipboard.getData('text/plain'))
                            ?.text
                            ?.trim();
                        if (!mounted || value == null) return;
                        c.text = value;
                        w.changed?.call(value);
                      },
                    )
                  : w.secret && !w.fixed
                  ? IconButton(
                      tooltip: reveal ? '隐藏密码' : '显示密码',
                      onPressed: () => setState(() => reveal = !reveal),
                      icon: reveal
                          ? const Icon(Icons.visibility_off_outlined)
                          : const PenIcon('eye', Icons.visibility),
                    )
                  : ValueListenableBuilder(
                      valueListenable: c,
                      builder: (_, v, _) => v.text.isEmpty
                          ? const SizedBox.shrink()
                          : IconButton(
                              tooltip: '清空',
                              icon: const PenIcon(
                                'close',
                                Icons.close,
                                size: 19,
                              ),
                              onPressed: () {
                                c.clear();
                                w.changed?.call('');
                              },
                            ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class EntryAction extends StatelessWidget {
  const EntryAction(
    this.label,
    this.press, {
    super.key,
    this.loading = false,
    this.outline = false,
    this.icon,
    this.arrow = false,
  });
  final String label;
  final VoidCallback? press;
  final bool loading, outline, arrow;
  final Widget? icon;
  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading) ...[
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 9),
        ] else if (icon != null) ...[
          icon!,
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        ),
        if (arrow)
          const Padding(
            padding: EdgeInsets.only(left: 8),
            child: Icon(Icons.arrow_forward, size: 20),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: outline
            ? OutlinedButton(
                onPressed: press,
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  side: BorderSide(
                    color: RecipeStyle.of(context).ink,
                    width: 1.4,
                  ),
                ),
                child: content,
              )
            : FilledButton(
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  disabledBackgroundColor: loading
                      ? RecipeStyle.of(context).ink
                      : null,
                  disabledForegroundColor: loading ? Colors.white : null,
                ),
                onPressed: loading ? null : press,
                child: content,
              ),
      ),
    );
  }
}

Widget entryNote(String message, {bool success = false}) => Semantics(
  liveRegion: true,
  child: Container(
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.only(top: 12),
    decoration: BoxDecoration(
      color: Color(success ? 0xffe2efdc : 0xffffead6),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Text(
      message,
      style: TextStyle(color: Color(success ? 0xff31522e : 0xff863d13)),
    ),
  ),
);
String hostLabel(String address) =>
    address.replaceFirst(RegExp('^https://'), '');

class _BrandPart extends CustomClipper<Rect> {
  const _BrandPart(this.heart);
  final bool heart;
  @override
  Rect getClip(Size size) {
    final y = size.height * 18 / 67;
    return Rect.fromLTRB(0, heart ? 0 : y, size.width, heart ? y : size.height);
  }

  @override
  bool shouldReclip(_BrandPart old) => heart != old.heart;
}

class _Steam extends CustomPainter {
  const _Steam(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    for (final x in [24.0, 36.0, 124.0, 136.0]) {
      final p = (t + (x == 36 || x == 136 ? 0.4 : 0)) % 1;
      final y = 31 - 17 * p;
      pen.color = const Color(0xffac5a38).withValues(alpha: .78 * sin(pi * p));
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..cubicTo(x + 7, y - 7, x - 7, y - 9, x, y - 18),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Steam old) => t != old.t;
}
