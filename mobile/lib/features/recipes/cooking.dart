import '../../design/feedback.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../meals/meals.dart';
import 'recipes.dart';

extension PlannedRecipes on Meal {
  List<MealItem> get planned => items.where((i) => !i.skipped).toList();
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

class CookingHeader extends StatelessWidget {
  const CookingHeader({
    super.key,
    required this.table,
    required this.repository,
    required this.open,
    required this.toTable,
    this.toMenu,
    this.step,
  });
  final MealTable table;
  final RecipeRepository repository;
  final void Function(Meal, String) open;
  final VoidCallback toTable;
  final VoidCallback? toMenu;
  final int? Function(String, String)? step;

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final meal = table.cooking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (table.loading && table.lastRead == null) const DelayedBar(),
        if (table.error != null) TableRefreshError(table),
        if (table.cookingNotice != null)
          TextButton(
            onPressed: () => table.dismissNotice(),
            child: Text('${table.cookingNotice} · 知道了'),
          ),
        if (meal == null && table.error == null && !table.loading) ...[
          const PaperTitle('本餐菜谱'),
          Row(
            children: [
              const Scene(3, width: 112),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('今天还没有安排餐次'),
                    TextButton(onPressed: toMenu, child: const Text('去菜单选菜 →')),
                  ],
                ),
              ),
            ],
          ),
          const PaperRule(),
        ],
        if (meal != null) ...[
          Row(
            children: [
              const Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: PaperTitle("本餐菜谱"),
                ),
              ),
              Flexible(
                child: PopupMenuButton<String>(
                  tooltip: '切换本餐',
                  onSelected: (id) => table.manualRefresh(select: id),
                  itemBuilder: (_) => [
                    for (final m in table.activeMeals)
                      PopupMenuItem(
                        value: m.id,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.label),
                            Text(
                              m.hint,
                              style: const TextStyle(fontSize: 13),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                  ],
                  child: SizedBox(
                    height: 46,
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            meal.date == table.today ? meal.name : meal.label,
                            style: style.heading(19),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.expand_more),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (meal.planned.isEmpty)
            TextButton(
              onPressed: toTable,
              child: const Text('还没有计划制作的菜 · 去餐桌加菜'),
            )
          else
            Padding(
              padding: EdgeInsets.zero,
              key: ValueKey(meal.id),
              child: Column(
                children: [
                  for (final item in meal.planned)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => open(meal, item.dishId),
                      leading: DishPicture(
                        name: item.name,
                        cover: item.cover,
                        cutout: item.cutout,
                        fetch: repository.thumbnail,
                        width: 58,
                      ),
                      title: Text(item.name, style: style.heading(19)),

                      trailing: step?.call(meal.id, item.dishId) == null
                          ? const Icon(Icons.chevron_right)
                          : Text('第${step!(meal.id, item.dishId)}步'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          const PaperRule(),
        ],
      ],
    );
  }
}

class DishTabs extends StatefulWidget {
  const DishTabs({
    super.key,
    required this.items,
    required this.id,
    required this.open,
  });
  final List<MealItem> items;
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
              builder: (ctx) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      title: PaperTitle('本餐 · 共 ${widget.items.length} 道菜'),
                    ),
                    for (final item in widget.items)
                      ListTile(
                        title: Text(item.name),

                        trailing: widget.id == item.dishId
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(ctx, item.dishId),
                      ),
                  ],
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
