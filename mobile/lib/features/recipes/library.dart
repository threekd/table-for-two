import '../../design/feedback.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../account/account_api.dart';
import '../account/settings_page.dart';
import '../account/home_drawer.dart';
import '../menu/favorites.dart';
import '../journal/records.dart';
import '../wishes/wishes.dart';
import '../wishes/form.dart';
import '../wishes/pool.dart';
import '../journal/timeline.dart';
import '../journal/editor.dart';
import '../meals/editor.dart';
import '../meals/meals.dart';
import '../meals/table_page.dart';
import '../menu/menu_page.dart';
import 'appearance.dart';
import 'cooking.dart';
import 'recipe_view.dart';
import 'recipes.dart';
import '../updates/channel.dart';
import '../updates/about.dart';

class RecipeLibrary extends StatefulWidget {
  final AccountApi api;
  final Session session;
  final Widget account;
  final void Function(ReadingOptions, ValueChanged<ReadingOptions>)? onProfile;
  final Future<bool> Function()? onVerify;
  final Future<void> Function() onExpired;
  final LocalAppearance? preferences;
  const RecipeLibrary({
    super.key,
    required this.api,
    required this.session,
    required this.account,
    this.onProfile,
    this.onVerify,
    required this.onExpired,
    this.preferences,
  });
  @override
  State<RecipeLibrary> createState() => _RecipeLibraryState();
}

class _RecipeLibraryState extends State<RecipeLibrary>
    with WidgetsBindingObserver {
  late final updates = Updates(widget.api, widget.session);
  Future<void> checkUpdates() async {
    if (!mounted || !updates.enabled) return;
    final opened =
        await Updates.native.invokeMethod<bool>('openUpdate') ?? false;
    if (!mounted) return;
    if (opened && ModalRoute.of(context)?.isCurrent == true) {
      if (updates.next != null) {
        await showUpdate(context, updates);
      } else {
        await updates.check(
          manual: true,
          prompt: () => showUpdate(context, updates),
        );
      }
      return;
    }
    updates.check(
      prompt: () async {
        if (mounted &&
            foreground &&
            inMenu &&
            selected == null &&
            ModalRoute.of(context)?.isCurrent == true &&
            !(menu.currentState?.searching ?? false)) {
          await showUpdate(context, updates);
        }
      },
    );
  }

  late final repository = RecipeRepository(widget.api, widget.session);
  late final preferences = widget.preferences ?? LocalAppearance();
  late final favorites = Favorites(repository, widget.onExpired);
  late final hasMenu = widget.session.features.contains('menu_filters');
  late final hasTable =
      hasMenu && widget.session.features.contains('meal_table');
  late final table = MealTable(
    MealApi(widget.api, widget.session),
    widget.onExpired,
    verify: widget.onVerify == null ? null : available,
  );
  late final hasJournal =
      hasTable && widget.session.features.contains('journal');
  late final journal = Journal(table, repository);
  late final hasWishes =
      hasJournal && widget.session.features.contains('wishes');
  late final wishes = Wishes(journal, showRecord, (id) => readRecipe(id));
  Timer? wishFeedback;
  Future<void> quickWish(BuildContext page) async {
    final term = menu.currentState?.search.text.trim() ?? '';
    FocusScope.of(page).unfocus();
    final saved = await pushPage<Wish>(page, WishForm(wishes, initial: term));
    if (saved != null && page.mounted && mounted) {
      feedbackNote(page, '已放入许愿池', face: 2);
      wishFeedback?.cancel();
      setState(() {
        wishFeedback = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => wishFeedback = null);
        });
      });
    }
  }

  late final accountPanel = ValueNotifier<Widget>(widget.account);
  @override
  void didUpdateWidget(RecipeLibrary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (hasWishes && widget.account != oldWidget.account) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) accountPanel.value = widget.account;
      });
    }
  }

  Future<void> pool(BuildContext page) async {
    await pushPage<void>(page, WishPool(wishes));
    if (mounted && tab == 0) load();
  }

  final timeline = GlobalKey<TimelineState>();

  void recordChanged(Meal meal) {
    if (!mounted) return;
    table.refresh();
    timeline.currentState?.invalidate();
    if (tab == 3) timeline.currentState?.load(changed: meal);
  }

  Future<void> showRecord(String id) async {
    final theme = RecipeStyle.theme(display.theme);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Theme(
          data: theme,
          child: JournalDetail(journal, id, recordChanged, readHistory),
        ),
      ),
    );
    if (mounted) table.refresh();
  }

  Future<void> readHistory(MealItem item) =>
      readRecipe(item.dishId, former: item.name);
  Future<void> readRecipe(String id, {String? former}) async {
    final (String?, String) key = (null, id);
    var request = repository.detail(id);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, rebuild) {
            final theme = RecipeStyle.theme(display.theme);
            return Theme(
              data: theme,
              child: Scaffold(
                appBar: AppBar(
                  title: const Text('当前菜谱'),
                  actions: [
                    IconButton(
                      tooltip: '阅读设置',
                      icon: const Icon(Icons.text_fields_rounded),
                      onPressed: () => showModalBottomSheet<void>(
                        context: ctx,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => AppearanceSheet(
                          initial: display,
                          onChanged: (value) {
                            update(value);
                            rebuild(() {});
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                body: SafeArea(
                  child: FutureBuilder(
                    future: request,
                    builder: (ctx, snap) {
                      if (snap.hasError) {
                        final e = snap.error;
                        if (e is AccountError && e.status == 401) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) widget.onExpired();
                          });
                        }
                        return Center(
                          child: TextButton(
                            onPressed: () =>
                                rebuild(() => request = repository.detail(id)),
                            child: const Text('无法读取菜谱 · 重试'),
                          ),
                        );
                      }
                      if (!snap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final latest = snap.data!;
                      final old = versions[key];
                      final changed =
                          old != null && old.bodyRev != latest.bodyRev;
                      final d = changed ? old : latest;
                      versions[key] = d;
                      return Column(
                        children: [
                          if (former != null && latest.name != former)
                            Text('记录时为「$former」，现在叫「${latest.name}」'),
                          if (changed)
                            TextButton(
                              onPressed: () => rebuild(() {
                                versions[key] = latest;
                                readings.remove(key);
                              }),
                              child: const Text('正文已更新 · 加载新版并重置本菜进度'),
                            ),
                          Expanded(
                            child: MediaQuery(
                              data: MediaQuery.of(ctx).copyWith(
                                textScaler: TextScaler.linear(
                                  MediaQuery.textScalerOf(ctx).scale(16) /
                                      16 *
                                      display.size.scale,
                                ),
                              ),
                              child: RecipeView(
                                key: ValueKey(d.bodyRev),
                                dish: d,
                                reading: readings.putIfAbsent(
                                  key,
                                  ReadingState.new,
                                ),
                                loadPhoto: repository.thumbnail,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> fromTable(BuildContext page, Meal meal, bool photos) async {
    if (!photos) {
      await showRecord(meal.id);
      return;
    }
    final result = await editRecord(page, journal, meal, photos: true);
    if (!mounted) return;
    if (result != null) {
      recordChanged(result);
    } else {
      table.refresh();
    }
  }

  late int tab = hasMenu ? 1 : 0;
  bool get inMenu => tab == 1;
  Timer? polling;
  int lifecycle = 0;
  bool foreground = true;
  bool ticking = false;
  Future<bool> available() async {
    final seq = lifecycle;
    try {
      if (widget.onVerify != null && !await widget.onVerify!()) return false;
    } on AccountError catch (e) {
      if (mounted && seq == lifecycle && e.status != 401) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('无法核对服务状态，已保留当前内容，请联网后重试')),
          );
      }
      return false;
    }
    return mounted && seq == lifecycle && foreground;
  }

  Future<void> tick() async {
    if (!foreground || ticking || table.loading || table.saving) return;
    ticking = true;
    final page = tab;
    try {
      if (!widget.session.features.contains('meal_overview') &&
          !await available()) {
        return;
      }
      if (!mounted || page != tab || !foreground) return;
      await table.refresh();
      if (mounted &&
          foreground &&
          tab == page &&
          readingMeal != null &&
          reason == null &&
          !busy &&
          (error == null || retryId == selected?.id)) {
        await load(id: selected?.id, quiet: true);
      }
    } finally {
      ticking = false;
    }
  }

  void watchTable({bool resumed = false}) {
    polling?.cancel();
    if (!foreground || !hasTable || inMenu) return;
    if (tab == 3) {
      timeline.currentState?.ifStale();
      return;
    }
    if (resumed) {
      unawaited(table.refresh());
    } else {
      table.refreshIfStale();
    }
    polling = Timer.periodic(const Duration(seconds: 15), (_) => tick());
  }

  Future<void> submit(BuildContext context, ActionType action) async {
    final before = table.draft.length;
    final result = await editPlan(context, table, action);
    if (!mounted || result == null) return;
    if (context.mounted) {
      feedbackNote(
        context,
        action == ActionType.submit
            ? (before == table.draft.length
                  ? '已打开餐桌，清单已保留'
                  : table.draft.length > 0
                  ? '已加入餐桌，未提交的菜已保留'
                  : '已加入餐桌')
            : '已新建餐次',
      );
    }
    if (tab != 2) {
      switchTab(2);
    } else {
      table.refresh();
    }
  }

  final menu = GlobalKey<MenuPageState>();
  Dish? preview;
  bool showSearch = false;
  final search = TextEditingController();
  final listScroll = ScrollController();
  final readings = <(String?, String), ReadingState>{};
  final versions = <(String?, String), Dish>{};
  final lastDish = <String, String>{};
  Meal? readingMeal, retryMeal;
  Dish? pendingVersion;
  String? reason;
  void syncTable() {
    if (!mounted || table.loading || table.saving) return;
    final planned = table.cooking?.planned;
    if (planned != null && table.error == null) {
      unawaited(
        repository.warm(
          planned.map((m) => m.dishId),
          () => mounted && foreground,
        ),
      );
    }
    setState(() {
      final meal = readingMeal;
      if (meal == null) return;
      final latest = table.current?.id == meal.id
          ? table.current
          : table.cooking?.id == meal.id
          ? table.cooking
          : null;
      if (latest == null) {
        reason =
            table.todayMeals.any((m) => m.id == meal.id && !m.active) ||
                table.finishedId == meal.id
            ? '这餐已开饭'
            : '这餐已放弃';
      } else if (!latest.active) {
        reason = '这餐已开饭';
      } else {
        readingMeal = latest;
        reason = latest.byDish(selected!.id)?.skipped == false
            ? null
            : '这道菜已改为本次不做';
      }
    });
  }

  void readMeal(Meal meal, String? id) {
    if (meal.planned.isEmpty) return;
    final last = lastDish[meal.id];
    final target =
        id ??
        (last != null && meal.byDish(last)?.skipped == false
            ? last
            : meal.planned.first.dishId);
    FocusScope.of(context).unfocus();
    unawaited(table.refreshIfStale());
    load(id: target, meal: meal);
  }

  void moveDish(int direction) {
    final meal = readingMeal;
    if (meal == null || reason != null || busy) return;
    final items = meal.planned;
    final index =
        items.indexWhere((item) => item.dishId == selected!.id) + direction;
    if (index >= 0 && index < items.length) readMeal(meal, items[index].dishId);
  }

  void acceptUpdate() {
    final dish = pendingVersion!;
    final key = (readingMeal?.id, dish.id);
    setState(() {
      readings.remove(key);
      selected = versions[key] = dish;
      pendingVersion = null;
    });
  }

  ReadingOptions display = defaults;
  List<Dish> dishes = [];
  Dish? selected;
  Timer? delay;
  String? cursor, error, retryId;
  bool busy = false, moreFailed = false, customized = false;
  int requestId = 0;
  double listOffset = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (hasTable) table.addListener(syncTable);
    restore();
    load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkUpdates();
      if (hasTable && widget.api.cacheFor(widget.session) != null) {
        unawaited(table.refreshIfStale());
      }
    });
  }

  int warmSeq = 0;
  Future<void> prefetch(List<Dish> initial, String? next) async {
    final seq = ++warmSeq;
    bool active() => mounted && foreground && seq == warmSeq;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final seen = <String>{};
    var batch = initial;
    while (active()) {
      await repository.warm(
        batch.map((d) => d.id),
        active,
        revisions: {for (final d in batch) d.id: d.rev},
      );
      if (!active() || next == null || !seen.add(next)) return;
      try {
        final page = await repository.list(cursor: next);
        batch = page.dishes;
        next = page.next;
      } on AccountError {
        return;
      }
    }
  }

  Future<void> restore() async {
    try {
      final value = await preferences.read();
      if (mounted && !customized) setState(() => display = value);
    } catch (_) {
      /* Defaults are usable even when preference storage is unavailable. */
    }
  }

  Future<void> writes = Future.value();
  void update(ReadingOptions value) {
    customized = true;
    setState(() => display = value);
    writes = writes.then((_) => preferences.write(value)).catchError((
      Object e,
    ) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('设置仅在本次使用期间生效')));
      }
    });
  }

  @override
  void dispose() {
    wishFeedback?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    delay?.cancel();
    polling?.cancel();
    if (hasTable) table.dispose();
    if (hasWishes) accountPanel.dispose();
    updates.dispose();
    favorites.dispose();
    search.dispose();
    listScroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    lifecycle++;
    foreground = state == AppLifecycleState.resumed;
    polling?.cancel();
    if (foreground) {
      resume();
      checkUpdates();
    }
  }

  Future<void> resume() async {
    if (!await available()) {
      if (mounted &&
          foreground &&
          hasTable &&
          !inMenu &&
          tab != 3 &&
          polling?.isActive != true) {
        polling = Timer.periodic(const Duration(seconds: 15), (_) => tick());
      }
      return;
    }
    if (hasTable && !inMenu) {
      watchTable(resumed: true);
      if (tab == 3 || (tab == 2 && selected == null)) return;
    }
    if (mounted && !busy) {
      if (inMenu && selected == null) {
        menu.currentState?.ifStale();
      } else {
        load(id: selected?.id, meal: readingMeal, quiet: true);
      }
    }
  }

  void query(String value) {
    delay?.cancel();
    requestId++;
    setState(() {
      error = null;
      busy = true;
      cursor = null;
      dishes = [];
    });
    if (listScroll.hasClients) listScroll.jumpTo(0);
    delay = Timer(const Duration(milliseconds: 280), () => load());
  }

  Future<void> load({
    String? id,
    bool more = false,
    Meal? meal,
    bool quiet = false,
    bool force = false,
  }) async {
    if (quiet) meal = readingMeal;
    delay?.cancel();
    final current = ++requestId;
    final read = favorites.beginRead();
    setState(() {
      busy = !quiet;
      if (!quiet) error = null;
      retryId = id;
      retryMeal = meal;
      moreFailed = more;
    });
    try {
      if (id == null) {
        final page = await repository.list(
          cursor: more ? cursor : null,
          search: search.text,
          force: force,
          stale: more
              ? null
              : (raw) {
                  if (!mounted || current != requestId || dishes.isNotEmpty) {
                    return;
                  }
                  setState(() {
                    dishes = rows(raw, 'items').map(Dish.new).toList();
                    cursor = raw['next_cursor'];
                  });
                },
        );
        if (!mounted || current != requestId) return;
        favorites.accept(page.dishes, read);
        dishes = {
          for (final d in [...(more ? dishes : <Dish>[]), ...page.dishes])
            d.id: d,
        }.values.toList();
        cursor = page.next;
        if (!more &&
            search.text.isEmpty &&
            widget.api.cacheFor(widget.session) != null) {
          unawaited(prefetch(dishes, page.next));
        }
      } else {
        void accept(Dish data) {
          if (!mounted || current != requestId) return;
          if (selected == null && listScroll.hasClients) {
            listOffset = listScroll.offset;
          }
          favorites.accept([data], read);
          final key = (meal?.id, id);
          final old = versions[key];
          pendingVersion = old != null && old.bodyRev != data.bodyRev
              ? data
              : null;
          selected = versions[key] = pendingVersion == null ? data : old!;
          readingMeal = meal;
          reason = null;
          if (meal != null) {
            lastDish[meal.id] = id;
            syncTable();
          }
          error = null;
          dishes = [
            for (final dish in dishes)
              if (dish.id == id) data else dish,
          ];
        }

        final data = await repository.detail(
          id,
          force: force || quiet,
          stale: (raw) {
            if (!mounted || current != requestId) return;
            setState(() {
              accept(Dish(raw));
              busy = false;
            });
          },
        );
        accept(data);
      }
    } catch (e) {
      if (!mounted || current != requestId) return;
      if (e is AccountError && e.status == 401) {
        await widget.onExpired();
        return;
      }
      if (quiet && reason != null) return;
      error = e is AccountError && e.status == 404
          ? '菜谱不存在，请刷新列表'
          : '无法读取菜谱，请检查网络';
      if (tab == 2 && selected == null && meal != null && id != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error!),
            action: SnackBarAction(
              label: '重试',
              onPressed: () {
                if (mounted &&
                    tab == 2 &&
                    table.current?.id == meal!.id &&
                    selected == null) {
                  readMeal(meal, id);
                }
              },
            ),
          ),
        );
        error = null;
      } else if (inMenu && preview != null && selected == null) {
        final failedDish = preview!;
        preview = null;
        if (e is AccountError && (e.status == 404 || e.status == 410)) {
          menu.currentState?.refresh();
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('菜品已移除，正在刷新菜单')));
        } else {
          menu.currentState?.showDish(failedDish, failure: error);
        }
        error = null;
      }
    } finally {
      if (mounted && current == requestId) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (!await available()) return;
    if (hasTable && !inMenu) unawaited(table.refresh());
    await load(id: selected?.id, meal: readingMeal, force: true);
  }

  void openRecipe(Dish item) {
    preview = item;
    load(id: item.id);
  }

  void switchTab(int destination) {
    FocusScope.of(context).unfocus();
    if (destination == tab) return;
    if (preview != null || retryId != null) {
      preview = null;
      requestId++;
      busy = false;
    }
    setState(() => tab = destination);
    if (inMenu) menu.currentState?.ifStale();
    watchTable();
    if (tab == 0 && dishes.isEmpty && !busy) load();
  }

  void back() {
    requestId++;
    setState(() {
      busy = false;
      selected = null;
      retryId = null;
      retryMeal = readingMeal = null;
      pendingVersion = null;
      reason = null;
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && inMenu && preview != null) {
        menu.currentState?.showDish(preview!);
        preview = null;
      } else if (mounted && listScroll.hasClients) {
        listScroll.jumpTo(
          listOffset.clamp(0.0, listScroll.position.maxScrollExtent),
        );
      }
    });
  }

  void settings() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      builder: (_) => AppearanceSheet(
        initial: display,
        onChanged: update,
        reader: selected == null
            ? null
            : readings[(readingMeal?.id, selected!.id)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dish = selected;
    final theme = RecipeStyle.theme(display.theme);
    return Theme(
      data: theme,
      child: Builder(
        builder: (context) {
          final style = RecipeStyle.of(context);
          final showingMenu = inMenu && dish == null;
          final searchMenu =
              showingMenu && menu.currentState?.searching == true;
          return PopScope(
            canPop:
                dish == null &&
                (!hasMenu ||
                    (inMenu && !(menu.currentState?.searching ?? false))),
            onPopInvokedWithResult: (popped, result) {
              if (popped) return;
              if (dish != null) {
                back();
              } else if (!inMenu) {
                switchTab(1);
              } else if (menu.currentState?.searching == true) {
                menu.currentState!.toggleSearch();
                setState(() {});
              }
            },
            child: Scaffold(
              drawer: dish == null
                  ? hasWishes
                        ? HomeDrawer(
                            updates: updates,
                            api: widget.api,
                            session: widget.session,
                            profile: widget.onProfile == null
                                ? null
                                : () => widget.onProfile!(display, update),
                            pool: () => pool(context),
                            appearance: settings,
                            server: () => pushPage<void>(
                              context,
                              ServerPage(
                                widget.api,
                                widget.session,
                                accountPanel,
                              ),
                            ),
                          )
                        : Drawer(
                            child: SafeArea(
                              child: Column(
                                children: [
                                  Expanded(child: widget.account),
                                  if (!hasMenu)
                                    const Padding(
                                      padding: EdgeInsets.all(12),
                                      child: Text('升级服务端后可使用菜单与收藏'),
                                    ),
                                  ListTile(
                                    leading: const Icon(Icons.palette_outlined),
                                    title: const Text('主题与阅读设置'),
                                    onTap: () {
                                      Navigator.pop(context);
                                      settings();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          )
                  : null,
              bottomNavigationBar: hasMenu && dish == null
                  ? SafeArea(
                      top: false,
                      child: Row(
                        children: [
                          for (final item in [
                            ('菜单', Icons.soup_kitchen_outlined, 1),
                            if (hasTable)
                              ('餐桌', Icons.table_restaurant_outlined, 2),
                            ('菜谱', Icons.menu_book_rounded, 0),
                            if (hasJournal)
                              ('食记', Icons.auto_stories_outlined, 3),
                          ])
                            Expanded(
                              child: Semantics(
                                selected: tab == item.$3,
                                button: true,
                                child: InkWell(
                                  onTap: () => switchTab(item.$3),
                                  child: Center(
                                    heightFactor: 1,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      child: Swash(
                                        color: tab == item.$3
                                            ? style.accent
                                            : Colors.transparent,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            PenIcon(
                                              const [
                                                'book',
                                                'pot',
                                                'table',
                                                'journal',
                                              ][item.$3],
                                              item.$2,
                                              size: 26,
                                            ),
                                            Text(
                                              item.$1,
                                              style: style.heading(15),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    )
                  : null,
              appBar: searchMenu
                  ? AppBar(
                      automaticallyImplyLeading: false,
                      leading: IconButton(
                        tooltip: '退出搜索',
                        onPressed: menu.currentState!.toggleSearch,
                        icon: const PenIcon('back', Icons.arrow_back),
                      ),
                      titleSpacing: 0,
                      title: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: menu.currentState!.searchField(),
                      ),
                    )
                  : AppBar(
                      leading: dish == null
                          ? Builder(
                              builder: (ctx) => IconButton(
                                tooltip: '餐桌账号',
                                icon: AccountPortrait(
                                  api: widget.api,
                                  session: widget.session,
                                  id: widget
                                      .session
                                      .profile['member']?['avatar']?['id'],
                                  radius: 18,
                                ),
                                onPressed: () => Scaffold.of(ctx).openDrawer(),
                              ),
                            )
                          : BackButton(onPressed: back),
                      titleSpacing: 0,
                      centerTitle: dish == null && !showingMenu,
                      title: showingMenu
                          ? Brand(
                              width: 40,
                              word:
                                  MediaQuery.textScalerOf(context).scale(16) <
                                      23 &&
                                  MediaQuery.sizeOf(context).width >= 335,
                            )
                          : readingMeal != null
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  readingMeal!.name,
                                  style: style.heading(18),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  readingMeal!.date,
                                  style: TextStyle(
                                    color: style.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              dish?.name ??
                                  (tab == 3
                                      ? '食记'
                                      : tab == 2
                                      ? '餐桌'
                                      : hasMenu
                                      ? '菜谱'
                                      : widget.session.household),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style.heading(dish == null ? 26 : 20),
                            ),
                      actions: [
                        if (showingMenu && hasWishes)
                          TextButton(
                            onPressed: () => quickWish(context),
                            child: wishFeedback == null
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const PenIcon(
                                        'star',
                                        Icons.star_border,
                                        size: 18,
                                      ),
                                      Text('许愿', style: style.heading(17)),
                                    ],
                                  )
                                : Semantics(
                                    liveRegion: true,
                                    label: '已放入许愿池，继续许愿',
                                    child: const Icon(Icons.check_rounded),
                                  ),
                          ),
                        if (tab == 3) ...[
                          IconButton(
                            tooltip: '筛选食记',
                            icon: const PenIcon('filter', Icons.tune),
                            onPressed: () =>
                                timeline.currentState?.toggleFilters(),
                          ),
                          IconButton(
                            tooltip: '餐桌足迹',
                            icon: const PenIcon('stats', Icons.bar_chart),
                            onPressed: () => timeline.currentState?.stats(),
                          ),
                        ] else if (tab == 2 && dish == null)
                          ListenableBuilder(
                            listenable: table,
                            builder: (_, _) => table.current == null
                                ? const SizedBox.shrink()
                                : TextButton.icon(
                                    icon: const PenIcon(
                                      'add',
                                      Icons.add,
                                      size: 18,
                                    ),
                                    onPressed: () =>
                                        submit(context, ActionType.create),
                                    label: Text(
                                      '新建餐次',
                                      style: style.heading(17),
                                    ),
                                  ),
                          )
                        else if (showingMenu)
                          IconButton(
                            tooltip: "搜索菜单",
                            onPressed: () => menu.currentState?.toggleSearch(),
                            icon: const PenIcon('search', Icons.search),
                          )
                        else ...[
                          if (dish != null) FavoriteButton(favorites, dish),
                          IconButton(
                            tooltip: '阅读设置',
                            onPressed: settings,
                            icon: const Icon(Icons.text_fields_rounded),
                          ),
                          if (dish == null && hasTable)
                            IconButton(
                              tooltip: '搜索菜谱',
                              icon: const PenIcon('search', Icons.search),
                              onPressed: () {
                                setState(() => showSearch = !showSearch);
                                if (listScroll.hasClients) listScroll.jumpTo(0);
                              },
                            )
                          else
                            IconButton(
                              tooltip: '刷新',
                              onPressed: busy ? null : refresh,
                              icon: const Icon(Icons.refresh),
                            ),
                        ],
                      ],
                    ),
              body: SafeArea(
                child: Paper(
                  IndexedStack(
                    index: dish == null ? tab : 0,
                    children: [
                      Column(
                        children: [
                          SizedBox(
                            height: 3,
                            child:
                                busy &&
                                    (retryId != null ||
                                        dishes.isEmpty ||
                                        moreFailed)
                                ? const DelayedBar()
                                : null,
                          ),
                          if (error != null)
                            TextButton(
                              onPressed: () => load(
                                id: retryId,
                                more: moreFailed,
                                meal: retryMeal,
                              ),
                              child: Text('$error · 重试'),
                            ),
                          if (readingMeal != null &&
                              reason == null &&
                              error == null &&
                              table.error != null)
                            TableRefreshError(table),
                          if (dish != null && pendingVersion != null)
                            TextButton(
                              onPressed: acceptUpdate,
                              child: const Text('正文已更新 · 加载新版并重置本菜进度'),
                            ),
                          if (dish != null && reason != null)
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(reason!),
                                if (hasJournal && reason == '这餐已开饭')
                                  TextButton(
                                    onPressed: () =>
                                        showRecord(readingMeal!.id),
                                    child: const Text('查看食记'),
                                  ),
                                TextButton(
                                  onPressed: () => load(id: dish.id),
                                  child: const Text('单独查阅'),
                                ),
                                TextButton(
                                  onPressed: back,
                                  child: Text(tab == 2 ? '返回餐桌' : '返回菜谱'),
                                ),
                              ],
                            )
                          else if (readingMeal != null &&
                              readingMeal!.planned.length > 1)
                            DishTabs(
                              items: readingMeal!.planned,
                              id: dish!.id,
                              open: (id) => readMeal(readingMeal!, id),
                            ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: refresh,
                              child: dish == null
                                  ? library(style)
                                  : MediaQuery(
                                      data: MediaQuery.of(context).copyWith(
                                        textScaler: TextScaler.linear(
                                          MediaQuery.textScalerOf(context)
                                                  .scale(16) /
                                              16 *
                                              display.size.scale,
                                        ),
                                      ),
                                      child: SwipeRecipes(
                                        move:
                                            reason == null &&
                                                (readingMeal?.planned.length ??
                                                        0) >
                                                    1
                                            ? moveDish
                                            : null,
                                        child: RecipeView(
                                          key: ValueKey((
                                            readingMeal?.id,
                                            dish.id,
                                            dish.bodyRev,
                                          )),
                                          note: readingMeal
                                              ?.byDish(dish.id)
                                              ?.note,
                                          dish: dish,
                                          loadPhoto: repository.thumbnail,
                                          reading: readings.putIfAbsent((
                                            readingMeal?.id,
                                            dish.id,
                                          ), ReadingState.new),
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                      if (hasMenu)
                        MenuPage(
                          key: menu,
                          verify: widget.onVerify == null ? null : available,
                          onWish: hasWishes ? () => quickWish(context) : null,
                          onSearchChanged: () => setState(() {}),
                          favorites: favorites,
                          onLibrary: () => switchTab(0),
                          draft: hasTable ? table.draft : null,
                          onSubmit: hasTable
                              ? () => submit(context, ActionType.submit)
                              : null,
                          opening: busy && preview != null,
                          onRecipe: openRecipe,
                        ),
                      if (hasTable)
                        TablePage(
                          create: () => submit(context, ActionType.create),
                          table: table,
                          favorites: favorites,
                          toMenu: () => switchTab(1),
                          read: readMeal,
                          journal: hasJournal
                              ? (m, photos) => fromTable(context, m, photos)
                              : null,
                        ),
                      if (hasJournal)
                        Timeline(
                          key: timeline,
                          api: journal,
                          open: showRecord,
                          switchTab: switchTab,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget library(RecipeStyle s) => ListView.builder(
    controller: listScroll,
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
    itemCount: dishes.length + 2,
    itemBuilder: (context, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
          child: Column(
            children: [
              if (!hasTable || showSearch || search.text.isNotEmpty)
                TextField(
                  autofocus: hasTable && showSearch,
                  controller: search,
                  onChanged: query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => load(),
                  decoration: InputDecoration(
                    hintText: '搜索菜名或食材',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清空搜索',
                            onPressed: () {
                              search.clear();
                              query('');
                            },
                            icon: const Icon(Icons.close),
                          ),
                    filled: true,
                    fillColor: s.accent.withValues(alpha: .43),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              if (hasTable &&
                  (table.cooking != null ||
                      dishes.isNotEmpty ||
                      table.error != null))
                CookingHeader(
                  toMenu: () => switchTab(1),
                  step: (meal, id) =>
                      readings[(meal, id)]?.bookmark ??
                      readings[(meal, id)]?.step?.$1,
                  table: table,
                  repository: repository,
                  open: readMeal,
                  toTable: () {
                    table.manualRefresh(select: table.cooking!.id);
                    switchTab(2);
                  },
                ),
              Row(
                children: [
                  Expanded(
                    child: hasTable
                        ? const Align(
                            alignment: Alignment.centerLeft,
                            child: PaperTitle('全部菜谱'),
                          )
                        : const RecipeHeading('我的菜谱'),
                  ),
                  Text(
                    '${dishes.length}${cursor == null ? "" : "+"} 道',
                    style: TextStyle(color: s.muted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          ),
        );
      }
      final i = index - 1;
      if (i == dishes.length) {
        if (cursor != null) {
          return TextButton(
            onPressed: busy ? null : () => load(more: true),
            child: const Text('加载更多'),
          );
        }
        if (i != 0 || busy || error != null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 54),
          child: Column(
            children: [
              Scene(search.text.isEmpty ? 3 : 5),
              const SizedBox(height: 22),
              Text(
                search.text.trim().isEmpty ? '还没有菜谱' : '没有匹配的菜谱',
                style: s.heading(22),
              ),
              Text(
                search.text.trim().isEmpty ? '在电脑端保存菜谱，再下拉刷新。' : '换个菜名或食材试试。',
              ),
            ],
          ),
        );
      }
      final d = dishes[i];
      final hint = [...d.ingredients].join(' · ');
      return Column(
        key: ValueKey(d.id),
        children: [
          InkWell(
            onTap: busy
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    load(id: d.id);
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  DishPicture(
                    name: d.name,
                    ingredients: d.ingredients,
                    width: 76,
                    cover: d.cover,
                    cutout: d.cutout,
                    fetch: repository.thumbnail,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name, style: s.heading(21)),
                        if (!d.hasSteps || hint.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(
                              !d.hasSteps ? '待补充菜谱' : hint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: s.muted, fontSize: 13),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
          const PaperRule(),
        ],
      );
    },
  );
}
