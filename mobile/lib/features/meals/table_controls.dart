import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import 'meals.dart';

List<Meal> inMealOrder(Iterable<Meal> meals) {
  final order = mealKinds.keys.toList();
  return meals.toList()..sort((a, b) {
    final kind = order.indexOf(a.kind).compareTo(order.indexOf(b.kind));
    if (kind != 0) return kind;
    final time = a.created.compareTo(b.created);
    return time != 0 ? time : a.id.compareTo(b.id);
  });
}

class MealTabs extends StatefulWidget {
  const MealTabs(this.table, {super.key});
  final MealTable table;
  @override
  State<MealTabs> createState() => _MealTabsState();
}

class _MealTabsState extends State<MealTabs> {
  final selected = GlobalKey();
  String? last;
  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final meals = inMealOrder(table.todayMeals);
    final style = RecipeStyle.of(context);
    final signature = '${table.current?.id}:${meals.length}';
    if (last != signature) {
      last = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = selected.currentContext;
        if (ctx != null) {
          Scrollable.of(
            ctx,
            axis: Axis.horizontal,
          ).position.ensureVisible(ctx.findRenderObject()!, alignment: .5);
        }
      });
    }
    return LayoutBuilder(
      builder: (context, b) {
        final min = b.maxWidth / meals.length;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final m in meals)
                Builder(
                  builder: (ctx) {
                    final active = m.id == table.current?.id;
                    final same = meals.where((x) => x.name == m.name).toList();
                    final label = same.length == 1
                        ? m.name
                        : '${m.name} ${same.indexOf(m) + 1}';
                    return Container(
                      key: active ? selected : null,
                      constraints: BoxConstraints(
                        minWidth: min,
                        maxWidth: min > 260 ? min : 260,
                        minHeight: 48,
                      ),
                      decoration: BoxDecoration(
                        border: m == meals.first
                            ? null
                            : Border(
                                left: BorderSide(
                                  color: style.rule.withValues(alpha: .38),
                                ),
                              ),
                      ),
                      child: Semantics(
                        selected: active,
                        button: true,
                        label: m.active ? null : '已完成',
                        child: Tooltip(
                          message: '${m.name} · ${m.names.join("、")}',
                          child: InkWell(
                            onTap: table.saving
                                ? null
                                : () => table.switchMeal(m),
                            child: Center(
                              widthFactor: 1,
                              child: Swash(
                                color: active
                                    ? style.accent
                                    : Colors.transparent,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        label,
                                        style: style.heading(18),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (!m.active)
                                      const Icon(Icons.check, size: 18),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

typedef TableChoice<T> = (T, String, IconData, String);

class TableMore<T> extends StatefulWidget {
  const TableMore({
    super.key,
    required this.tooltip,
    required this.choices,
    required this.onSelected,
    this.danger = false,
  });
  final String tooltip;
  final List<TableChoice<T>> choices;
  final ValueChanged<T> onSelected;
  final bool danger;
  @override
  State<TableMore<T>> createState() => _TableMoreState<T>();
}

class _TableMoreState<T> extends State<TableMore<T>> {
  bool opened = false;
  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return PopupMenuButton<T>(
      tooltip: widget.tooltip,
      onOpened: () => setState(() => opened = true),
      onCanceled: () {
        if (mounted) setState(() => opened = false);
      },
      onSelected: (v) {
        setState(() => opened = false);
        widget.onSelected(v);
      },
      position: PopupMenuPosition.under,
      color: style.paper,
      elevation: 4,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      padding: EdgeInsets.zero,
      icon: Swash(
        horizontalPadding: 4,
        color: opened ? style.accent : Colors.transparent,
        child: const PenIcon('more', Icons.more_horiz),
      ),
      itemBuilder: (_) => [
        for (final a in widget.choices) ...[
          if (a == widget.choices.last) const PopupMenuDivider(height: 1),
          PopupMenuItem(
            value: a.$1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.danger && a == widget.choices.last)
                  Icon(
                    a.$3,
                    size: 20,
                    color: Theme.of(context).colorScheme.error,
                  )
                else
                  PenIcon(a.$2, a.$3, size: 20),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    a.$4,
                    style: style
                        .heading(16)
                        .copyWith(
                          color: widget.danger && a == widget.choices.last
                              ? Theme.of(context).colorScheme.error
                              : style.ink,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class SkippedGroup extends StatefulWidget {
  const SkippedGroup({super.key, required this.rows, required this.only});
  final List<Widget> rows;
  final bool only;
  @override
  State<SkippedGroup> createState() => _SkippedGroupState();
}

class _SkippedGroupState extends State<SkippedGroup> {
  late bool open = widget.only;
  final first = GlobalKey();
  @override
  void didUpdateWidget(SkippedGroup old) {
    super.didUpdateWidget(old);
    if (widget.only && !old.only) open = true;
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          '本次不做（${widget.rows.length}）',
          style: RecipeStyle.of(context).heading(18),
        ),
        trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
        onTap: () {
          setState(() => open = !open);
          if (open) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final ctx = first.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(
                  ctx,
                  alignmentPolicy:
                      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                  duration: const Duration(milliseconds: 210),
                );
              }
            });
          }
        },
      ),
      if (open) ...[
        KeyedSubtree(key: first, child: widget.rows.first),
        ...widget.rows.skip(1),
      ],
    ],
  );
}
