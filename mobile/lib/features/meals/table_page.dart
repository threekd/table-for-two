import '../../design/feedback.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../menu/favorites.dart';
import '../menu/menu_page.dart';
import '../recipes/recipes.dart';
import '../recipes/recipe_view.dart';
import 'editor.dart';
import 'complete_page.dart';
import 'meals.dart';

class TablePage extends StatelessWidget {
  const TablePage({
    super.key,
    required this.table,
    required this.favorites,
    required this.toMenu,
    this.create,
    required this.read,
    this.journal,
  });
  final MealTable table;
  final Favorites favorites;
  final VoidCallback toMenu;
  final VoidCallback? create;
  final void Function(Meal, bool)? journal;
  final void Function(Meal, String?) read;

  Future<void> add(BuildContext context, Meal meal) async {
    final old = table.target;
    final count = table.draft.length;
    Meal goal = meal;
    if (count > 0 && old?.id != meal.id) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            old == null
                ? '把已选 $count 道用于${meal.name}？'
                : '还有给${old.name}的 $count 道菜',
          ),
          content: Text(
            '${table.draft.picks.map((p) => p.dish.name).join("、")}\n${meal.label}\n${meal.hint}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            if (old != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'keep'),
                child: Text('继续给${old.name}选'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'move'),
              child: Text('把 $count 道改到${meal.name}'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'clear'),
              child: Text('清空并给${meal.name}选'),
            ),
          ],
        ),
      );
      if (!context.mounted || choice == null) return;
      if (choice == 'keep') goal = old!;
      if (choice == 'clear') {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('丢弃原来的选择和备注？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('保留'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确认清空'),
              ),
            ],
          ),
        );
        if (!context.mounted || confirm != true) return;
        table.draft.clear();
      }
    }
    table.setTarget(goal);
    final theme = Theme.of(context);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: theme,
          child: AddMenu(table: table, favorites: favorites),
        ),
      ),
    );
    if (context.mounted && table.draft.length == 0) table.setTarget(null);
  }

  Future<void> skip(BuildContext context, Meal meal, MealItem item) async {
    try {
      await table.write(
        () => table.api.patch(meal, {
          'edit': [
            {'item_id': item.id, 'is_skipped': true},
          ],
        }),
      );
    } catch (_) {
      await table.refresh();
      if (context.mounted) feedbackNote(context, '请核对最新餐次');
    }
  }

  Future<void> restore(BuildContext context, Meal meal, MealItem item) async {
    try {
      await table.write(
        () => table.api.patch(meal, {
          'edit': [
            {'item_id': item.id, 'is_skipped': false},
          ],
        }),
      );
    } catch (_) {
      await table.refresh();
      if (context.mounted &&
          table.current?.byDish(item.dishId)?.skipped != false) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请核对最新餐次，再决定是否恢复')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: table,
    builder: (context, _) {
      final meal = table.current;
      final style = RecipeStyle.of(context);
      Widget mealTile(MealItem item, bool skipped) {
        final meal = table.current!;
        return ListTile(
          key: ValueKey(item.id),
          onTap: meal.active && !skipped ? () => read(meal, item.dishId) : null,
          contentPadding: EdgeInsets.zero,
          leading: DishPicture(
            name: item.name,
            width: 58,
            cover: item.cover,
            cutout: item.cutout,
            fetch: favorites.repository.thumbnail,
          ),
          title: Text(item.name, style: style.heading(19)),
          subtitle: item.listed && item.hasSteps && (item.note ?? "").isEmpty
              ? null
              : Text(
                  [
                    if (!item.listed) '已下架',
                    if (!item.hasSteps) '待补充菜谱',
                    ?item.note,
                  ].join(' · '),
                ),
          trailing: !meal.active
              ? null
              : skipped
              ? TextButton(
                  onPressed: table.saving
                      ? null
                      : () => restore(context, meal, item),
                  child: const Text('恢复'),
                )
              : PopupMenuButton<int>(
                  tooltip: '编辑${item.name}',
                  icon: const PenIcon('more', Icons.more_horiz),
                  position: PopupMenuPosition.under,
                  onSelected: (v) async {
                    if (v == 1) {
                      read(meal, item.dishId);
                      return;
                    }
                    if (v == 2) {
                      await skip(context, meal, item);
                      return;
                    }
                    final saved = await editPlan(
                      context,
                      table,
                      ActionType.item,
                      meal: meal,
                      item: item,
                    );
                    if (saved != null && context.mounted) {
                      feedbackNote(context, '备注已保存');
                    }
                  },
                  itemBuilder: (_) => [
                    for (final a in [
                      (0, 'edit', Icons.edit_outlined, '编辑备注'),
                      (1, 'book', Icons.menu_book_outlined, '查看菜谱'),
                      (2, 'remove', Icons.remove_circle_outline, '本次不做'),
                    ])
                      PopupMenuItem(
                        value: a.$1,
                        child: Row(
                          children: [
                            PenIcon(a.$2, a.$3, size: 20),
                            const SizedBox(width: 10),
                            Text(a.$4),
                          ],
                        ),
                      ),
                  ],
                ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => table.manualRefresh(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                children: [
                  if (table.today != null)
                    Row(
                      children: [
                        Expanded(
                          child: PaperTitle(
                            '今天 · ${table.today!.substring(5).replaceFirst('-', '月')}日',
                          ),
                        ),
                        const PenIcon(
                          'calendar',
                          Icons.calendar_month_outlined,
                        ),
                      ],
                    ),
                  if (table.saving)
                    const LinearProgressIndicator()
                  else if (table.loading && table.lastRead == null)
                    const DelayedBar(),
                  if (table.error != null)
                    Notice(
                      '${table.error} · 刷新${table.lastRead == null ? "" : "（上次 ${TimeOfDay.fromDateTime(table.lastRead!).format(context)}）"}',
                      () => table.manualRefresh(),
                    ),
                  if (table.pending != null)
                    TextButton(
                      onPressed: () =>
                          editPlan(context, table, ActionType.create),
                      child: const Text('核对上次创建结果'),
                    ),
                  if (table.todayMeals.length > 1 || table.earlier.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final m in table.todayMeals)
                            ChoiceChip(
                              label: Text(
                                table.todayMeals
                                            .where((x) => x.name == m.name)
                                            .length >
                                        1
                                    ? '${m.name}\n${m.hint}'
                                    : m.name,
                              ),
                              selected: m.id == meal?.id,
                              onSelected: (_) =>
                                  table.manualRefresh(select: m.id),
                            ),
                          if (table.earlier.isNotEmpty)
                            TextButton(
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                builder: (ctx) => SafeArea(
                                  child: ListView(
                                    shrinkWrap: true,
                                    children: [
                                      for (final m in table.earlier)
                                        ListTile(
                                          title: Text(m.label),
                                          subtitle: Text(m.hint),
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            table.manualRefresh(select: m.id);
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              child: const Text('之前未完成'),
                            ),
                        ],
                      ),
                    ),
                  if (meal == null &&
                      !table.loading &&
                      table.error == null) ...[
                    const SizedBox(height: 30),
                    const Center(child: Scene(2)),
                    Center(child: Text('今天还没有餐次', style: style.heading(22))),
                    if (create != null)
                      Center(
                        child: FilledButton(
                          onPressed: create,
                          child: const Text('新建餐次'),
                        ),
                      ),
                    TextButton(onPressed: toMenu, child: const Text('去菜单点菜')),
                  ],
                  if (meal != null) ...[
                    if (meal.date != table.today && table.todayMeals.isNotEmpty)
                      TextButton(
                        onPressed: () => table.manualRefresh(
                          select: table.todayMeals.first.id,
                        ),
                        child: const Text('回到今天'),
                      ),
                    NotePaper(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Row(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Swash(
                                      color: style.accent,
                                      child: Text(
                                        meal.date == table.today
                                            ? meal.name
                                            : meal.label,
                                        style: style.heading(22),
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  '${meal.items.where((i) => !i.skipped).length} 道菜',
                                  style: style.heading(18),
                                ),
                              ],
                            ),
                            subtitle: meal.active ? null : const Text('已完成'),
                            trailing: meal.active
                                ? PopupMenuButton<ActionType>(
                                    tooltip: '餐次操作',
                                    onSelected: (action) async {
                                      final result = await editPlan(
                                        context,
                                        table,
                                        action,
                                        meal: meal,
                                      );
                                      if (context.mounted && result != null) {
                                        await table.refresh();
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: ActionType.meal,
                                        child: Text('编辑餐次'),
                                      ),
                                      PopupMenuItem(
                                        value: ActionType.abandon,
                                        child: Text('放弃餐次'),
                                      ),
                                    ],
                                  )
                                : null,
                          ),
                          if (!meal.active && journal != null)
                            Semantics(
                              liveRegion: true,
                              child: const Text('已记入食记'),
                            ),
                          if (meal.note != null) Text(meal.note!),
                          if (!meal.active && meal.photos.isNotEmpty)
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final id in meal.photos)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: DishPicture(
                                        key: ValueKey(id),
                                        cover: id,
                                        width: 175,
                                        fetch: favorites.repository.thumbnail,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          const PaperRule(),
                          for (final item in meal.items.where(
                            (i) => !i.skipped,
                          )) ...[mealTile(item, false), const PaperRule()],
                          if (meal.active)
                            Wrap(
                              alignment: WrapAlignment.spaceEvenly,
                              children: [
                                TextButton.icon(
                                  onPressed: () => add(context, meal),
                                  icon: const PenIcon(
                                    'add',
                                    Icons.add,
                                    size: 18,
                                  ),
                                  label: Text(
                                    meal.items.isEmpty ? '去选菜' : '继续加菜',
                                  ),
                                ),
                                if (meal.items.any((i) => !i.skipped))
                                  TextButton.icon(
                                    onPressed: () => read(meal, null),
                                    icon: const PenIcon(
                                      'book',
                                      Icons.menu_book,
                                      size: 18,
                                    ),
                                    label: const Text('查看菜谱'),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (meal.items.any((i) => i.skipped))
                      ExpansionTile(
                        key: PageStorageKey(meal.id),
                        title: Text('本次不做', style: style.heading(19)),
                        subtitle: Text(
                          '${meal.items.where((i) => i.skipped).length} 道',
                        ),
                        children: [
                          for (final item in meal.items.where((i) => i.skipped))
                            mealTile(item, true),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (meal != null && !meal.active && journal != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => journal!(meal, true),
                      child: Text(meal.photos.isEmpty ? '补拍合照' : '管理合照'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => journal!(meal, false),
                      child: const Text('查看食记'),
                    ),
                  ),
                ],
              ),
            ),
          if (meal != null && meal.active && meal.items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: table.saving
                      ? null
                      : () => checkDinner(context, table, meal, favorites),
                  child: const Text('确认开饭'),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class AddMenu extends StatefulWidget {
  const AddMenu({super.key, required this.table, required this.favorites});
  final MealTable table;
  final Favorites favorites;
  @override
  State<AddMenu> createState() => _AddMenuState();
}

class _AddMenuState extends State<AddMenu> {
  final menu = GlobalKey<MenuPageState>();
  MealTable get table => widget.table;
  Future<void> inspect(Dish dish) async {
    try {
      final detail = await widget.favorites.repository.detail(dish.id);
      if (!mounted) return;
      final theme = Theme.of(context);
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Theme(
            data: theme,
            child: Scaffold(
              appBar: AppBar(title: Text(detail.name)),
              body: SafeArea(
                child: RecipeView(
                  dish: detail,
                  loadPhoto: widget.favorites.repository.thumbnail,
                ),
              ),
            ),
          ),
        ),
      );
      if (mounted) menu.currentState?.showDish(dish);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请刷新后重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: table,
    builder: (context, _) {
      final target = table.target;
      return Scaffold(
        appBar: menu.currentState?.searching == true
            ? AppBar(
                leading: IconButton(
                  tooltip: '退出搜索',
                  onPressed: menu.currentState!.toggleSearch,
                  icon: const PenIcon('back', Icons.arrow_back),
                ),
                title: menu.currentState!.searchField(),
              )
            : AppBar(
                title: Text(
                  target == null
                      ? '选择菜品'
                      : '给${target.name}加菜 · ${target.date}',
                ),
                actions: [
                  IconButton(
                    onPressed: () => menu.currentState?.toggleSearch(),
                    tooltip: '搜索菜单',
                    icon: const Icon(Icons.search),
                  ),
                ],
              ),
        body: SafeArea(
          child: MenuPage(
            key: menu,
            onSearchChanged: () => setState(() {}),
            favorites: widget.favorites,
            draft: table.draft,
            onRecipe: inspect,
            onLibrary: () => Navigator.pop(context),
            detailAction: (sheet, dish) {
              final item = target?.byDish(dish.id);
              if (item == null) return null;
              if (!item.skipped) {
                return FilledButton(
                  onPressed: null,
                  child: Text('✓ 已在本次${target!.name}中'),
                );
              }
              return OutlinedButton.icon(
                icon: const PenIcon('undo', Icons.undo),
                label: const Text('恢复这道菜'),
                onPressed: () async {
                  final saved = await editPlan(
                    sheet,
                    table,
                    ActionType.item,
                    meal: target,
                    item: item,
                  );
                  if (sheet.mounted && saved != null) Navigator.pop(sheet);
                },
              );
            },
            existing: (dish) {
              final item = target?.byDish(dish.id);
              if (item == null) return null;
              return item.skipped
                  ? TextButton(
                      onPressed: () => editPlan(
                        context,
                        table,
                        ActionType.item,
                        meal: target,
                        item: item,
                      ),
                      child: const Text('恢复'),
                    )
                  : const SizedBox(width: 48, child: Text('餐桌已有'));
            },
            onSubmit: () async {
              final result = await editPlan(context, table, ActionType.submit);
              if (mounted && result != null && context.mounted) {
                Navigator.pop(context);
              }
            },
          ),
        ),
      );
    },
  );
}
