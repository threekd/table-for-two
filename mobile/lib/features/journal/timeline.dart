import '../../design/feedback.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../meals/meals.dart';
import '../recipes/recipes.dart';
import '../account/settings_page.dart' show AccountPortrait;
import 'records.dart';
import 'editor.dart';

import 'package:uuid/uuid.dart';

import '../meals/photos.dart';
import '../meals/meal_fields.dart';

import '../account/account_api.dart';

import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
part 'served.dart';
part 'simple_items.dart';
part 'rating_ui.dart';
part 'filters.dart';
part 'memories.dart';
part 'footprints.dart';

class Timeline extends StatefulWidget {
  const Timeline({
    super.key,
    required this.api,
    required this.open,
    required this.switchTab,
    this.filterChanged,
    this.openNote,
  });
  final void Function(String, String?)? openNote;
  final ValueChanged<bool>? filterChanged;
  final Journal api;
  final ValueChanged<String> open;
  final ValueChanged<int> switchTab;
  @override
  State<Timeline> createState() => TimelineState();
}

class TimelineState extends State<Timeline> {
  _Query _query = _Query();
  bool get filtered => _query.active;
  DateTime get today =>
      DateTime.parse(widget.api.table.today ?? isoDay(DateTime.now()));
  double savedOffset = 0;
  int savedCount = 0;
  bool far = false;
  Future<void> toggleFilters() async {
    final value = await _search(context, widget.api, _query, today);
    if (mounted && value != null) _applyQuery(value);
  }

  void top() {
    if (scroll.hasClients) {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _applyQuery(_Query next) async {
    if (!filtered && next.active) {
      savedOffset = scroll.hasClients ? scroll.offset : 0;
      savedCount = cards.length;
    }
    final restore = filtered && !next.active;
    _query = next;
    widget.filterChanged?.call(filtered);
    await load(reset: true, restore: restore ? savedCount : 0);
    if (!mounted || !restore || filtered) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !filtered && scroll.hasClients) {
        scroll.jumpTo(savedOffset.clamp(0, scroll.position.maxScrollExtent));
      }
    });
  }

  Future<void> dates([DateTime? month]) async {
    final dish = _query.dishes.length == 1
        ? _query.dishes.entries.single
        : null;
    final result = await _calendar(
      context,
      widget.api,
      today,
      at: month,
      watching: dish?.key,
      dishName: dish?.value,
    );
    if (!mounted || result == null) return;
    if (result.backfill) {
      await add(DateTime.parse(result.from));
      return;
    }
    final d = DateTime.parse(result.from);
    _applyQuery(
      _query.copy()..dates(
        result.from,
        result.to,
        result.whole ? '${d.year}年${d.month}月' : '自定义',
      ),
    );
  }

  Future<void> add([DateTime? day]) async {
    final meal = await photoForm(context, widget.api, initial: day);
    if (!mounted || meal == null) return;
    _query = _Query();
    widget.filterChanged?.call(false);
    await load(reset: true, changed: meal);
    if (mounted) widget.open(meal.id);
  }

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (!mounted || !scroll.hasClients) return;
      final pos = scroll.position;
      if ((pos.pixels > 950) != far) setState(() => far = !far);
      if (pos.extentAfter < 420 &&
          !loading &&
          cursor != null &&
          error == null) {
        load(more: true);
      }
    });
  }

  void stats() => openStats(context, widget.api, widget.open);
  final scroll = ScrollController();

  final cards = <JournalCard>[];
  String? cursor, error;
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
    int restore = 0,
  }) async {
    final version = ++seq;
    setState(() {
      loading = true;
      error = null;
      moreFailed = more;
      if (reset) {
        cards.clear();
        cursor = null;
        total = null;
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
            cursor = saved.value.containsKey('matched')
                ? saved.value['next_cursor']
                : null;
          });
          if (saved.value.containsKey('matched') &&
              cache.fresh(saved.time, const Duration(minutes: 1))) {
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
          start: _query.from,
          end: _query.to,
          dish: _query.dishes.length == 1 ? _query.dishes.keys.single : null,
          filters: _query.params,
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
          !more &&
          result.length < (reset ? restore : cards.length));
      lastRead = DateTime.now();
      cursor = next;
      cards
        ..clear()
        ..addAll(result.values);
    } catch (e) {
      if (mounted && version == seq) error = widget.api.failure(e);
    } finally {
      if (mounted && version == seq) setState(() => loading = false);
    }
  }

  Widget summary(RecipeStyle style) {
    if (filtered) {
      final options = <({String title, void Function(_Query) clear})>[
        if (_query.q.isNotEmpty) (title: _query.q, clear: (d) => d.q = ''),
        if (_query.from != null)
          (title: _query.label, clear: (d) => d.dates(null, null)),
        for (final id in _query.kinds)
          (title: mealKinds[id]!, clear: (d) => d.kinds.remove(id)),
        for (final e in _query.dishes.entries)
          (title: e.value, clear: (d) => d.dishes.remove(e.key)),
        for (final id in _query.content)
          (title: _flags[id]!, clear: (d) => d.content.remove(id)),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final opt in options.take(3))
                _chip(opt.title, true, () {
                  final d = _query.copy();
                  opt.clear(d);
                  _applyQuery(d);
                }, remove: true),
              if (options.length > 3)
                ActionChip(
                  label: Text('另有${options.length - 3}项'),
                  onPressed: toggleFilters,
                ),
              TextButton(
                onPressed: () => _applyQuery(_Query()),
                child: const Text('清空筛选'),
              ),
            ],
          ),
          if (total != null && cards.isNotEmpty)
            Text('找到 $total 顿饭', style: style.heading(20)),
        ],
      );
    }
    if (total == null && cards.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        InkWell(
          onTap: stats,
          child: Row(
            children: [
              Expanded(
                child: total == 0
                    ? const PaperTitle('从第一顿饭开始记录吧')
                    : Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('我们一起吃过 ', style: style.heading(19)),
                          Swash(
                            underline: true,
                            color: style.marker,
                            child: Text(
                              '${total ?? cards.length}',
                              style: style.heading(29),
                            ),
                          ),
                          Text(' 顿饭', style: style.heading(19)),
                        ],
                      ),
              ),
              const Brand(width: 60),
            ],
          ),
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: style.rule.withValues(alpha: .55)),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => dates(),
                  icon: const PenIcon(
                    'calendar',
                    Icons.calendar_month_outlined,
                    size: 19,
                  ),
                  label: const Text('食记日历'),
                ),
              ),
              Container(width: 1, height: 19, color: style.rule),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => add(),
                  icon: const PenIcon('add', Icons.add, size: 18),
                  label: const Text('补记'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget empty(RecipeStyle style) {
    final failed = error != null;
    final single =
        _query.from != null &&
        _query.from == _query.to &&
        _query.dishes.isEmpty &&
        _query.q.isEmpty &&
        _query.kinds.isEmpty &&
        _query.content.isEmpty;
    return Column(
      children: [
        const SizedBox(height: 24),
        Scene(
          failed
              ? 8
              : filtered
              ? 5
              : 4,
          width: 165,
        ),
        Text(
          failed
              ? '暂时无法加载食记'
              : single
              ? '${_short(_query.from!)}还没有记录'
              : filtered
              ? '没有找到相关食记'
              : '还没有用餐记录',
          style: style.heading(21),
        ),
        const SizedBox(height: 8),
        Text(
          failed
              ? error!
              : filtered
              ? '换个关键词或筛选条件吧'
              : '每一次开饭，都会记录在这里',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () {
            if (failed) {
              load();
            } else if (single) {
              add(DateTime.parse(_query.from!));
            } else if (filtered) {
              _applyQuery(_Query());
            } else {
              widget.switchTab(2);
            }
          },
          child: Text(
            failed
                ? '重试'
                : single
                ? '补记这一天'
                : filtered
                ? '查看全部食记'
                : '去餐桌看看',
          ),
        ),
        if (!failed && !filtered)
          TextButton(onPressed: () => add(), child: const Text('补记一顿饭')),
      ],
    );
  }

  Widget entry(JournalCard c, int index) {
    final style = RecipeStyle.of(context);
    final day = DateTime.parse(c.date);
    final show = index == 0 || cards[index - 1].date != c.date;
    final ids = <String>[
      if (c.cover != null)
        c.cover!
      else
        for (final d in c.dishes)
          if ((d['photos'] as List?)?.isNotEmpty == true) d['photos'][0],
    ];
    final rated = <({Json dish, List<Json> ratings})>[];
    final other = <Json>[];
    final simple = <Json>[];
    for (final dish in c.dishes) {
      if (dish['is_simple'] == true) {
        simple.add(dish);
        continue;
      }
      final ratings = (dish['writing'] as List? ?? [])
          .cast<Json>()
          .where((w) => w['topic'] == 'rating')
          .toList();
      if (ratings.isEmpty) {
        other.add(dish);
      } else {
        rated.add((dish: dish, ratings: ratings));
      }
    }
    final regularCount = rated.length + other.length;
    final notes = [
      ...c.diaries,
      if (_query.q.isNotEmpty)
        for (final d in c.dishes)
          for (final w in (d['writing'] as List? ?? []))
            if (w['topic'] == 'lesson' &&
                (w['body'] as String).toLowerCase().contains(
                  _query.q.trim().toLowerCase(),
                ))
              w as Json,
    ];
    final color = switch (c.kind) {
      'lunch' => const Color(0xffe4edce),
      'breakfast' => style.marker,
      'late_night' => const Color(0xffe6dff2),
      _ => style.accent,
    };
    return InkWell(
      key: ValueKey(c.id),
      onTap: () => widget.open(c.id),
      child: CustomPaint(
        painter: _Line(show, index == cards.length - 1 && cursor == null),
        child: Padding(
          padding: const EdgeInsets.only(left: 9, top: 6, bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 350 ? 43 : 53,
                child: show
                    ? InkWell(
                        onTap: () =>
                            _applyQuery(_query.copy()..dates(c.date, c.date)),
                        child: Semantics(
                          label: c.date,
                          child: Column(
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${day.day}',
                                  style: style.heading(23),
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '周${'一二三四五六日'[day.weekday - 1]}',
                                  style: style.heading(14),
                                ),
                              ),
                            ],
                          ),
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
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Swash(
                              color: style.painted ? color : style.accent,
                              child: Text(c.name, style: style.heading(19)),
                            ),
                          ),
                        ),
                        if (regularCount > 0)
                          Text(
                            '$regularCount 道',
                            style: TextStyle(color: style.muted),
                          ),
                        const PenIcon('right', Icons.chevron_right, size: 16),
                      ],
                    ),
                    if (ids.isNotEmpty)
                      NotePaper(
                        tint: Colors.white,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: ids.length == 2 ? 1.8 : 1.38,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    spacing: 3,
                                    children: [
                                      Expanded(
                                        flex: ids.length > 2 ? 3 : 2,
                                        child: Snapshot(
                                          widget.api.recipes,
                                          ids.first,
                                        ),
                                      ),
                                      if (ids.length >= 2)
                                        Expanded(
                                          flex: 2,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            spacing: 3,
                                            children: [
                                              for (final id
                                                  in ids.skip(1).take(2))
                                                Expanded(
                                                  child: Snapshot(
                                                    widget.api.recipes,
                                                    id,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (c.count > 1)
                                    Positioned(
                                      right: 5,
                                      bottom: 5,
                                      child: photoBadge('▣ ${c.count}'),
                                    ),
                                ],
                              ),
                            ),
                            if (rated.isEmpty && other.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _names(other, style, false, widget.api),
                            ],
                          ],
                        ),
                      ),
                    for (final entry in rated)
                      InkWell(
                        onTap: widget.openNote == null
                            ? null
                            : () => widget.openNote!(
                                c.id,
                                entry.dish['item_id'] ??
                                    entry.ratings.first['item_id'],
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                entry.dish['name'],
                                style: style.heading(17),
                              ),
                              _Ratings(widget.api, entry.ratings),
                            ],
                          ),
                        ),
                      ),
                    if (other.isNotEmpty && (ids.isEmpty || rated.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: _names(
                          other,
                          style,
                          rated.isEmpty && other.length <= 3,
                          widget.api,
                        ),
                      ),
                    if (simple.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(
                          top: regularCount == 0 ? 8 : 2,
                          bottom: 10,
                        ),
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 6,
                          children: [
                            for (final dish in simple)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _thumbnail(
                                    widget.api,
                                    dish,
                                    regularCount == 0 ? 42 : 32,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      dish['name'],
                                      style: style
                                          .heading(regularCount == 0 ? 16 : 15)
                                          .copyWith(color: style.muted),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    for (final n in notes)
                      InkWell(
                        onTap: widget.openNote == null
                            ? null
                            : () => widget.openNote!(c.id, n['item_id']),
                        child: _excerpt(style, n, _query.q),
                      ),
                    const PaperRule(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final groups = <String, List<int>>{};
    for (final (i, c) in cards.indexed) {
      (groups[c.date.substring(0, 7)] ??= []).add(i);
    }
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () => load(),
          child: CustomScrollView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      summary(style),
                      if (loading && cards.isEmpty) const DelayedBar(),
                      if (error != null && cards.isNotEmpty)
                        Notice(
                          '暂时无法刷新，保留上次内容 · 重试',
                          () => load(more: moreFailed),
                        ),
                      if (cards.isEmpty && !loading) empty(style),
                    ],
                  ),
                ),
              ),
              for (final e in groups.entries)
                SliverMainAxisGroup(
                  slivers: [
                    PinnedHeaderSliver(
                      child: Material(
                        color: style.paper,
                        child: InkWell(
                          onTap: () => dates(DateTime.parse('${e.key}-01')),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Flexible(
                                  child: Swash(
                                    color: style.marker,
                                    underline: true,
                                    child: Text(
                                      '${e.key.substring(0, 4)} 年 ${int.parse(e.key.substring(5))} 月',
                                      style: style.heading(20),
                                    ),
                                  ),
                                ),
                                const Icon(Icons.keyboard_arrow_down, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      sliver: SliverList.builder(
                        itemCount: e.value.length,
                        itemBuilder: (_, i) =>
                            entry(cards[e.value[i]], e.value[i]),
                      ),
                    ),
                  ],
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 25),
                  child: Column(
                    children: [
                      if (cursor != null)
                        TextButton(
                          onPressed: loading ? null : () => load(more: true),
                          child: const Text('加载更多'),
                        ),
                      if (cards.isNotEmpty &&
                          !filtered &&
                          cursor == null &&
                          !loading &&
                          error == null) ...[
                        const SizedBox(height: 16),
                        const Icon(Icons.favorite_border, size: 19),
                        Text('这是我们的第一顿饭', style: style.heading(17)),
                        Text(
                          '${cards.last.date.substring(0, 4)}年${_short(cards.last.date)}',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (far)
          Positioned(
            bottom: 14,
            right: 12,
            child: IconButton.filledTonal(
              onPressed: top,
              tooltip: '回到顶部',
              icon: const Icon(Icons.arrow_upward),
            ),
          ),
      ],
    );
  }
}

class _Line extends CustomPainter {
  const _Line(this.show, this.end);
  final bool show, end;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xffe67754)
      ..strokeWidth = 1;
    if (show) canvas.drawCircle(const Offset(4, 19), 4, p);
    p.color = p.color.withValues(alpha: .62);
    for (double y = 0; y < (end ? 19 : size.height); y += 5) {
      canvas.drawLine(Offset(4, y), Offset(4, y + 2), p);
    }
  }

  @override
  bool shouldRepaint(_Line old) => show != old.show || end != old.end;
}

Widget _thumbnail(Journal api, Json dish, double width) => DishPicture(
  name: dish['name'],
  cover: dish['cover']?['id'],
  cutout: dish['cutout']?['id'],
  fetch: api.recipes.thumbnail,
  width: width,
);

Widget _names(List<Json> dishes, RecipeStyle s, bool art, Journal api) => Wrap(
  spacing: 8,
  runSpacing: 4,
  children: [
    for (final d in dishes)
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (art) _thumbnail(api, d, 60),
          Text(d['name'], style: s.heading(16)),
        ],
      ),
  ],
);

Widget _excerpt(RecipeStyle s, Json note, String q) {
  final String body = note['body'];
  final at = q.isEmpty
      ? -1
      : (RegExp(
              RegExp.escape(q),
              caseSensitive: false,
            ).firstMatch(body)?.start ??
            -1);
  final start = at > 16 ? at - 12 : 0;
  final lesson = note['topic'] == 'lesson';
  return NotePaper(
    tint: Color.alphaBlend(
      (lesson || note['mine'] == true ? s.accent : s.marker).withValues(
        alpha: .25,
      ),
      s.paper,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${note["author"]} · ${lesson ? "烹饪心得" : "日记"}',
          style: s.heading(15),
        ),
        if (body.trim().isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                if (start > 0) const TextSpan(text: '…'),
                if (at < 0)
                  TextSpan(text: body)
                else ...[
                  TextSpan(text: body.substring(start, at)),
                  TextSpan(
                    text: body.substring(at, at + q.length),
                    style: TextStyle(
                      decoration: TextDecoration.underline,
                      decorationColor: s.marker,
                      decorationThickness: 3,
                    ),
                  ),
                  TextSpan(text: body.substring(at + q.length)),
                ],
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    ),
  );
}

class JournalDetail extends StatefulWidget {
  const JournalDetail(
    this.api,
    this.id,
    this.changed,
    this.read, {
    super.key,
    this.focusNote = false,
    this.itemId,
  });
  final bool focusNote;
  final String? itemId;
  final Journal api;
  final String id;
  final ValueChanged<Meal> changed;
  final ValueChanged<MealItem> read;
  @override
  State<JournalDetail> createState() => _JournalDetailState();
}

class _JournalDetailState extends State<JournalDetail> {
  bool jumped = false;
  final detailScroll = ScrollController();
  @override
  void dispose() {
    detailScroll.dispose();
    super.dispose();
  }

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
      if (widget.focusNote && !jumped) {
        jumped = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          final item = data.items
              .where((i) => i.id == widget.itemId)
              .firstOrNull;
          if (item != null) {
            await page<void>(
              context,
              DishMemory(widget.api, result, item, widget.read, widget.changed),
            );
            if (mounted) load();
          } else if (detailScroll.hasClients) {
            detailScroll.jumpTo(detailScroll.position.maxScrollExtent);
          }
        });
      }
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
    final simple = m?.items.where((i) => i.simple).toList() ?? <MealItem>[];
    Future<void> openItem(MealItem i) async {
      await page<void>(
        context,
        DishMemory(api, memory!, i, widget.read, widget.changed),
      );
      if (mounted) load();
    }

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
            controller: detailScroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(18),
            children: [
              if (loading && m == null) const DelayedBar(),
              if (error != null)
                TextButton(onPressed: load, child: Text('$error · 重试')),
              if (m != null) ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${m.date} · 周${"一二三四五六日"[DateTime.parse(m.date).weekday - 1]}',
                      style: style.heading(19),
                    ),
                    Swash(
                      color: style.accent,
                      child: Text(
                        m.custom ?? mealKinds[m.kind]!,
                        style: style.heading(17),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (m.photos.isNotEmpty)
                  NotePaper(
                    tint: Colors.white,
                    child: Album(api.recipes, m.photos),
                  ),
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
                Text(
                  simple.isEmpty
                      ? '实做 · ${m.items.length} 道'
                      : '这一餐 · ${m.items.length} 项',
                  style: style.heading(19),
                ),
                for (final i in m.items.where((i) => !i.simple))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: DishPicture(
                      name: i.name,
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
                        : () => openItem(i),
                  ),
                if (simple.isNotEmpty)
                  _SimpleItems(
                    api: api,
                    data: memory,
                    items: simple,
                    mixed: simple.length < m.items.length,
                    onOpen: memory?.enabled == true ? openItem : null,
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
