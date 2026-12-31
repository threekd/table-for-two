import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../meals/meals.dart';
import 'recipes.dart';
import 'recipe_view.dart';

extension PlannedRecipes on Meal {
  List<MealItem> get planned =>
      items.where((i) => !i.skipped && !i.simple).toList();
}

class TableRefreshError extends StatelessWidget {
  const TableRefreshError(this.table, {super.key});
  final MealTable table;
  @override
  Widget build(BuildContext context) {
    final last = table.lastRead;
    final when = last == null
        ? ''
        : '（上次 ${TimeOfDay.fromDateTime(last).format(context)}）';
    return TextButton(
      onPressed: () => table.manualRefresh(),
      child: Text('${table.error} · 刷新餐桌$when'),
    );
  }
}

class PlannedRow extends StatelessWidget {
  const PlannedRow({
    super.key,
    required this.item,
    required this.repository,
    required this.state,
    required this.tap,
    this.selected,
  });
  final MealItem item;
  final RecipeRepository repository;
  final ReadingState? state;
  final VoidCallback tap;
  final bool? selected;
  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final step = state?.bookmark ?? state?.step?.$1;
    final hint = step != null
        ? '第$step步'
        : state?.checked.isNotEmpty == true
        ? '备菜 ${state!.checked.length}/${state!.prepCount}'
        : null;
    final narrow =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 19 ||
        item.name.length > 7;
    final badge = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (state?.bookmark != null)
          Icon(Icons.bookmark_border, size: 17, color: style.muted),
        Text(hint ?? '', style: TextStyle(fontSize: 13, color: style.muted)),
      ],
    );
    final enabled = item.hasSteps || selected != null;
    return InkWell(
      onTap: enabled ? tap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            DishPicture(
              name: item.name,
              width: 70,
              cover: item.cover,
              cutout: item.cutout,
              fetch: repository.thumbnail,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: style.heading(20),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.note?.isNotEmpty == true)
                    Text(
                      item.note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: style.muted, fontSize: 14),
                    ),
                  if (!item.hasSteps)
                    Text(
                      '暂未录入菜谱',
                      style: TextStyle(color: style.muted, fontSize: 13),
                    ),
                  if (narrow && hint != null) badge,
                ],
              ),
            ),
            if (!narrow && hint != null) badge,
            if (selected == true)
              const Icon(Icons.check)
            else if (selected == null && enabled)
              const Icon(Icons.chevron_right, size: 20),
          ],
        ),
      ),
    );
  }
}

class DishTabs extends StatefulWidget {
  const DishTabs({
    super.key,
    required this.items,
    required this.meal,
    required this.repository,
    required this.reading,
    required this.id,
    required this.open,
  });
  final List<MealItem> items;
  final Meal meal;
  final RecipeRepository repository;
  final ReadingState? Function(String) reading;
  final String id;
  final ValueChanged<String> open;
  @override
  State<DishTabs> createState() => _DishTabsState();
}

class _DishTabsState extends State<DishTabs> {
  final active = GlobalKey();
  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = active.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5);
    });
  }

  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(DishTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.id != oldWidget.id) reveal();
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final item in widget.items)
                  TextButton(
                    key: widget.id == item.dishId
                        ? active
                        : ValueKey(item.dishId),
                    onPressed: () => widget.open(item.dishId),
                    child: widget.id == item.dishId
                        ? Swash(
                            color: style.accent,
                            child: Text(item.name, style: style.heading(17)),
                          )
                        : Text(item.name, style: TextStyle(color: style.muted)),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: '切换菜谱',
          icon: const Icon(Icons.expand_more),
          onPressed: () async {
            final id = await showModalBottomSheet<String>(
              context: context,
              useSafeArea: true,
              isScrollControlled: true,
              builder: (ctx) => ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * .76,
                ),
                child: SafeArea(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        trailing: CloseButton(
                          onPressed: () => Navigator.pop(ctx),
                        ),
                        title: Align(
                          alignment: Alignment.centerLeft,
                          child: PaperTitle(
                            '${widget.meal.name} · 共 ${widget.items.length} 道菜',
                          ),
                        ),
                      ),
                      for (final item in widget.items)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: PlannedRow(
                            item: item,
                            repository: widget.repository,
                            state: widget.reading(item.dishId),
                            selected: item.dishId == widget.id,
                            tap: () => Navigator.pop(ctx, item.dishId),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
            if (mounted && id != null) widget.open(id);
          },
        ),
      ],
    );
  }
}

// Listen only inside the body, leaving the chip strip and system edges alone.
class SwipeRecipes extends StatelessWidget {
  const SwipeRecipes({super.key, required this.move, required this.child});
  final ValueChanged<int>? move;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    double? start;
    double travel = 0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragDown: move == null
          ? null
          : (e) {
              start = e.localPosition.dx;
              travel = 0;
            },
      onHorizontalDragUpdate: move == null ? null : (e) => travel += e.delta.dx,
      onHorizontalDragEnd: move == null
          ? null
          : (e) {
              if (start == null || start! < 24 || start! > width - 24) return;
              if (travel.abs() > 46 || (e.primaryVelocity ?? 0).abs() > 450) {
                move!(travel < 0 ? 1 : -1);
              }
            },
      child: child,
    );
  }
}
