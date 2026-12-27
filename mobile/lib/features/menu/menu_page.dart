import '../../design/feedback.dart';

import 'dart:async';
import 'dart:math' as math;

import 'menu_index.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../account/account_api.dart';
import '../recipes/recipes.dart';
import 'favorites.dart';
import 'selection.dart';
import 'dish_sheet.dart';

part 'grouped_menu.dart';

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
    this.onHistory,
    this.verify,
    this.existing,
    this.heading,
    this.detailAction,
    this.pickOne,
  });
  final Favorites favorites;
  final Future<bool> Function()? verify;
  final ValueChanged<Dish> onRecipe;
  final ValueChanged<Dish>? pickOne, onHistory;
  final VoidCallback onLibrary;
  final bool opening;
  final VoidCallback? onSearchChanged;
  final MenuDraft? draft;
  final VoidCallback? onSubmit, onWish;
  final String? heading;
  final Widget? Function(Dish dish)? existing;
  final Widget? Function(BuildContext context, Dish dish)? detailAction;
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
  bool viewing = false, refreshOnClose = false;
  String? lastDish;
  double lastOffset = 0;
  final consumed = <String?, Set<String>>{};
  bool legacy = false;
  bool get modern => !legacy && repo.session.features.contains('menu_snapshot');
  MenuIndex? index;
  bool scrolling = false;
  Timer? settle;
  Json? deferred;
  int deferredRead = 0;
  void installSnapshot(Json data, int read) {
    final fresh = MenuIndex(data);
    widget.draft?.reconcile(fresh.dishes);
    if (scrolling && index != null) {
      deferred = data;
      deferredRead = read;
      return;
    }
    deferred = null;
    widget.favorites.accept(fresh.dishes, read);
    index = fresh;
    tags = fresh.tags;
    filters.retainAll(tags.keys);
    rebuildMatches();
    setState(() {});
  }

  bool handleScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification) {
      settle?.cancel();
      scrolling = true;
    }
    if (n is ScrollEndNotification) {
      settle?.cancel();
      settle = Timer(const Duration(milliseconds: 120), () {
        scrolling = false;
        if (mounted && deferred != null && !viewing) {
          installSnapshot(deferred!, deferredRead);
        }
      });
    }
    return false;
  }

  Color tagColor(String id, RecipeStyle style) {
    final shade = index?.tones[id];
    const palette = [
      0xffe4f1d9,
      0xffffe7ce,
      0xfffff0c4,
      0xffffdfd5,
      0xffede4f6,
      0xffdcedfa,
      0xfff9e0eb,
      0xffeee3da,
    ];
    return shade == null
        ? style.accent
        : Color(palette[shade % palette.length]);
  }

  String term = '';
  List<Dish> matches = [];
  Timer? retry;
  bool liked(Dish d) => widget.favorites.value(d) == true;
  List<Dish> matching(Set<String> selected) =>
      index?.match(term, selected, only ? liked : null) ?? [];
  void rebuildMatches() {
    matches = matching(filters);
  }

  Future<void> syncMenu(bool force) async {
    if (busy) return;
    final seq = ++generation;
    final read = widget.favorites.beginRead();
    final changes = widget.favorites.changes;
    setState(() => busy = true);
    void accept(Json data) {
      if (!mounted || seq != generation) return;
      installSnapshot(data, read);
    }

    try {
      if (index == null) {
        final old = await repo.api
            .cacheFor(repo.session)
            ?.peek('snapshot:1:menu');
        if (old != null) {
          try {
            accept(old.value);
          } catch (_) {
            /* discard incompatible cache */
          }
        }
      }
      final data = await repo.api.menuSnapshot(repo.session, force: force);
      if (!mounted || seq != generation) return;
      if (changes != widget.favorites.changes || viewing) {
        refreshOnClose = true;
        return;
      }
      accept(data);
      failed = false;
      fetched = DateTime.now();
      retry?.cancel();
    } catch (e) {
      if (!mounted) return;
      if (e is AccountError && e.status == 401) {
        await widget.favorites.expired();
        return;
      }
      if (e is AccountError && e.status == 404) {
        legacy = true;
        busy = false;
        await refresh();
        return;
      }
      failed = true;
      retry?.cancel();
      retry = Timer(const Duration(seconds: 15), () {
        if (mounted &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          refresh();
        }
      });
    } finally {
      if (mounted && seq == generation) {
        setState(() => busy = false);
        if (refreshOnClose && !viewing) {
          refreshOnClose = false;
          unawaited(refresh());
        }
      }
    }
  }

  void moreIfNear() {
    if (!mounted ||
        busy ||
        failed ||
        !scroll.hasClients ||
        scroll.position.extentAfter > 210 ||
        pages[category]?.next == null) {
      return;
    }
    load(more: true);
  }

  bool get filtered =>
      only ||
      filters.isNotEmpty ||
      category != null ||
      search.text.trim().isNotEmpty;
  bool get supportsFavorites => repo.session.features.contains('favorites');
  @override
  void initState() {
    super.initState();
    scroll.addListener(moreIfNear);
    seen = widget.favorites.changes;
    widget.favorites.addListener(saved);
    initial();
  }

  DateTime? fetched;
  Future<void> initial() async {
    if (modern) {
      await syncMenu(true);
      return;
    }
    final cache = repo.api.cacheFor(repo.session);
    if (cache != null) {
      final prior = await Future.wait([
        cache.peek('categories'),
        cache.peek('tags'),
        cache.peek('dishes?is_listed=true'),
      ]);
      if (!mounted || generation != 0) return;
      if (prior.every((v) => v != null)) {
        try {
          final data = prior[2]!.value;
          setState(() {
            categories = {
              '': '全部',
              for (final c in rows(prior[0]!.value, 'items'))
                c['id'] as String: c['name'] as String,
              if (rows(data, 'items').any((d) => d['category'] == null))
                'unassigned': '未分类',
            };
            tags = {
              for (final t in rows(prior[1]!.value, 'items'))
                t['id'] as String: t['name'] as String,
            };
            pages[null] = (
              dishes: rows(data, 'items').map(Dish.new).toList(),
              next: data['next_cursor'] as String?,
            );
          });
        } catch (_) {}
      }
    }
    if (mounted) await refresh(force: false);
  }

  void ifStale({bool resumed = false}) {
    if (!busy &&
        (failed ||
            fetched == null ||
            DateTime.now().difference(fetched!) >=
                Duration(seconds: modern ? (resumed ? 60 : 180) : 300))) {
      refresh();
    }
  }

  void saved() {
    if (seen == widget.favorites.changes) return;
    seen = widget.favorites.changes;
    if (modern) {
      if (viewing) {
        refreshOnClose = true;
      } else {
        setState(rebuildMatches);
        refresh();
      }
      return;
    }
    if (only) {
      if (viewing) {
        refreshOnClose = true;
      } else {
        refresh();
      }
    }
  }

  @override
  void dispose() {
    widget.favorites.removeListener(saved);
    timer?.cancel();
    retry?.cancel();
    settle?.cancel();
    search.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> manualRefresh() async {
    if (widget.verify != null && !await widget.verify!()) return;
    if (mounted) {
      if (scroll.hasClients) {
        busy = true;
        scroll.jumpTo(0);
      }
      await refresh();
    }
  }

  Future<void> refresh({bool force = true}) async {
    if (modern) {
      await syncMenu(force);
      return;
    }
    final active = pages[category];
    pages.clear();
    if (active != null) pages[category] = active;
    offsets.clear();
    await load(taxonomy: true, force: force);
  }

  Future<void> load({
    bool more = false,
    bool taxonomy = false,
    bool force = false,
  }) async {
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
          repo.taxonomy('categories', force: force),
          repo.taxonomy('tags', force: force),
        ]);
        if (!mounted || request != generation) return;
        categories = {
          '': '全部',
          ...result.first,
          if (categories.containsKey('unassigned')) 'unassigned': '未分类',
        };
        tags = result.last;
        filters.retainAll(tags.keys);
        if (!categories.containsKey(category ?? '')) category = null;
      }
      final found = <String, Dish>{
        for (final dish in previous?.dishes ?? <Dish>[]) dish.id: dish,
      };
      String? cursor = previous?.next;
      final visited = more ? {...?consumed[category]} : <String>{};
      do {
        if (cursor != null && !visited.add(cursor)) {
          throw const AccountError('分页异常');
        }
        final page = await repo.list(
          menu: true,
          force: force,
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
        if (page.next != null && visited.contains(page.next)) {
          throw const AccountError('分页异常');
        }
        cursor = page.next;
      } while (found.isEmpty && cursor != null);
      if (!filtered && found.values.any((d) => d.category == null)) {
        categories['unassigned'] = '未分类';
      } else if (!filtered && cursor == null) {
        categories.remove('unassigned');
      } else if (taxonomy) {
        // The first page or a filtered result cannot prove the category is empty.
        unawaited(checkUnassigned(categories, force));
      }
      if (taxonomy) fetched = DateTime.now();
      consumed[category] = visited;
      WidgetsBinding.instance.addPostFrameCallback((_) => moreIfNear());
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

  Future<void> checkUnassigned(Map<String, String> current, bool force) async {
    try {
      final page = await repo.list(
        menu: true,
        category: 'unassigned',
        force: force,
      );
      if (!mounted || !identical(current, categories)) return;
      if (page.dishes.isNotEmpty) {
        setState(() => categories['unassigned'] = '未分类');
      } else if (page.next == null) {
        setState(() => categories.remove('unassigned'));
        if (category == 'unassigned') {
          category = null;
          reset();
        }
      }
    } on AccountError catch (e) {
      if (mounted && e.status == 401) await widget.favorites.expired();
    }
  }

  void reset({bool delayed = false}) {
    if (modern) {
      timer?.cancel();
      void update() {
        if (!mounted || !search.value.composing.isCollapsed) return;
        setState(() {
          term = search.text.trim().toLowerCase();
          rebuildMatches();
        });
      }

      if (delayed) {
        timer = Timer(const Duration(milliseconds: 250), update);
      } else {
        update();
      }
      return;
    }
    timer?.cancel();
    generation++;
    pages.clear();
    offsets.clear();
    if (scroll.hasClients) {
      busy = true;
      scroll.jumpTo(0);
    }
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
    if (next == category) {
      if (scroll.hasClients) {
        scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
      return;
    }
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
    if (searching && modern) {
      search.clear();
      reset();
    }
    setState(() => searching = !searching);
    widget.onSearchChanged?.call();
    if (searching) {
      focus.requestFocus();
    } else {
      focus.unfocus();
    }
  }

  Future<void> selectTags() async {
    focus.unfocus();
    final pending = {...filters};
    if (modern) viewing = true;
    final selection = await showModalBottomSheet<Set<String>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final results = matching(pending);
          final counts = index?.counts(results) ?? {};
          return SheetFrame(
            header: const SheetTitle('按标签筛选'),
            body: SingleChildScrollView(
              child: LayoutBuilder(
                builder: (context, box) {
                  final style = RecipeStyle.of(context);
                  final cols =
                      box.maxWidth < 312 ||
                          MediaQuery.textScalerOf(context).scale(15) > 18
                      ? 2
                      : 3;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final entry in tags.entries)
                        SizedBox(
                          width: (box.maxWidth - (cols - 1) * 10) / cols,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              backgroundColor: pending.contains(entry.key)
                                  ? tagColor(entry.key, style)
                                  : null,
                              side: BorderSide(color: style.rule, width: .8),
                            ),
                            onPressed:
                                modern &&
                                    !pending.contains(entry.key) &&
                                    (counts[entry.key] ?? 0) == 0
                                ? null
                                : () => update(() {
                                    if (!pending.remove(entry.key)) {
                                      pending.add(entry.key);
                                    }
                                  }),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (pending.contains(entry.key))
                                  const PenIcon('check', Icons.check, size: 16),
                                Flexible(
                                  child: Text(
                                    modern
                                        ? '${entry.value} ${counts[entry.key] ?? 0}'
                                        : entry.value,
                                    style: style.heading(16),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PaperRule(),
                Text(
                  pending.isEmpty
                      ? '可选择多个标签'
                      : '已选 ${pending.length} 个标签，菜品需同时符合。',
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => update(pending.clear),
                        child: const Text('重置'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, pending),
                        child: Text(
                          modern ? '查看 ${results.length} 道菜' : '查看结果',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (modern && mounted) {
      viewing = false;
      if (refreshOnClose || deferred != null) {
        refreshOnClose = false;
        refresh();
      }
    }
    if (mounted && selection != null) {
      filters = selection;
      reset();
    }
  }

  Future<void> showDish(Dish dish, {String? failure}) async {
    if (viewing) return;
    viewing = true;
    final controller = ScrollController(
      initialScrollOffset: lastDish == dish.id ? lastOffset : 0,
    );
    var offset = 0.0;
    controller.addListener(() {
      offset = controller.offset;
    });
    focus.unfocus();
    final choice = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (ctx) => DishSheet(
        dish,
        widget.favorites,
        draft: widget.draft,
        scroll: controller,
        onHistory: widget.onHistory == null
            ? null
            : () => widget.onHistory!(dish),
        existing:
            widget.detailAction?.call(ctx, dish) ?? widget.existing?.call(dish),
        failure: failure,
        onSelection: () {
          Navigator.pop(ctx);
          togglePick(context, widget.draft!, dish);
        },
      ),
    );
    lastDish = choice == true ? dish.id : null;
    lastOffset = offset;
    controller.dispose();
    viewing = false;
    if (!mounted) return;
    if (modern && only) setState(rebuildMatches);
    if (refreshOnClose || deferred != null) {
      refreshOnClose = false;
      refresh();
    }
    if (choice == true) widget.onRecipe(dish);
  }

  Widget searchField() => TextField(
    controller: search,
    focusNode: focus,
    autofocus: true,
    textInputAction: TextInputAction.search,
    onChanged: (_) => reset(delayed: true),
    onSubmitted: (_) => focus.unfocus(),
    decoration: InputDecoration(
      isDense: true,
      hintText: '搜索菜名或食材',
      prefixIcon: const PenIcon('search', Icons.search, size: 19),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
      suffixIcon: IconButton(
        tooltip: '清空搜索',
        icon: const PenIcon('close', Icons.close, size: 18),
        onPressed: () {
          search.clear();
          reset();
          focus.requestFocus();
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final page = pages[category];
    final items = modern ? matches : page?.dishes ?? <Dish>[];
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        430;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (searching && widget.onSearchChanged == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: searchField(),
          ),
        if (!compact || !searching)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final narrow = bounds.maxWidth < 330;
                final titleSize = narrow
                    ? 19.0
                    : bounds.maxWidth < 360
                    ? 22.0
                    : 25.0;
                final font = style.heading(narrow ? 14 : 15);
                return SizedBox(
                  width: bounds.maxWidth,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    children: [
                      if (!searching && !compact)
                        Swash(
                          color: style.marker,
                          underline: true,
                          child: Text(
                            widget.heading ?? '今天想吃什么？',
                            style: style.heading(titleSize),
                          ),
                        ),
                      Wrap(
                        spacing: 7,
                        children: [
                          if (supportsFavorites)
                            _FilterPill(
                              active: only,
                              onTap: () {
                                only = !only;
                                reset();
                              },
                              children: [
                                if (only)
                                  const Icon(
                                    Icons.favorite,
                                    color: Color(0xffdf4738),
                                    size: 16,
                                  )
                                else
                                  const PenIcon(
                                    'heart',
                                    Icons.favorite_border,
                                    size: 16,
                                  ),
                                Text('只看收藏', style: font),
                              ],
                            ),
                          if (tags.isNotEmpty)
                            _FilterPill(
                              active: filters.isNotEmpty,
                              onTap: selectTags,
                              children: [
                                Text(
                                  filters.isEmpty
                                      ? '标签'
                                      : '标签 ${filters.length}',
                                  style: font,
                                ),
                                const PenIcon(
                                  'down',
                                  Icons.expand_more,
                                  size: 15,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        if ((filters.isNotEmpty ||
                (!searching && search.text.trim().isNotEmpty)) &&
            (!compact || !searching))
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    spacing: 8,
                    children: [
                      if (!searching && search.text.trim().isNotEmpty)
                        InputChip(
                          backgroundColor: style.accent,
                          side: BorderSide.none,
                          labelStyle: style.heading(15),
                          label: Text(search.text),
                          onPressed: toggleSearch,
                          onDeleted: () {
                            search.clear();
                            reset();
                          },
                        ),
                      for (final id in filters)
                        InputChip(
                          backgroundColor: style.accent,
                          side: BorderSide.none,
                          labelStyle: style.heading(15),
                          label: Text(tags[id] ?? ''),
                          onDeleted: () {
                            filters.remove(id);
                            reset();
                          },
                        ),
                    ],
                  ),
                ),
              ),
              if (items.isNotEmpty)
                TextButton(
                  onPressed: modern
                      ? () {
                          filters.clear();
                          only = false;
                          reset();
                        }
                      : clear,
                  child: const Text('清空筛选'),
                ),
            ],
          ),
        SizedBox(height: 2, child: widget.opening ? const DelayedBar() : null),
        if (failed &&
            (modern ? index != null : items.isNotEmpty && page?.next == null))
          Notice('刷新失败，已保留原内容 · 重试', manualRefresh),
        Expanded(
          child: modern && index != null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: handleScroll,
                      child: _GroupedMenu(
                        items,
                        index!,
                        term,
                        '$only:${(filters.toList()..sort()).join(",")}:$term',
                        tile,
                        manualRefresh,
                      ),
                    ),
                    if (items.isEmpty)
                      Center(
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              const Scene(8, width: 126),
                              Text(
                                index!.dishes.isEmpty
                                    ? '暂时没有上架的菜'
                                    : term.isNotEmpty
                                    ? '没找到相关菜品'
                                    : filters.isNotEmpty
                                    ? '没有符合条件的菜'
                                    : index!.hasFavorites
                                    ? '收藏的菜暂时都下架了'
                                    : '还没有收藏喜欢的菜',
                                textAlign: TextAlign.center,
                                style: style.heading(19),
                              ),
                              if (filters.isNotEmpty || only)
                                TextButton(
                                  onPressed: () {
                                    filters.clear();
                                    only = false;
                                    reset();
                                  },
                                  child: const Text('清空筛选'),
                                )
                              else if (term.isNotEmpty) ...[
                                if (!failed && !busy && widget.onWish != null)
                                  TextButton(
                                    onPressed: widget.onWish,
                                    child: const Text('许个愿'),
                                  ),
                                TextButton(
                                  onPressed: () {
                                    search.clear();
                                    reset();
                                  },
                                  child: const Text('清空搜索'),
                                ),
                              ] else
                                TextButton(
                                  onPressed: manualRefresh,
                                  child: const Text('刷新菜单'),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                )
              : busy && items.isEmpty && categories.isEmpty
              ? const LoadingPaper()
              : failed && items.isEmpty && categories.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        const Scene(8, width: 146),
                        TextButton(
                          onPressed: manualRefresh,
                          child: const Text('暂时无法加载菜单 · 重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (filtered || items.isNotEmpty || busy || failed) ...[
                      SizedBox(
                        width: (MediaQuery.sizeOf(context).width * .22).clamp(
                          76.0,
                          92.0,
                        ),
                        child: ListView.separated(
                          itemCount: categories.length,
                          separatorBuilder: (_, _) => _Rule(style, true),
                          itemBuilder: (_, i) {
                            final entry = categories.entries.elementAt(i);
                            final chosen = entry.key == (category ?? '');
                            final title = Text(
                              entry.value,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: style.painted ? 'MenuKai' : null,
                                fontSize: style.painted ? 16 : 15,
                                height: 1.4,
                                fontWeight: chosen
                                    ? (style.painted
                                          ? FontWeight.w600
                                          : FontWeight.w500)
                                    : FontWeight.w400,
                                color: chosen ? style.ink : style.muted,
                              ),
                              maxLines:
                                  MediaQuery.textScalerOf(context).scale(16) >
                                      21
                                  ? null
                                  : 3,
                              overflow: TextOverflow.ellipsis,
                            );
                            return Semantics(
                              selected: chosen,
                              button: true,
                              child: InkWell(
                                onTap: () => switchCategory(entry.key),
                                child: Container(
                                  alignment: Alignment.center,
                                  constraints: const BoxConstraints(
                                    minHeight: 51,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Tooltip(
                                    message: entry.value,
                                    excludeFromSemantics: true,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 150,
                                      ),
                                      child: Swash(
                                        key: ValueKey(chosen),
                                        color: chosen
                                            ? Color.lerp(
                                                style.accent,
                                                style.paper,
                                                .15,
                                              )!
                                            : Colors.transparent,
                                        brush: style.painted ? 5 : null,
                                        // Leave room for four full-width glyphs on narrow screens.
                                        horizontalPadding:
                                            style.painted &&
                                                MediaQuery.sizeOf(context)
                                                        .width <
                                                    355
                                            ? 5
                                            : 6,
                                        child: title,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      VerticalDivider(
                        width: 1,
                        color: style.rule.withValues(alpha: .12),
                      ),
                    ],
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: manualRefresh,
                        child: busy && items.isEmpty
                            ? const LoadingPaper()
                            : ListView.separated(
                                controller: scroll,
                                physics: const AlwaysScrollableScrollPhysics(),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                itemCount: items.length + 1,
                                separatorBuilder: (_, _) => _Rule(style, false),
                                itemBuilder: (context, i) {
                                  if (i < items.length) {
                                    return tile(items[i], style);
                                  }
                                  if (failed &&
                                      items.isNotEmpty &&
                                      page?.next == null) {
                                    return const SizedBox.shrink();
                                  }
                                  if (failed) {
                                    return Notice(
                                      items.isEmpty
                                          ? '暂时无法加载菜单 · 重试'
                                          : '加载失败 · 重试',
                                      () => load(
                                        more:
                                            items.isNotEmpty &&
                                            page?.next != null,
                                      ),
                                    );
                                  }
                                  if (busy) {
                                    return const LinearProgressIndicator();
                                  }
                                  if (page?.next != null) {
                                    return TextButton(
                                      onPressed: () => load(more: true),
                                      child: const Text('加载更多'),
                                    );
                                  }
                                  if (items.isNotEmpty) {
                                    return const SizedBox(height: 22);
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      40,
                                      10,
                                      10,
                                    ),
                                    child: Column(
                                      children: [
                                        Scene(
                                          !filtered
                                              ? 1
                                              : only &&
                                                    filters.isEmpty &&
                                                    category == null &&
                                                    search.text.isEmpty
                                              ? 6
                                              : 5,
                                          width: filtered ? 132 : 176,
                                        ),
                                        Text(
                                          !filtered
                                              ? '还没有上架的菜'
                                              : filters.isNotEmpty
                                              ? '没有符合条件的菜品'
                                              : search.text.isNotEmpty
                                              ? '没找到这道菜'
                                              : category != null
                                              ? (only ? '这个分类暂无收藏' : '这个分类还没有菜')
                                              : '还没有收藏',
                                          style: style.heading(18),
                                          textAlign: TextAlign.center,
                                        ),
                                        if (widget.onWish != null &&
                                            searching &&
                                            search.text.isNotEmpty)
                                          TextButton.icon(
                                            onPressed: widget.onWish,
                                            icon: const PenIcon(
                                              'star',
                                              Icons.star_border,
                                            ),
                                            label: const Text('许个愿'),
                                          ),
                                        TextButton(
                                          onPressed: filtered
                                              ? clear
                                              : widget.onLibrary,
                                          child: Text(
                                            !filtered
                                                ? (widget.pickOne == null
                                                      ? '去看菜谱库'
                                                      : '返回核对')
                                                : filters.isNotEmpty ||
                                                      search.text.isNotEmpty
                                                ? '清空筛选'
                                                : category != null
                                                ? '查看全部'
                                                : '去看看菜单',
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
        if (!(searching && MediaQuery.viewInsetsOf(context).bottom > 0))
          if (widget.draft case final draft?)
            DraftBar(draft, submit: widget.onSubmit, fetch: repo.thumbnail),
      ],
    );
  }

  Widget _matchTitle(Dish dish, RecipeStyle style) {
    final name = dish.name;
    final at = name.toLowerCase().indexOf(term);
    final ingredient = dish.allIngredients
        .where((v) => v.toLowerCase().contains(term))
        .firstOrNull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (at < 0 || at + term.length > name.length)
          Text(
            name,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: style.heading(20),
          )
        else
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: name.substring(0, at)),
                TextSpan(
                  text: name.substring(at, at + term.length),
                  style: TextStyle(backgroundColor: style.marker),
                ),
                TextSpan(text: name.substring(at + term.length)),
              ],
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: style.heading(20),
          ),
        if (at < 0 && ingredient != null)
          Text(
            '含$ingredient',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: style.muted, fontSize: 14),
          ),
      ],
    );
  }

  Widget tile(Dish dish, RecipeStyle style) {
    final w = MediaQuery.sizeOf(context).width;
    final large = MediaQuery.textScalerOf(context).scale(16) >= 21;
    final pictureWidth = _pictureWidth(w, large);
    return InkWell(
      key: ValueKey(dish.id),
      onTap: () =>
          widget.pickOne != null ? widget.pickOne!(dish) : showDish(dish),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Row(
          children: [
            DishPicture(
              name: dish.name,
              ingredients: dish.ingredients,
              width: pictureWidth,
              fetch: repo.thumbnail,
              cover: dish.cover,
              cutout: dish.cutout,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: modern && term.isNotEmpty
                  ? _matchTitle(dish, style)
                  : _MenuName(
                      dish.name,
                      style.heading(
                        w < 350
                            ? 18
                            : w >= 410
                            ? 21
                            : 20,
                      ),
                      large,
                    ),
            ),
            if (widget.pickOne != null && widget.existing != null)
              widget.existing!(dish) ?? const Icon(Icons.add_circle_outline)
            else if (widget.draft != null)
              widget.existing?.call(dish) ?? PickButton(widget.draft!, dish),
          ],
        ),
      ),
    );
  }
}

// Keep the ink outline compact without shrinking the touch target.
class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.active,
    required this.children,
    required this.onTap,
  });
  final bool active;
  final List<Widget> children;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: active ? style.accent : Colors.transparent,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: style.painted ? const Color(0xffa96d50) : style.rule,
                    width: 0.8,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                child: IconTheme.merge(
                  data: IconThemeData(color: style.ink),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuName extends StatelessWidget {
  const _MenuName(this.name, this.style, this.large);
  final String name;
  final TextStyle style;
  final bool large;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      if (large) return Text(name, style: style);
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 3,
      );
      bool fits(String text) {
        painter.text = TextSpan(text: text, style: style);
        painter.layout(maxWidth: bounds.maxWidth);
        return !painter.didExceedMaxLines;
      }

      var label = name;
      if (!fits(name)) {
        final chars = name.characters;
        var lo = 0, hi = chars.length;
        String shorten(int n) =>
            '${chars.take(n ~/ 2)}…${chars.takeLast(n - n ~/ 2)}';
        while (hi - lo > 1) {
          final mid = (hi + lo) ~/ 2;
          if (fits(shorten(mid))) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        label = shorten(lo);
      }
      painter.dispose();
      return Text(label, style: style, semanticsLabel: name, maxLines: 3);
    },
  );
}

class _Rule extends StatelessWidget {
  const _Rule(this.style, this.category);
  final RecipeStyle style;
  final bool category;
  @override
  Widget build(BuildContext context) => category
      ? Center(
          child: SizedBox(
            width: 36,
            child: Divider(
              height: 1,
              thickness: 1,
              color: style.painted
                  ? style.rule.withValues(alpha: .32)
                  : style.rule,
            ),
          ),
        )
      : Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            height: 1,
            child: style.painted
                ? CustomPaint(painter: _Dash(style))
                : Divider(color: style.rule),
          ),
        );
}

class _Dash extends CustomPainter {
  _Dash(this.style);
  final RecipeStyle style;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = style.rule.withValues(alpha: .5)
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (double x = 0; x < size.width - 5; x += 5) {
      canvas.drawLine(Offset(x, 0), Offset(x + .6, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_Dash old) => old.style != style;
}
