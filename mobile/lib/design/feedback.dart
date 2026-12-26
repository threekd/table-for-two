import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'recipe_style.dart';

class Notice extends StatelessWidget {
  const Notice(this.message, this.retry, {super.key});
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Material(
    color: RecipeStyle.of(context).painted
        ? const Color(0xffffefd3)
        : Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Semantics(
      liveRegion: true,
      child: TextButton.icon(
        onPressed: retry,
        icon: const PenIcon('offline', Icons.wifi_off, size: 19),
        label: Text(message),
      ),
    ),
  );
}

class DelayedBar extends StatefulWidget {
  const DelayedBar({super.key});
  @override
  State<DelayedBar> createState() => _DelayedBarState();
}

class _DelayedBarState extends State<DelayedBar> {
  late final Timer timer;
  bool visible = false;
  @override
  void initState() {
    super.initState();
    timer = Timer(
      const Duration(milliseconds: 300),
      () => setState(() => visible = true),
    );
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      visible ? const LinearProgressIndicator() : const SizedBox.shrink();
}

class LoadingPaper extends StatefulWidget {
  const LoadingPaper({super.key});
  @override
  State<LoadingPaper> createState() => _LoadingPaperState();
}

class _LoadingPaperState extends State<LoadingPaper> {
  late final Timer delay;
  bool show = false;
  @override
  void initState() {
    super.initState();
    delay = Timer(
      const Duration(milliseconds: 300),
      () => setState(() => show = true),
    );
  }

  @override
  void dispose() {
    delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();
    final color = RecipeStyle.of(context).muted.withValues(alpha: .14);
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(32),
      ),
    );
    return Semantics(
      label: '正在加载',
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 10,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 12,
            children: [
              bar(44, 12),
              bar(70, 54),
              Flexible(child: bar(90 + (i % 3) * 18, 16)),
            ],
          ),
        ),
      ),
    );
  }
}

// One transient hint per navigator. The hint must never consume a tap on
// the controls underneath, including the first action after completing a meal.
final _hints = Expando<OverlayEntry>();
void feedbackNote(BuildContext context, String message, {int? face}) {
  final overlay = Overlay.of(context);
  _hints[overlay]?.remove();
  final s = RecipeStyle.of(context);
  final branded = face != null && s.painted;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: 18,
      right: 18,
      top: MediaQuery.paddingOf(ctx).top + 58,
      child: IgnorePointer(
        child: Center(
          child: _Transient(
            onDone: () {
              if (_hints[overlay] == entry) {
                _hints[overlay] = null;
                entry.remove();
              }
            },
            child: Semantics(
              liveRegion: true,
              child: Material(
                elevation: 3,
                borderRadius: BorderRadius.circular(22),
                color: branded ? const Color(0xfffff9ef) : s.ink,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (branded)
                        Brand(face: face, width: 38)
                      else
                        const Icon(Icons.check, color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          message,
                          style: branded
                              ? s.heading(18)
                              : const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  _hints[overlay] = entry;
  overlay.insert(entry);
}

class _Transient extends StatefulWidget {
  const _Transient({required this.child, required this.onDone});
  final Widget child;
  final VoidCallback onDone;
  @override
  State<_Transient> createState() => _TransientState();
}

class _TransientState extends State<_Transient> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(seconds: 2), widget.onDone);
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<bool> confirmNote(
  BuildContext context, {
  required String title,
  required String explanation,
  required String action,
  String keep = '继续编辑',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: SingleChildScrollView(
          child: NotePaper(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: RecipeStyle.of(ctx).heading(22)),
                const SizedBox(height: 10),
                Text(explanation, textAlign: TextAlign.center),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton(
                      autofocus: true,
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(keep),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xffad3926),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(action),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ) ??
    false;

class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, this.header, required this.body, this.footer});
  final Widget? header, footer;
  final Widget body;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .85,
        ),
        child: Paper(
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?header,
                Flexible(child: body),
                ?footer,
              ],
            ),
          ),
          index: 1,
        ),
      ),
    ),
  );
}

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.action, this.close = '关闭'});
  final String title, close;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Align(alignment: Alignment.centerLeft, child: PaperTitle(title)),
      ),
      ?action,
      IconButton(
        tooltip: close,
        onPressed: () => Navigator.maybePop(context),
        icon: const PenIcon('close', Icons.close),
      ),
    ],
  );
}
