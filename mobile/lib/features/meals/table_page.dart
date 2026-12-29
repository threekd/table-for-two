import 'dart:async';

import 'table_controls.dart';
import '../journal/records.dart' show showOriginal;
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

class TablePage extends StatefulWidget {
  const TablePage({
    super.key,
    required this.table,
    required this.favorites,
    required this.toMenu,
    this.create,
    required this.read,
    this.journal,
    this.served,
  });
  final Widget Function(Meal)? served;
  final MealTable table;
  final Favorites favorites;
  final VoidCallback toMenu;
  final VoidCallback? create;
  final void Function(Meal, bool)? journal;
  final void Function(Meal, String?) read;

  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  MealTable get table => widget.table;
  Favorites get favorites => widget.favorites;
  VoidCallback? get create => widget.create;
  VoidCallback get toMenu => widget.toMenu;
  void Function(Meal, bool)? get journal => widget.journal;
  void Function(Meal, String?) get read => widget.read;
  Timer? timer;
  (Meal, MealItem)? undo;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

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
      final saved = await table.write(
        () => table.api.patch(meal, {
          'edit': [
            {'item_id': item.id, 'is_skipped': true},
          ],
        }),
      );
      if (!mounted || saved == null) return;
      timer?.cancel();
      setState(() => undo = (saved, item));
      timer = Timer(
        const Duration(seconds: 3),
        () => setState(() => undo = null),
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
      final previous = meal != null && meal.date != table.today;
      final multi = !previous && table.todayMeals.length > 1;
      final date = meal?.date ?? table.today;
      final skipped = meal?.items.where((i) => i.skipped).toList() ?? [];
      Future<void> edit(Meal m, ActionType a, [MealItem? i]) async {
        final result = await editPlan(context, table, a, meal: m, item: i);
        if (!context.mounted || result == null) return;
        if (a == ActionType.item) {
          feedbackNote(context, '备注已保存');
        } else {
          await table.refresh();
        }
      }

      Widget mealTile(MealItem item, bool omitted) {
        final m = meal!;
        return InkWell(
          key: ValueKey(item.id),
          onTap: m.active && !omitted && !item.simple
              ? () => read(m, item.dishId)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                DishPicture(
                  name: item.name,
                  width: omitted || !m.active ? 50 : 64,
                  cover: item.cover,
                  cutout: item.cutout,
                  fetch: favorites.repository.thumbnail,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name, style: style.heading(omitted ? 16 : 19)),
                      if (!item.listed && m.active) const Text('已下架'),
                      if (item.note?.isNotEmpty == true)
                        InkWell(
                          onTap: m.active && !omitted
                              ? () => edit(m, ActionType.item, item)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text(
                              item.note!,
                              maxLines: omitted || !m.active ? null : 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: style.muted,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (m.active)
                  if (omitted)
                    OutlinedButton(
                      onPressed: table.saving
                          ? null
                          : () => restore(context, m, item),
                      child: const Text('恢复'),
                    )
                  else
                    TableMore<int>(
                      tooltip: '编辑${item.name}',
                      choices: [
                        (0, 'edit', Icons.edit_outlined, '口味备注'),
                        if (!item.simple)
                          (1, 'book', Icons.menu_book_outlined, '查看菜谱'),
                        (2, 'remove', Icons.remove_circle_outline, '本次不做'),
                      ],
                      onSelected: (v) {
                        if (!context.mounted || table.saving) return;
                        if (v == 0) edit(m, ActionType.item, item);
                        if (v == 1) read(m, item.dishId);
                        if (v == 2) skip(context, m, item);
                      },
                    ),
              ],
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => table.manualRefresh(),
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (n) {
                  if (mounted &&
                      n.depth == 0 &&
                      n.metrics.axis == Axis.vertical &&
                      table.current?.id == meal?.id) {
                    table.compactTitle.value =
                        n.metrics.pixels >
                        (multi ? 110 : 64) + (table.earlier.isEmpty ? 0 : 48);
                  }
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                      table.compactTitle.value =
                          n.metrics.pixels >
                          (multi ? 110 : 64) + (table.earlier.isEmpty ? 0 : 48);
                    }
                    return false;
                  },
                  child: ListView(
                    key: PageStorageKey('meal-${meal?.id}'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                    children: [
                      if (date != null)
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: PaperTitle(
                                  previous
                                      ? date
                                      : '今天 · ${date.substring(5).replaceFirst('-', '月')}日',
                                ),
                              ),
                            ),
                            if (previous)
                              TextButton(
                                onPressed: table.selectToday,
                                child: const Text('回到今天'),
                              )
                            else
                              Transform.rotate(
                                angle: -.12,
                                child: const PenIcon(
                                  'calendar',
                                  Icons.calendar_month_outlined,
                                  size: 36,
                                ),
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
                      if (table.earlier.isNotEmpty && !previous)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.history),
                          trailing: const Icon(Icons.chevron_right),
                          title: Text('之前未完成（${table.earlier.length}）'),
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            builder: (ctx) => SheetFrame(
                              header: const PaperTitle('之前未完成'),
                              body: ListView(
                                shrinkWrap: true,
                                children: [
                                  for (final old in table.earlier)
                                    ListTile(
                                      title: Text(old.label),
                                      subtitle: Text(old.names.join('、')),
                                      trailing: Text('${old.count} 道'),
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        table.switchMeal(old);
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (multi) MealTabs(table),
                      if (meal == null &&
                          (!table.loading || table.lastRead != null) &&
                          (table.error == null || table.lastRead != null)) ...[
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * .1,
                        ),
                        const Center(child: Scene(2, width: 255)),
                        Center(
                          child: Text('今天还没有餐次', style: style.heading(22)),
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: FilledButton(
                            onPressed: toMenu,
                            child: const Text('去菜单点餐'),
                          ),
                        ),
                        if (create != null)
                          TextButton(
                            onPressed: create,
                            child: const Text('新建餐次'),
                          ),
                      ],
                      if (meal != null && !meal.active && widget.served != null)
                        widget.served!(meal)
                      else if (meal != null) ...[
                        NotePaper(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Swash(
                                        color: multi && meal.active
                                            ? Colors.transparent
                                            : style.accent,
                                        underline: meal.name.length > 7,
                                        child: Text(
                                          multi && meal.active
                                              ? '菜品清单'
                                              : meal.name,
                                          style: style.heading(22),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!meal.active)
                                    Swash(
                                      color: const Color(0x33649b44),
                                      child: const Text('已完成 ✓'),
                                    ),
                                  Text(
                                    '${meal.count} 道菜',
                                    style: style.heading(17),
                                  ),
                                  if (meal.active)
                                    TableMore<ActionType>(
                                      tooltip: '餐次操作',
                                      danger: true,
                                      choices: const [
                                        (
                                          ActionType.meal,
                                          'edit',
                                          Icons.edit_outlined,
                                          '编辑餐次',
                                        ),
                                        (
                                          ActionType.abandon,
                                          'remove',
                                          Icons.remove_circle_outline,
                                          '放弃餐次',
                                        ),
                                      ],
                                      onSelected: (a) => edit(meal, a),
                                    ),
                                ],
                              ),
                              if (meal.note != null)
                                InkWell(
                                  onTap: meal.active
                                      ? () => editPlan(
                                          context,
                                          table,
                                          ActionType.meal,
                                          meal: meal,
                                          focusNote: true,
                                        )
                                      : null,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      children: [
                                        const PenIcon(
                                          'edit',
                                          Icons.edit_outlined,
                                          size: 17,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(child: Text(meal.note!)),
                                      ],
                                    ),
                                  ),
                                ),
                              if (!meal.active && meal.photos.isNotEmpty)
                                AspectRatio(
                                  aspectRatio: 1.85,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(9),
                                    child: PageView(
                                      children: [
                                        for (final id in meal.photos)
                                          InkWell(
                                            onTap: () => showOriginal(
                                              context,
                                              favorites.repository,
                                              id,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.cover,
                                              child: DishPicture(
                                                cover: id,
                                                width: 370,
                                                fetch: favorites
                                                    .repository
                                                    .thumbnail,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (meal.active && meal.count == 0) ...[
                                if (skipped.isEmpty)
                                  const Center(child: Scene(3, width: 140)),
                                Center(
                                  child: Text(
                                    skipped.isEmpty
                                        ? '${meal.name}还没选菜'
                                        : '这顿饭暂时没有要做的菜',
                                    style: style.heading(17),
                                  ),
                                ),
                              ],
                              const PaperRule(),
                              for (final item in meal.items.where(
                                (i) => !i.skipped,
                              )) ...[mealTile(item, false), const PaperRule()],
                              if (!meal.active)
                                const Center(child: Text('♡ 已记入食记')),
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
                                    if (meal.items.any(
                                      (i) => !i.skipped && !i.simple,
                                    ))
                                      TextButton.icon(
                                        onPressed: () => read(meal, null),
                                        icon: const PenIcon(
                                          'book',
                                          Icons.menu_book,
                                          size: 18,
                                        ),
                                        label: Text(
                                          '查看菜谱',
                                          style: TextStyle(
                                            color: style.muted,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (meal.active && skipped.isNotEmpty)
                          SkippedGroup(
                            key: ValueKey(meal.id),
                            only: meal.count == 0,
                            rows: [for (final i in skipped) mealTile(i, true)],
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (undo != null &&
              meal?.active == true &&
              meal?.id == undo!.$1.id &&
              meal?.byDish(undo!.$2.dishId)?.skipped == true)
            Material(
              color: style.paper,
              child: ListTile(
                dense: true,
                title: Text('${undo!.$2.name}已移至本次不做'),
                trailing: TextButton(
                  onPressed: () {
                    final u = undo!;
                    timer?.cancel();
                    setState(() => undo = null);
                    if (meal!.rev == u.$1.rev) {
                      restore(context, u.$1, u.$2);
                    } else {
                      feedbackNote(context, '餐桌已更新，请核对后再恢复');
                    }
                  },
                  child: Swash(
                    color: style.marker,
                    underline: true,
                    child: const Text('撤销'),
                  ),
                ),
              ),
            ),
          if (meal != null &&
              !meal.active &&
              widget.served == null &&
              journal != null)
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
          if (meal != null && meal.active && meal.count > 0)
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
                title: Text(target == null ? '选择菜品' : '给${target.name}加菜'),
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
            heading: target == null
                ? null
                : '${target.date == table.today ? "今天" : target.date} · 已有 ${target.count} 道',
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
                  : Swash(
                      color: RecipeStyle.of(context).accent,
                      child: const Text('已有'),
                    );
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
