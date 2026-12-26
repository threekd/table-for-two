import '../../design/feedback.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../meals/meals.dart';
import '../recipes/recipes.dart';
import 'records.dart';
import 'editor.dart';

import 'package:uuid/uuid.dart';

import '../meals/photos.dart';
import '../account/account_api.dart';
part 'memories.dart';
part 'footprints.dart';

class Timeline extends StatefulWidget {
  const Timeline({
    super.key,
    required this.api,
    required this.open,
    required this.switchTab,
  });
  final Journal api;
  final ValueChanged<String> open;
  final ValueChanged<int> switchTab;
  @override
  State<Timeline> createState() => TimelineState();
}

class TimelineState extends State<Timeline> {
  bool filtersVisible = false;
  void toggleFilters() {
    setState(() => filtersVisible = !filtersVisible);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void stats() => openStats(context, widget.api, widget.open);
  final scroll = ScrollController();
  final anchor = GlobalKey();
  final cards = <JournalCard>[];
  String? start, end, cursor, error, focus;
  Dish? dish;
  int? total;
  bool loading = false, moreFailed = false;
  int seq = 0;
  DateTime? lastRead;
  int? lastGeneration;
  void invalidate() => lastRead = null;
  void ifStale() {
    final api = widget.api.table.api;
    if (!loading &&
        (lastGeneration != api.api.cacheFor(api.session)?.generation ||
            lastRead == null ||
            error != null ||
            DateTime.now().difference(lastRead!) >=
                const Duration(minutes: 1))) {
      load(passive: true);
    }
  }

  bool get filtered => start != null || end != null || dish != null;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({
    bool more = false,
    bool passive = false,
    Meal? changed,
    bool reset = false,
  }) async {
    final version = ++seq;
    if (changed != null) {
      if ((start != null && changed.date.compareTo(start!) < 0) ||
          (end != null && changed.date.compareTo(end!) > 0)) {
        start = end = null;
      }
      if (dish != null && changed.byDish(dish!.id) == null) dish = null;
    }
    setState(() {
      loading = true;
      error = null;
      moreFailed = more;
      if (reset) {
        cards.clear();
        cursor = null;
        focus = null;
      }
    });
    if (reset && scroll.hasClients) scroll.jumpTo(0);
    try {
      final cache = widget.api.table.api.api.cacheFor(
        widget.api.table.api.session,
      );
      final stamp = cache?.generation;
      lastGeneration = stamp;
      if (passive && !filtered && cards.isEmpty && cache != null) {
        final saved = await cache.peek('journal');
        if (!mounted || version != seq) return;
        if (saved != null) {
          setState(() {
            cards.addAll(rows(saved.value, 'items').map(JournalCard.new));
            total = saved.value['total'];
            cursor = saved.value['next_cursor'];
          });
          if (cache.fresh(saved.time, const Duration(minutes: 1))) {
            lastRead = saved.time;
            return;
          }
        }
      }
      final result = <String, JournalCard>{
        if (more)
          for (final c in cards) c.id: c,
      };
      String? next = more ? cursor : null;
      final seen = <String>{};
      do {
        final page = await widget.api.page(
          start: start,
          end: end,
          dish: dish?.id,
          cursor: next,
          onPage: !filtered && next == null && cache != null
              ? (raw) => cache.put('journal', raw, stamp!)
              : null,
        );
        if (!mounted || version != seq) return;
        for (final item in page.items) {
          result[item.id] = item;
        }
        total = page.total;
        next = page.cursor;
        if (next != null && !seen.add(next)) throw StateError('重复分页');
      } while (next != null &&
          (changed != null
              ? !result.containsKey(changed.id)
              : !more && !reset && result.length < cards.length));
      lastRead = DateTime.now();
      cursor = next;
      cards
        ..clear()
        ..addAll(result.values);
      focus = changed?.id;
      if (focus != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = anchor.currentContext;
          if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .25);
        });
      }
    } catch (e) {
      if (mounted && version == seq) error = widget.api.failure(e);
    } finally {
      if (mounted && version == seq) setState(() => loading = false);
    }
  }

  Future<void> chooseDate(bool first) async {
    final upper = DateTime.parse(
      widget.api.table.today ??
          DateTime.now().toIso8601String().substring(0, 10),
    );
    final min = !first && start != null ? DateTime.parse(start!) : DateTime(1);
    final max = first && end != null ? DateTime.parse(end!) : upper;
    final initial = first ? start : end;
    final result = await showDatePicker(
      context: context,
      firstDate: min,
      lastDate: max,
      initialDate: initial == null ? max : DateTime.parse(initial),
    );
    if (result == null || !mounted) return;
    final day = result.toIso8601String().substring(0, 10);
    if (first) {
      start = day;
    } else {
      end = day;
    }
    load(reset: true);
  }

  Widget mealPictures(JournalCard card) {
    final ids = <String>[
      if (card.cover != null)
        card.cover!
      else
        for (final d in card.dishes)
          if ((d['photos'] as List?)?.isNotEmpty == true)
            d['photos'][0] as String,
    ];
    final fetch = widget.api.recipes.thumbnail;
    if (ids.isEmpty) return const SizedBox.shrink();
    Widget photo(String id) => ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: DishPicture(width: 300, cover: id, fetch: fetch),
      ),
    );
    return AspectRatio(
      aspectRatio: 1.65,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: photo(ids.first)),
          if (ids.length > 1) ...[
            const SizedBox(width: 4),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  for (final id in ids.skip(1).take(2))
                    Expanded(child: photo(id)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget entry(JournalCard c, int first) {
    final style = RecipeStyle.of(context);
    final date = DateTime.parse(c.date);

    final showDate = first == 0 || cards[first - 1].date != c.date;
    return InkWell(
      key: c.id == focus ? anchor : ValueKey(c.id),
      onTap: () => widget.open(c.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 0, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 54,
              child: showDate
                  ? Semantics(
                      label: c.date,
                      excludeSemantics: true,
                      child: Column(
                        children: [
                          Text('${date.day}', style: style.heading(25)),
                          Text(
                            '周${"一二三四五六日"[date.weekday - 1]}',
                            style: style.heading(14),
                          ),
                        ],
                      ),
                    )
                  : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Swash(
                          color: style.accent,
                          child: Text(c.name, style: style.heading(19)),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${c.dishes.length} 道',
                        style: TextStyle(color: style.muted),
                      ),
                      const PenIcon('right', Icons.chevron_right, size: 17),
                    ],
                  ),
                  mealPictures(c),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      for (final dish in c.dishes)
                        Text(dish['name'], style: style.heading(17)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const PaperRule(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final active = widget.api.table.cooking != null;
    return RefreshIndicator(
      onRefresh: () => load(),
      child: SingleChildScrollView(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (total != null) ...[
              InkWell(
                onTap: () => openStats(context, widget.api, widget.open),
                child: Row(
                  children: [
                    Expanded(
                      child: total == 0
                          ? const PaperTitle('我们的第一顿饭')
                          : Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('我们一起吃过 ', style: style.heading(20)),
                                Swash(
                                  color: style.marker,
                                  underline: true,
                                  child: Text(
                                    '$total',
                                    style: style.heading(24),
                                  ),
                                ),
                                Text(' 顿饭', style: style.heading(20)),
                              ],
                            ),
                    ),
                    const Brand(width: 50),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    icon: const PenIcon(
                      "calendar",
                      Icons.calendar_month_outlined,
                      size: 20,
                    ),
                    label: const Text('食记日历'),
                    onPressed: () async {
                      final day = await calendar(context, widget.api);
                      if (!mounted || day == null) return;
                      if (day.length == 7) {
                        start = '$day-01';
                        final d = DateTime.parse(start!);
                        final last = isoDay(DateTime(d.year, d.month + 1, 0));
                        final upper =
                            widget.api.table.today ?? isoDay(DateTime.now());
                        end = last.compareTo(upper) > 0 ? upper : last;
                      } else {
                        start = end = day;
                      }
                      dish = null;
                      load(reset: true);
                    },
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('补记'),
                    onPressed: () async {
                      final meal = await photoForm(context, widget.api);
                      if (!mounted || meal == null) return;
                      await load(reset: true, changed: meal);
                      if (mounted) widget.open(meal.id);
                    },
                  ),
                ],
              ),
            ],
            if (filtersVisible || filtered)
              Wrap(
                spacing: 6,
                children: [
                  ActionChip(
                    label: Text(start ?? '开始日期'),
                    onPressed: () => chooseDate(true),
                  ),
                  ActionChip(
                    label: Text(end ?? '结束日期'),
                    onPressed: () => chooseDate(false),
                  ),
                  ActionChip(
                    label: Text(dish?.name ?? '按菜品筛选'),
                    onPressed: () async {
                      final d = await chooseDish(context, widget.api);
                      if (mounted && d != null) {
                        dish = d;
                        load(reset: true);
                      }
                    },
                  ),
                  if (filtered)
                    TextButton(
                      onPressed: () {
                        start = end = null;
                        dish = null;
                        load(reset: true);
                      },
                      child: const Text('清空筛选'),
                    ),
                ],
              ),
            if (loading && cards.isEmpty) const DelayedBar(),
            if (error != null)
              Notice('$error · 重试', () => load(more: moreFailed)),
            if (!loading && error == null && cards.isEmpty) ...[
              const SizedBox(height: 22),
              Center(child: Scene(filtered ? 5 : 4)),
              Center(
                child: Text(
                  filtered ? '没有符合条件的食记' : '确认开饭后，这顿饭会出现在这里',
                  style: style.heading(18),
                ),
              ),
              if (!filtered)
                TextButton(
                  onPressed: () => widget.switchTab(active ? 2 : 1),
                  child: Text(active ? '去餐桌' : '去菜单点菜'),
                ),
            ],
            for (final (index, c) in cards.indexed) ...[
              if (index == 0 ||
                  cards[index - 1].date.substring(0, 7) !=
                      c.date.substring(0, 7))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '${c.date.substring(0, 4)} 年 ${DateTime.parse(c.date).month} 月',
                    style: style.heading(20),
                  ),
                ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      children: [
                        const Icon(
                          Icons.circle,
                          size: 10,
                          color: Color(0xffe67754),
                        ),
                        Expanded(
                          child: VerticalDivider(
                            color: style.rule.withValues(alpha: .42),
                          ),
                        ),
                      ],
                    ),
                    Expanded(child: entry(c, index)),
                  ],
                ),
              ),
            ],
            if (cursor != null)
              TextButton(
                onPressed: loading ? null : () => load(more: true),
                child: const Text('加载更多'),
              ),
          ],
        ),
      ),
    );
  }
}

class JournalDetail extends StatefulWidget {
  const JournalDetail(this.api, this.id, this.changed, this.read, {super.key});
  final Journal api;
  final String id;
  final ValueChanged<Meal> changed;
  final ValueChanged<MealItem> read;
  @override
  State<JournalDetail> createState() => _JournalDetailState();
}

class _JournalDetailState extends State<JournalDetail> {
  Meal? record;
  Memory? memory;
  String? error;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.memory(widget.id);
      final data = result.meal;
      if (!mounted) return;
      if (record != null && record!.rev != data.rev) widget.changed(data);
      record = data;
      memory = result;
    } catch (e) {
      if (mounted) error = widget.api.failure(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit(bool photos) async {
    final result = await editRecord(
      context,
      widget.api,
      record!,
      photos: photos,
    );
    if (!mounted) return;
    if (result != null) {
      setState(() {
        record = result;
        error = null;
      });
      widget.changed(result);
      await load();
    } else {
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = record;
    final api = widget.api;
    final style = RecipeStyle.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const PaperTitle('食记详情'),
        actions: [
          if (m != null)
            TextButton(
              onPressed: loading ? null : () => edit(false),
              child: const Text('更正这顿饭'),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(18),
            children: [
              if (loading) const LinearProgressIndicator(),
              if (error != null)
                TextButton(onPressed: load, child: Text('$error · 重试')),
              if (m != null) ...[
                Text(m.label, style: style.heading(23)),
                const SizedBox(height: 14),
                if (m.photos.isNotEmpty)
                  PhotoStrip(api.recipes, m.photos, width: 235),
                TextButton.icon(
                  onPressed: loading ? null : () => edit(true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(m.photos.isEmpty ? '补拍合照' : '管理合照'),
                ),
                if (m.note != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(m.note!),
                  ),
                const PaperRule(),
                Text('实做 · ${m.items.length} 道', style: style.heading(19)),
                for (final i in m.items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: DishPicture(
                      cover: memory?.photos(i.id).firstOrNull ?? i.cover,
                      cutout: memory?.photos(i.id).isNotEmpty == true
                          ? null
                          : i.cutout,
                      width: 60,
                      fetch: api.recipes.thumbnail,
                    ),
                    title: Text(i.name),
                    subtitle: i.note == null ? null : Text(i.note!),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: memory?.enabled != true
                        ? () => widget.read(i)
                        : () async {
                            await page<void>(
                              context,
                              DishMemory(
                                api,
                                memory!,
                                i,
                                widget.read,
                                widget.changed,
                              ),
                            );
                            if (mounted) load();
                          },
                  ),
                if (memory?.enabled == true) ...[
                  const PaperRule(),
                  writingSection(context, api, memory!, 'diary', null, (fresh) {
                    setState(() {
                      memory = fresh;
                      record = fresh.meal;
                    });
                    widget.changed(fresh.meal);
                  }),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
