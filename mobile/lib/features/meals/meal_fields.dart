import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import '../../design/feedback.dart';
import 'meals.dart';

export 'meals.dart' show suggestedKind;

String mealDay(String date, String? today) {
  final d = DateTime.parse(date);
  if (date == today) return '今天 · ${d.month}月${d.day}日';
  return date;
}

class KindPicker extends StatelessWidget {
  const KindPicker(this.value, this.pick, {super.key, this.compact = false});
  final bool compact;
  final String value;
  final ValueChanged<String> pick;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    return LayoutBuilder(
      builder: (ctx, b) {
        final columns =
            !compact &&
                b.maxWidth >=
                    5 * (MediaQuery.textScalerOf(ctx).scale(17) * 2 + 18)
            ? 5
            : 3;
        final buttons = [
          for (final k in mealKinds.entries)
            SizedBox(
              width: (b.maxWidth - (compact ? 40 : 0)) / columns - .1,
              child: Semantics(
                selected: k.key == value,
                button: true,
                child: InkWell(
                  onTap: () => pick(k.key),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Center(
                      child: Swash(
                        horizontalPadding: 4,
                        color: value == k.key ? s.accent : Colors.transparent,
                        child: Text(k.value, style: s.heading(17)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ];
        if (!compact) {
          return Wrap(alignment: WrapAlignment.center, children: buttons);
        }
        return _KindPages(value, buttons);
      },
    );
  }
}

class _KindPages extends StatefulWidget {
  const _KindPages(this.value, this.buttons);
  final String value;
  final List<Widget> buttons;

  @override
  State<_KindPages> createState() => _KindPagesState();
}

class _KindPagesState extends State<_KindPages> {
  late final controller = PageController(
    initialPage: mealKinds.keys.take(3).contains(widget.value) ? 0 : 1,
    keepPage: false,
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: (MediaQuery.textScalerOf(context).scale(17) * 2 + 12).clamp(
        48.0,
        double.infinity,
      ),
      child: PageView(
        controller: controller,
        children: [
          for (final first in [true, false])
            Row(
              textDirection: first ? TextDirection.ltr : TextDirection.rtl,
              children: [
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children:
                        (first
                                ? widget.buttons.take(3)
                                : widget.buttons.skip(3))
                            .toList(),
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: IconButton(
                    tooltip: first ? '更多餐次类型' : '常用餐次类型',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      first ? Icons.chevron_right : Icons.chevron_left,
                      size: 18,
                    ),
                    onPressed: () => controller.animateToPage(
                      first ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

Future<DateTime?> pickMealDate(
  BuildContext context,
  DateTime last,
  DateTime initial,
) {
  var month = DateTime(initial.year, initial.month);
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final style = RecipeStyle.of(ctx);
        final start = month.weekday - 1;
        final days = DateTime(month.year, month.month + 1, 0).day;
        void change(int delta) =>
            update(() => month = DateTime(month.year, month.month + delta));
        return SheetFrame(
          header: Row(
            children: [
              const SizedBox(width: 48),
              const Expanded(child: PaperTitle('选择日期')),
              IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          body: SingleChildScrollView(
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: month.isAfter(DateTime(1))
                          ? () => change(-1)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Flexible(
                      child: Text(
                        '${month.year}年${month.month}月',
                        style: style.heading(20),
                      ),
                    ),
                    IconButton(
                      onPressed:
                          DateTime(month.year, month.month + 1).isAfter(last)
                          ? null
                          : () => change(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Row(
                  children: [
                    for (final label in '一二三四五六日'.split(''))
                      Expanded(child: Center(child: Text(label))),
                  ],
                ),
                for (int row = 0; row < days + start; row += 7) ...[
                  const PaperRule(),
                  Row(
                    children: [
                      for (int i = 0; i < 7; i++)
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              final d = DateTime(
                                month.year,
                                month.month,
                                1 + row + i - start,
                              );
                              if (d.month != month.month) {
                                return const SizedBox.shrink();
                              }
                              final valid = !d.isAfter(last);
                              return Semantics(
                                selected: d == initial,
                                label: '${d.month}月${d.day}日',
                                child: InkWell(
                                  onTap: valid
                                      ? () => Navigator.pop(ctx, d)
                                      : null,
                                  child: Container(
                                    height: 46,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: d == last
                                          ? Border.all(color: style.ink)
                                          : null,
                                    ),
                                    child: Swash(
                                      horizontalPadding: 3,
                                      color: d == initial
                                          ? style.accent
                                          : Colors.transparent,
                                      child: FittedBox(
                                        child: Text(
                                          '${d.day}',
                                          style: style
                                              .heading(17)
                                              .copyWith(
                                                color: valid
                                                    ? style.ink
                                                    : style.muted.withValues(
                                                        alpha: .42,
                                                      ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ],
                TextButton(
                  onPressed: () => Navigator.pop(ctx, last),
                  child: const Text('回到今天'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class MealInput extends StatelessWidget {
  const MealInput(
    this.control,
    this.changed, {
    this.focus = false,
    this.short = false,
    this.hint,
    super.key,
  });
  final TextEditingController control;
  final VoidCallback changed;
  final bool focus, short;
  final String? hint;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: control,
        autofocus: focus,
        minLines: short ? 1 : 2,
        maxLines: short ? 1 : 4,
        maxLength: short ? 100 : 2000,
        onChanged: (_) => changed(),
        decoration: InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: s.painted ? const Color(0xfffff7eb) : s.paper,
          counterText: control.text.length < (short ? 85 : 1900) ? '' : null,
          suffixIcon: control.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空输入',
                  icon: const Icon(Icons.cancel_outlined, size: 19),
                  onPressed: () {
                    control.clear();
                    changed();
                  },
                ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: s.rule),
          ),
        ),
      ),
    );
  }
}
