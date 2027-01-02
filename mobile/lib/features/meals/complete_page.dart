import 'table_controls.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import '../../design/feedback.dart';
import '../../design/dish_picture.dart';
import '../account/account_api.dart';
import '../menu/favorites.dart';
import '../menu/menu_page.dart';
import '../recipes/recipes.dart';
import 'checklist.dart';
import 'meals.dart';
import 'photos.dart';

Future<void> checkDinner(
  BuildContext context,
  MealTable table,
  Meal meal,
  Favorites favorites,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    isDismissible: false,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        CompletePage(table: table, meal: meal, favorites: favorites),
  );
}

class CompletePage extends StatefulWidget {
  const CompletePage({
    super.key,
    required this.table,
    required this.meal,
    required this.favorites,
    this.pick = pickPhoto,
  });
  final MealTable table;
  final Meal meal;
  final Favorites favorites;
  final PickPhoto pick;
  @override
  State<CompletePage> createState() => _CompletePageState();
}

class _CompletePageState extends State<CompletePage> {
  MealTable get table => widget.table;
  late final list = Checklist(widget.meal);
  final photos = <PendingPhoto>[];
  final scroll = ScrollController();
  final keys = <String, GlobalKey>{};
  bool uploading = false, saving = false, unknown = false, closing = false;
  String? warning, ended;
  double distance = 0;
  @override
  void initState() {
    super.initState();
    table.addListener(sync);
  }

  @override
  void dispose() {
    table.removeListener(sync);
    scroll.dispose();
    super.dispose();
  }

  void sync() {
    if (!mounted || saving || closing) return;
    final latest = table.current;
    if (latest == null || latest.id != list.meal.id || !latest.active) {
      setState(
        () => ended = latest?.id == list.meal.id
            ? '对方已开饭，返回查看实际清单'
            : '本餐已不可用，请返回餐桌',
      );
    } else if (latest.rev > list.meal.rev) {
      setState(() => list.merge(latest));
    }
  }

  Future<void> close() async {
    if (saving || closing) return;
    closing = true;
    if (ended == null && list.dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('放弃本次核对？'),
          content: Text(unknown ? '开饭结果尚未确认，返回后请刷新餐桌。' : '只丢弃本机核对内容，原餐次会保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('继续核对'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('放弃本次核对'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (discard != true) {
        closing = false;
        sync();
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  void change(VoidCallback f) => setState(() {
    list.dirty = true;
    f();
  });

  final Map<String, Dish> additions = {};
  Future<void> supplement() async {
    final key = GlobalKey<MenuPageState>();
    final theme = Theme.of(context);
    final dish = await Navigator.push<Dish>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Theme(
          data: theme,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('补一道菜'),
              actions: [
                IconButton(
                  tooltip: '搜索菜单',
                  onPressed: () => key.currentState?.toggleSearch(),
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
            body: SafeArea(
              child: MenuPage(
                key: key,
                favorites: widget.favorites,
                onLibrary: () => Navigator.pop(ctx),
                onRecipe: (d) => Navigator.pop(ctx, d),
                heading: '选择实际做的菜',
                existing: (d) {
                  final row = list.rows.where((i) => i.id == d.id).firstOrNull;
                  if (row == null) {
                    return const PenIcon('add', Icons.add_circle_outline);
                  }
                  return Swash(
                    color: row.selected
                        ? RecipeStyle.of(context).accent
                        : Colors.transparent,
                    child: Text(row.selected ? '已勾' : '恢复'),
                  );
                },
                pickOne: (d) => Navigator.pop(ctx, d),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || dish == null || ended != null) return;
    additions[dish.id] = dish;
    final already = list.rows.any((r) => r.id == dish.id && r.selected);
    if (!already) setState(() => list.add(dish));
    feedbackNote(context, already ? '${dish.name}已在清单中' : '已勾选${dish.name}');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = keys[dish.id]?.currentContext;
      if (mounted && ctx != null) Scrollable.ensureVisible(ctx, alignment: .45);
    });
  }

  Future<void> edit(ActualDish item) async {
    var value = item.note ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.name),
        content: SingleChildScrollView(
          child: TextFormField(
            initialValue: value,
            autofocus: true,
            maxLength: 2000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '本次实做备注'),
            onChanged: (s) => value = s,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value.trim()),
            child: const Text('保存备注'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      change(() => item.note = result.isEmpty ? null : result);
    }
  }

  Future<void> confirm() async {
    if (saving) return;
    final checking = unknown;
    final actual = list.actual;
    final ids = [for (final p in photos) p.id!];
    setState(() {
      saving = true;
      warning = null;
    });
    try {
      Meal? result;
      if (!checking) {
        try {
          result = await table.write(
            () => table.api.complete(list.meal, actual, ids),
            show: true,
          );
        } catch (e) {
          if (!mounted) return;
          if (e is AccountError && e.status == 401) return;
          if (e is AccountError &&
              e.status != null &&
              e.status! < 500 &&
              e.status != 410 &&
              e.code != 'revision_conflict') {
            final names = e.paths
                .map((s) => int.tryParse(s.split('.').elementAtOrNull(1) ?? ''))
                .nonNulls
                .where((i) => i >= 0 && i < actual.length)
                .map(
                  (i) => list.rows
                      .firstWhere((r) => r.id == actual[i]['dish_id'])
                      .name,
                );
            warning = '${e.message} ${names.join("、")}';
            return;
          }
          unknown = true;
        }
      }
      if (!mounted) return;
      if (result == null) {
        result = await table.write(
          () => table.api.get(list.meal.id),
          show: true,
        );
        if (!mounted || result == null) return;
        unknown = false;
        if (result.active) {
          list.merge(result);
          warning = '餐次仍在进行，请核对后再确认';
          return;
        }
      }
      if (!mounted) return;
      closing = true;
      feedbackNote(context, '开饭啦，已记入食记', face: 3);
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      if (e is AccountError && e.status == 410) {
        table.forget(list.meal.id);
        ended = '餐次已放弃，请返回餐桌';
        await table.refresh();
      } else {
        unknown = true;
        warning = '还没确认是否成功，请联网后重新核对';
      }
    } finally {
      if (mounted && !closing) setState(() => saving = false);
    }
  }

  Widget itemRow(ActualDish item, int index) {
    final style = RecipeStyle.of(context);
    final dish = list.meal.byDish(item.id);
    final extra = additions[item.id];
    final hints = [
      if (dish == null) '临时补菜' else if (dish.skipped) '原计划不做',
      ?item.note,
      ?item.change,
    ].join(' · ');
    return Ink(
      key: keys.putIfAbsent(item.id, GlobalKey.new),
      color: item.change == null ? null : style.accent.withValues(alpha: .45),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => change(() => item.selected = !item.selected),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Checkbox(
                          value: item.selected,
                          onChanged: (v) => change(() => item.selected = v!),
                        ),
                        DishPicture(
                          name: item.name,
                          width: MediaQuery.sizeOf(context).width < 350
                              ? 42
                              : 54,
                          cover: dish?.cover ?? extra?.cover,
                          cutout: dish?.cutout ?? extra?.cutout,
                          fetch: widget.favorites.repository.thumbnail,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.name, style: style.heading(18)),
                              if (hints.isNotEmpty)
                                Text(
                                  hints,
                                  style: TextStyle(
                                    color: style.muted,
                                    fontSize: 14,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              TableMore<int>(
                tooltip: '核对${item.name}',
                choices: [
                  const (-1, 'edit', Icons.edit_outlined, '口味备注'),
                  if (index > 0) (index - 1, 'up', Icons.arrow_upward, '上移'),
                  if (index < list.rows.length - 1)
                    (index + 1, 'down', Icons.arrow_downward, '下移'),
                ],
                onSelected: (to) {
                  if (!mounted || saving || unknown || ended != null) return;
                  if (to < 0) {
                    edit(item);
                    return;
                  }
                  change(() {
                    list.rows.remove(item);
                    list.rows.insert(to, item);
                  });
                },
              ),
            ],
          ),
          const PaperRule(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final invalid =
        list.count == 0 ||
        list.needsReview ||
        uploading ||
        photos.any((p) => p.id == null);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: close,
            child: const SizedBox(height: 28, width: double.infinity),
          ),
          Expanded(
            child: Material(
              color: style.paper,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: (_) => distance = 0,
                        onVerticalDragUpdate: (d) => distance += d.delta.dy,
                        onVerticalDragEnd: (_) {
                          if (distance > 42) close();
                        },
                        child: Column(
                          children: [
                            Container(
                              width: 44,
                              height: 4,
                              margin: const EdgeInsets.symmetric(vertical: 9),
                              color: style.rule,
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      const Flexible(child: PaperTitle('开饭啦！')),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${list.meal.date.substring(5).replaceFirst("-", "月")}日 · ${list.meal.name}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.right,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: '关闭核对',
                                  onPressed: saving ? null : close,
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: AbsorbPointer(
                          absorbing: saving || unknown || ended != null,
                          child: SingleChildScrollView(
                            controller: scroll,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '实际做了哪些菜？',
                                  style: TextStyle(color: style.muted),
                                ),
                                if (list.meal.note != null)
                                  Text(list.meal.note!),
                                for (int i = 0; i < list.rows.length; i++)
                                  itemRow(list.rows[i], i),
                                OutlinedButton.icon(
                                  onPressed: supplement,
                                  icon: const Icon(Icons.add),
                                  label: const Text('补一道菜'),
                                ),
                                const SizedBox(height: 10),
                                const PaperRule(),
                                const SizedBox(height: 12),
                                const Align(
                                  alignment: Alignment.centerLeft,
                                  child: PaperTitle('给这顿饭留张合照'),
                                ),
                                const SizedBox(height: 8),
                                PhotoPicker(
                                  table: table,
                                  photos: photos,
                                  pick: widget.pick,
                                  changed: () {
                                    change(() {});
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          if (mounted && scroll.hasClients) {
                                            scroll.animateTo(
                                              scroll.position.maxScrollExtent,
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
                                              curve: Curves.easeOut,
                                            );
                                          }
                                        });
                                  },
                                  busy: (v) => setState(() => uploading = v),
                                ),
                                const SizedBox(height: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (ended != null) ...[
                        Text(ended!),
                        FilledButton(
                          onPressed: close,
                          child: const Text('回到餐桌'),
                        ),
                      ] else ...[
                        if (warning != null)
                          Text(
                            warning!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        if (list.needsReview)
                          TextButton(
                            onPressed: () => setState(list.acknowledge),
                            child: const Text('餐桌有变化 · 已核对最新清单'),
                          ),
                        if (list.count == 0) const Text('请至少勾选一道实做菜'),
                        FilledButton(
                          onPressed: saving || (!unknown && invalid)
                              ? null
                              : confirm,
                          child: saving
                              ? PendingAction(
                                  unknown ? '重新核对' : '确认开饭 · ${list.count} 道菜',
                                  operation: '正在核对结果…',
                                )
                              : Text(
                                  unknown ? '重新核对' : '确认开饭 · ${list.count} 道菜',
                                ),
                        ),
                      ],
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
