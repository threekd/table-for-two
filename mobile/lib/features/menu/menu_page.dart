import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/bowls.dart';
import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../account/account_api.dart';
import '../recipes/recipes.dart';
import 'favorites.dart';
import 'selection.dart';

class MenuPage extends StatefulWidget {
  const MenuPage({
    super.key,
    required this.favorites,
    required this.onRecipe,
    required this.onLibrary,
    this.opening = false,
    this.onSearchChanged,
    this.draft,
    this.onSubmit,
    this.onWish,
    this.verify,
    this.existing,
    this.pickOne,
  });
  final Favorites favorites;
  final Future<bool> Function()? verify;
  final ValueChanged<Dish> onRecipe;
  final ValueChanged<Dish>? pickOne;
  final VoidCallback onLibrary;
  final bool opening;
  final VoidCallback? onSearchChanged;
  final MenuDraft? draft;
  final VoidCallback? onSubmit, onWish;
  final Widget? Function(Dish dish)? existing;
  @override
  State<MenuPage> createState() => MenuPageState();
}

class MenuPageState extends State<MenuPage> {
  RecipeRepository get repo => widget.favorites.repository;
  final search = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  final offsets = <String?, double>{};
  final pages = <String?, ({List<Dish> dishes, String? next})>{};
  Map<String, String> categories = {}, tags = {};
  Set<String> filters = {};
  String? category;
  bool only = false, searching = false, busy = false, failed = false;
  int generation = 0, seen = 0;
  Timer? timer;
  bool get filtered =>
      only ||
      filters.isNotEmpty ||
      category != null ||
      search.text.trim().isNotEmpty;
  bool get supportsFavorites => repo.session.features.contains('favorites');
  @override
  void initState() {
    super.initState();
    seen = widget.favorites.changes;
    widget.favorites.addListener(saved);
    refresh();
  }

  void saved() {
    if (seen == widget.favorites.changes) return;
    seen = widget.favorites.changes;
    if (only) refresh();
  }

  @override
  void dispose() {
    widget.favorites.removeListener(saved);
    timer?.cancel();
    search.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> manualRefresh() async {
    if (widget.verify != null && !await widget.verify!()) return;
    if (mounted) await refresh();
  }

  Future<void> refresh() async {
    final active = pages[category];
    pages.clear();
    if (active != null) pages[category] = active;
    offsets.clear();
    await load(taxonomy: true);
  }

  Future<void> load({bool more = false, bool taxonomy = false}) async {
    timer?.cancel();
    final request = ++generation;
    final read = widget.favorites.beginRead();
    final previous = more ? pages[category] : null;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (taxonomy || categories.isEmpty) {
        final result = await Future.wait([
          repo.taxonomy('categories'),
          repo.taxonomy('tags'),
        ]);
        if (!mounted || request != generation) return;
        categories = {'': '全部', ...result.first, 'unassigned': '未分类'};
        tags = result.last;
        filters.retainAll(tags.keys);
        if (!categories.containsKey(category ?? '')) category = null;
      }
      final found = <String, Dish>{
        for (final dish in previous?.dishes ?? <Dish>[]) dish.id: dish,
      };
      String? cursor = previous?.next;
      do {
        final page = await repo.list(
          menu: true,
          category: category,
          search: search.text,
          tags: filters,
          favoritesOnly: only,
          cursor: cursor,
        );
        if (!mounted || request != generation) return;
        widget.favorites.accept(page.dishes, read);
        for (final dish in page.dishes) {
          found[dish.id] = dish;
        }
        if (cursor != null && page.next == cursor) {
          throw const AccountError('分页异常');
        }
        cursor = page.next;
      } while (found.isEmpty && cursor != null);
      pages[category] = (dishes: found.values.toList(), next: cursor);
    } catch (e) {
      if (!mounted || request != generation) return;
      if (e is AccountError && e.status == 401) {
        await widget.favorites.expired();
        return;
      }
      failed = true;
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }

  void reset({bool delayed = false}) {
    timer?.cancel();
    generation++;
    pages.clear();
    offsets.clear();
    if (scroll.hasClients) scroll.jumpTo(0);
    if (delayed) {
      setState(() {
        busy = true;
        failed = false;
      });
      timer = Timer(const Duration(milliseconds: 280), () => load());
    } else {
      load();
    }
  }

  void clear() {
    only = false;
    category = null;
    filters.clear();
    search.clear();
    searching = false;
    widget.onSearchChanged?.call();
    focus.unfocus();
    reset();
  }

  void switchCategory(String key) {
    final next = key.isEmpty ? null : key;
    if (next == category) return;
    timer?.cancel();
    if (scroll.hasClients) offsets[category] = scroll.offset;
    generation++;
    setState(() {
      category = next;
      failed = false;
      busy = false;
    });
    if (!pages.containsKey(category)) load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients && category == next) {
        scroll.jumpTo(
          (offsets[next] ?? 0).clamp(0.0, scroll.position.maxScrollExtent),
        );
      }
    });
  }

  void toggleSearch() {
    setState(() => searching = !searching);
    widget.onSearchChanged?.call();
    if (searching) {
      focus.requestFocus();
    } else {
      focus.unfocus();
    }
  }

  Future<void> selectTags() async {
    final pending = {...filters};
    final selection = await showModalBottomSheet<Set<String>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('标签筛选'), subtitle: Text('同时符合所有已选标签')),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final entry in tags.entries)
                        FilterChip(
                          label: Text(entry.value),
                          selected: pending.contains(entry.key),
                          onSelected: (v) => update(() {
                            if (v) {
                              pending.add(entry.key);
                            } else {
                              pending.remove(entry.key);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => update(pending.clear),
                      child: const Text('清空标签'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, pending),
                      child: const Text('应用'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && selection != null) {
      filters = selection;
      reset();
    }
  }

  Future<void> showDish(Dish dish) async {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 26),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    dish.name,
                    style: RecipeStyle.of(ctx).heading(26),
                  ),
                ),
                FavoriteButton(widget.favorites, dish),
                if (widget.draft != null)
                  widget.existing?.call(dish) ??
                      PickButton(widget.draft!, dish),
              ],
            ),
            if (dish.summary?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(dish.summary!),
              ),
            if (dish.ingredients.isNotEmpty)
              Text('主料　${dish.ingredients.join(' · ')}'),
            if (dish.flavor != null) Text('口味　${dish.flavor}'),
            if (dish.tags.isNotEmpty) Text('标签　${dish.tags.join(' · ')}'),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('查看菜谱'),
            ),
          ],
        ),
      ),
    );
    if (choice == true && mounted) widget.onRecipe(dish);
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final page = pages[category];
    final items = page?.dishes ?? <Dish>[];
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        430;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (searching)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(
              controller: search,
              focusNode: focus,
              onChanged: (_) => reset(delayed: true),
              onSubmitted: (_) => toggleSearch(),
              decoration: InputDecoration(
                isDense: true,
                hintText: '搜索菜名或食材',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: '清空搜索',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    search.clear();
                    reset();
                  },
                ),
              ),
            ),
          ),
        if (!searching && !compact)
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Swash(
              color: style.marker,
              underline: true,
              child: Text('今天想吃什么？', style: style.heading(28)),
            ),
          ),
        if (!compact || !searching)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              spacing: 8,
              children: [
                if (supportsFavorites)
                  FilterChip(
                    showCheckmark: false,
                    avatar: Icon(
                      only ? Icons.favorite : Icons.favorite_border,
                      size: 18,
                    ),
                    label: const Text('只看收藏'),
                    selected: only,
                    onSelected: (v) {
                      only = v;
                      reset();
                    },
                  ),
                if (tags.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Icons.tune, size: 17),
                    label: Text(
                      filters.isEmpty ? '标签' : '标签 · ${filters.length}',
                    ),
                    onPressed: selectTags,
                  ),
                if (!searching && search.text.trim().isNotEmpty)
                  InputChip(
                    label: Text(search.text),
                    onPressed: toggleSearch,
                    onDeleted: () {
                      search.clear();
                      reset();
                    },
                  ),
                if (filtered)
                  TextButton(onPressed: clear, child: const Text('清空筛选')),
              ],
            ),
          ),
        SizedBox(
          height: 2,
          child: busy || widget.opening
              ? const LinearProgressIndicator()
              : null,
        ),
        if (failed)
          TextButton(
            onPressed: manualRefresh,
            child: const Text('暂时无法加载菜单 · 重试'),
          ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 77,
                child: ListView.separated(
                  itemCount: categories.length,
                  separatorBuilder: (_, _) => _Rule(style, true),
                  itemBuilder: (_, i) {
                    final entry = categories.entries.elementAt(i);
                    final chosen = entry.key == (category ?? '');
                    final title = Text(
                      entry.value,
                      textAlign: TextAlign.center,
                      style: style.heading(18),
                    );
                    return Semantics(
                      selected: chosen,
                      button: true,
                      child: InkWell(
                        onTap: () => switchCategory(entry.key),
                        child: Container(
                          alignment: Alignment.center,
                          constraints: const BoxConstraints(minHeight: 62),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: chosen
                              ? Swash(color: style.accent, child: title)
                              : title,
                        ),
                      ),
                    );
                  },
                ),
              ),
              VerticalDivider(
                width: 1,
                color: style.rule.withValues(alpha: .22),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: manualRefresh,
                  child: ListView.separated(
                    controller: scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: items.length + 1,
                    separatorBuilder: (_, _) => _Rule(style, false),
                    itemBuilder: (context, i) {
                      if (i < items.length) return tile(items[i], style);
                      if (busy || failed) return const SizedBox.shrink();
                      if (page?.next != null) {
                        return TextButton(
                          onPressed: () => load(more: true),
                          child: const Text('加载更多'),
                        );
                      }
                      if (items.isNotEmpty) return const SizedBox(height: 22);
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(10, 40, 10, 10),
                        child: Column(
                          children: [
                            const CustomPaint(
                              size: Size(105, 62),
                              painter: Bowls(),
                            ),
                            Text(
                              filtered ? '没有匹配的菜品' : '还没有上架的菜',
                              style: style.heading(19),
                            ),
                            if (widget.onWish != null)
                              TextButton.icon(
                                onPressed: widget.onWish,
                                icon: const Icon(Icons.auto_awesome_outlined),
                                label: const Text('许个愿'),
                              ),
                            TextButton(
                              onPressed: filtered ? clear : widget.onLibrary,
                              child: Text(
                                filtered
                                    ? '清空筛选'
                                    : widget.pickOne == null
                                    ? '去看菜谱库'
                                    : '返回核对',
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        if (widget.draft != null)
          ListenableBuilder(
            listenable: widget.draft!,
            builder: (_, _) => Row(
              children: [
                Expanded(child: DraftBar(widget.draft!)),
                if (widget.onSubmit != null && widget.draft!.length > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: FilledButton(
                      onPressed: widget.onSubmit,
                      child: const Text('加入餐桌'),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget tile(Dish dish, RecipeStyle style) {
    final pictureWidth = MediaQuery.sizeOf(context).width < 360 ? 76.0 : 98.0;
    return InkWell(
      key: ValueKey(dish.id),
      onTap: () =>
          widget.pickOne != null ? widget.pickOne!(dish) : showDish(dish),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
        child: Row(
          children: [
            SizedBox(
              width: pictureWidth,
              height: pictureWidth,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  DishPicture(
                    width: pictureWidth,
                    fetch: repo.thumbnail,
                    cover: dish.cover,
                    cutout: dish.cutout,
                  ),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: FavoriteButton(widget.favorites, dish),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dish.name,
                    style: style.heading(22),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (dish.ingredients.isNotEmpty)
                    Text(
                      dish.ingredients.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: style.muted),
                    ),
                  if (dish.flavor != null)
                    Swash(
                      color: style.portion,
                      underline: true,
                      child: Text(
                        dish.flavor!,
                        style: style.heading(16),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            if (widget.draft != null)
              widget.existing?.call(dish) ?? PickButton(widget.draft!, dish),
          ],
        ),
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule(this.style, this.category);
  final RecipeStyle style;
  final bool category;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: SizedBox(
      height: 1,
      child: style.painted
          ? CustomPaint(painter: _Dash(style, category))
          : Divider(color: style.rule),
    ),
  );
}

class _Dash extends CustomPainter {
  _Dash(this.style, this.category);
  final RecipeStyle style;
  final bool category;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = category ? style.ink : style.rule.withValues(alpha: .65)
      ..strokeWidth = category ? 1.6 : 1
      ..strokeCap = StrokeCap.round;
    for (double x = 0; x < size.width - 5; x += category ? 10 : 5) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + (category ? 5 : 0.6), category ? (x % 3 - 1) * .55 : 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Dash old) =>
      old.category != category || old.style != style;
}
