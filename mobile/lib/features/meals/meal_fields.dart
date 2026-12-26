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
  const KindPicker(this.value, this.pick, {super.key});
  final String value;
  final ValueChanged<String> pick;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    return LayoutBuilder(
      builder: (ctx, b) {
        final columns =
            b.maxWidth >= 5 * (MediaQuery.textScalerOf(ctx).scale(17) * 2 + 18)
            ? 5
            : 3;
        return Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final k in mealKinds.entries)
              SizedBox(
                width: b.maxWidth / columns - .1,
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
          ],
        );
      },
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
