import 'package:material_ui/material_ui.dart';

import 'feedback.dart';
import 'recipe_style.dart';

Future<Set<String>?> showTagFilter({
  required BuildContext context,
  required Map<String, String> tags,
  required Set<String> selected,
  required ({String action, Set<String>? available}) Function(Set<String>)
  match,
}) {
  final pending = {...selected};
  return showModalBottomSheet<Set<String>>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final preview = match(pending);
        return SheetFrame(
          header: const SheetTitle('按标签筛选'),
          body: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (final tag in tags.entries)
                  FilterTag(
                    key: ValueKey(tag.key),
                    name: tag.value,
                    selected: pending.contains(tag.key),
                    onTap:
                        !pending.contains(tag.key) &&
                            preview.available?.contains(tag.key) == false
                        ? null
                        : () => update(() {
                            if (!pending.remove(tag.key)) {
                              pending.add(tag.key);
                            }
                          }),
                  ),
              ],
            ),
          ),
          footer: Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => update(pending.clear),
                    child: const Text('重置'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, pending),
                    child: Text(preview.action),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class FilterTag extends StatelessWidget {
  const FilterTag({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    this.removable = false,
    this.underline = false,
  });

  final String name;
  final bool selected, removable, underline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final disabled = onTap == null;
    final line = style.painted ? const Color(0xffffb8b2) : style.ink;
    final color = underline
        ? line.withValues(alpha: selected ? 1 : 0)
        : selected
        ? style.accent
        : style.painted
        ? const Color(0xffffe6c6).withValues(alpha: disabled ? .36 : .65)
        : style.rule.withValues(alpha: disabled ? .25 : .5);
    final label = Text(
      name,
      semanticsLabel: removable ? '移除标签$name' : null,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: style.painted ? 'MenuKai' : null,
        fontSize: removable || underline ? 17 : 18,
        height: 1.35,
        letterSpacing: 0,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: removable
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  label,
                  const SizedBox(width: 8),
                  const PenIcon('close', Icons.close, size: 15),
                ],
              )
            : label,
      ),
    );
    return Semantics(
      selected: removable ? null : selected,
      child: TextButton(
        onPressed: onTap,
        clipBehavior: Clip.none,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          foregroundColor: style.ink,
          disabledForegroundColor: style.muted.withValues(alpha: .58),
          overlayColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          foregroundBuilder: (context, states, child) {
            final highlighted =
                !disabled &&
                (states.contains(WidgetState.pressed) ||
                    states.contains(WidgetState.focused));
            final tint = underline && highlighted && !selected
                ? line.withValues(alpha: .65)
                : highlighted
                ? Color.alphaBlend(
                    style.painted
                        ? style.rule.withValues(alpha: .22)
                        : style.ink.withValues(alpha: .12),
                    color,
                  )
                : color;
            return TweenAnimationBuilder<Color?>(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              tween: ColorTween(end: tint),
              child: child,
              builder: (context, shade, child) {
                if (underline) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        child!,
                        Positioned(
                          bottom: -3,
                          left: -4,
                          right: -4,
                          height: style.painted ? 7 : 2,
                          child: style.painted
                              ? Swash(
                                  brush: 5,
                                  color: shade!,
                                  horizontalPadding: 0,
                                  child: const SizedBox.expand(),
                                )
                              : ColoredBox(color: shade!),
                        ),
                      ],
                    ),
                  );
                }
                return style.painted
                    ? Swash(
                        brush: 5,
                        horizontalPadding: removable ? 13 : 17,
                        color: shade!,
                        child: child!,
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: shade,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          child: child,
                        ),
                      );
              },
            );
          },
        ),
        child: content,
      ),
    );
  }
}
