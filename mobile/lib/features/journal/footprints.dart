part of 'timeline.dart';

String isoDay(DateTime day) => day.toIso8601String().substring(0, 10);

typedef _Dates = ({String from, String to, bool backfill, bool whole});

Future<_Dates?> _calendar(
  BuildContext context,
  Journal api,
  DateTime today, {
  bool range = false,
  _Query? initial,
  DateTime? at,
  String? watching,
  String? dishName,
}) {
  var month =
      at ?? (initial?.from == null ? today : DateTime.parse(initial!.from!));
  month = DateTime(month.year, month.month);
  var years = false;
  String? first = initial?.from, last = initial?.to;
  var request = range
      ? Future.value(<String, dynamic>{'days': <String, dynamic>{}})
      : api.stats('all', watching);
  return showModalBottomSheet<_Dates>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final style = RecipeStyle.of(ctx);
        final upper = DateTime(today.year, today.month);
        void shift(int delta) {
          final next = DateTime(month.year, month.month + delta);
          if (!range) first = null;
          if (years && next.year == upper.year && next.isAfter(upper)) {
            update(() => month = upper);
            return;
          }
          if (next.year >= 1 && !next.isAfter(upper)) {
            update(() => month = next);
          }
        }

        void done(
          String from,
          String to, {
          bool add = false,
          bool whole = false,
        }) => Navigator.pop(ctx, (
          from: from,
          to: to,
          backfill: add,
          whole: whole,
        ));
        final end = DateTime(month.year, month.month + 1, 0);
        final prefix = _ym(month);
        final count = (month.weekday - 1 + end.day + 6) ~/ 7;
        final scaling = MediaQuery.textScalerOf(ctx).scale(18);
        return SheetFrame(
          header: Row(
            children: [
              if (years)
                IconButton(
                  onPressed: () => update(() => years = false),
                  icon: const Icon(Icons.arrow_back),
                )
              else
                const SizedBox(width: 48),
              Expanded(
                child: PaperTitle(
                  years
                      ? '选择年月'
                      : range
                      ? '选择日期范围'
                      : '食记日历',
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          body: FutureBuilder(
            future: request,
            builder: (ctx, snap) {
              if (snap.hasError) {
                return TextButton(
                  onPressed: () =>
                      update(() => request = api.stats('all', watching)),
                  child: Text('${api.failure(snap.error!)} · 重试'),
                );
              }
              if (!snap.hasData) return const DelayedBar();
              final days = snap.data!['days'] as Json;
              final meals = days.entries
                  .where((e) => e.key.startsWith(prefix))
                  .fold(0, (n, e) => n + (e.value as int));
              final empty = first != null && !range && !days.containsKey(first);
              Widget cell(int day) {
                if (day < 1 || day > end.day) return const SizedBox.shrink();
                final value = DateTime(month.year, month.month, day);
                final id = isoDay(value);
                final selected = first == id || last == id;
                final dot = (days[id] as int? ?? 0).clamp(0, 3);
                final band =
                    range &&
                    first != null &&
                    last != null &&
                    id.compareTo(first!) >= 0 &&
                    id.compareTo(last!) <= 0;
                return Semantics(
                  selected: selected,
                  label: '$id · ${days[id] ?? 0} 顿饭',
                  child: InkWell(
                    onTap: value.isAfter(today)
                        ? null
                        : () {
                            if (range) {
                              update(() {
                                if (first == null || last != null) {
                                  first = id;
                                  last = null;
                                } else if (first!.compareTo(id) > 0) {
                                  last = first;
                                  first = id;
                                } else {
                                  last = id;
                                }
                              });
                            } else if (dot > 0) {
                              done(id, id);
                            } else {
                              update(() => first = id);
                            }
                          },
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: band
                            ? style.accent.withValues(alpha: .45)
                            : null,
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(id == first ? 26 : 0),
                          right: Radius.circular(id == last ? 26 : 0),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: id == isoDay(today)
                                  ? Border.all(color: style.ink, width: 1.4)
                                  : null,
                              color: selected ? style.accent : null,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$day',
                                style: style
                                    .heading(18)
                                    .copyWith(
                                      color: value.isAfter(today)
                                          ? style.muted.withValues(alpha: .45)
                                          : style.ink,
                                    ),
                              ),
                            ),
                          ),
                          SizedBox(
                            height: 6,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (int j = 0; j < dot; j++)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    child: Icon(
                                      Icons.circle,
                                      size: 5,
                                      color: Color(0xffe87852),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return SingleChildScrollView(
                child: Column(
                  children: [
                    const PaperRule(),
                    if (dishName != null)
                      Text('$dishName · 制作日历', style: style.heading(17)),
                    Row(
                      children: [
                        IconButton(
                          onPressed:
                              month.year == 1 && (years || month.month == 1)
                              ? null
                              : () => shift(years ? -12 : -1),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: TextButton(
                            onPressed: () => update(() => years = !years),
                            child: Text(
                              years
                                  ? '${month.year} 年'
                                  : '${month.year}年${month.month}月  ﹀',
                              style: style.heading(20),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed:
                              (years
                                  ? month.year == today.year
                                  : month == upper)
                              ? null
                              : () => shift(years ? 12 : 1),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    if (years) ...[
                      for (var row = 0; row < 4; row++) ...[
                        Row(
                          children: [
                            for (final m in [
                              row * 3 + 1,
                              row * 3 + 2,
                              row * 3 + 3,
                            ])
                              Expanded(
                                child: TextButton(
                                  onPressed:
                                      DateTime(month.year, m).isAfter(upper)
                                      ? null
                                      : () => update(() {
                                          if (!range) first = null;
                                          month = DateTime(month.year, m);
                                          years = false;
                                        }),
                                  child: Swash(
                                    color: m == month.month
                                        ? style.accent
                                        : Colors.transparent,
                                    child: Text(
                                      '$m月',
                                      style: style
                                          .heading(18)
                                          .copyWith(
                                            color:
                                                DateTime(
                                                  month.year,
                                                  m,
                                                ).isAfter(upper)
                                                ? style.muted
                                                : style.ink,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const PaperRule(),
                      ],
                      TextButton(
                        onPressed: () => update(() {
                          month = upper;
                          years = false;
                        }),
                        child: const Text('回到本月'),
                      ),
                    ] else ...[
                      GestureDetector(
                        onHorizontalDragEnd: (d) {
                          final v = d.primaryVelocity ?? 0;
                          if (v.abs() > 80) shift(v > 0 ? -1 : 1);
                        },
                        child: Column(
                          children: [
                            Row(
                              children: [
                                for (final w in '一二三四五六日'.split(''))
                                  Expanded(
                                    child: Center(
                                      child: Text(w, style: style.heading(16)),
                                    ),
                                  ),
                              ],
                            ),
                            for (int row = 0; row < count; row++) ...[
                              const Divider(height: 1),
                              SizedBox(
                                height: scaling * 1.6 + 20,
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (int c = 0; c < 7; c++)
                                      Expanded(
                                        child: cell(
                                          row * 7 + c + 2 - month.weekday,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const PaperRule(),
                      if (range) ...[
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            first == null
                                ? '请选择开始日期'
                                : last == null
                                ? '$first · 请选择结束日期'
                                : '$first 至 $last',
                          ),
                        ),
                        Row(
                          children: [
                            TextButton(
                              onPressed: () => update(() {
                                first = last = null;
                              }),
                              child: const Text('重置'),
                            ),
                            Expanded(
                              child: FilledButton(
                                onPressed: first == null
                                    ? null
                                    : () => done(first!, last ?? first!),
                                child: const Text('确定'),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 66),
                          child: Center(
                            child: Text(
                              empty
                                  ? '${_short(first!)}${watching == null ? "还没有记录" : "没有制作记录"}'
                                  : watching == null
                                  ? '本月一起吃过 $meals 顿饭'
                                  : '本月做过 $meals 次',
                              style: style.heading(18),
                            ),
                          ),
                        ),
                        _actions(
                          ctx,
                          '回到今天',
                          () => update(() {
                            month = upper;
                            first = null;
                          }),
                          watching != null
                              ? '查看本月制作记录'
                              : empty
                              ? '＋ 补记这一天'
                              : '查看本月全部食记',
                          () {
                            if (empty && watching == null) {
                              done(first!, first!, add: true);
                              return;
                            }
                            done(
                              isoDay(month),
                              isoDay(end.isAfter(today) ? today : end),
                              whole: true,
                            );
                          },
                        ),
                      ],
                    ],
                  ],
                ),
              );
            },
          ),
        );
      },
    ),
  );
}

Future<bool?> openStats(
  BuildContext context,
  Journal api,
  ValueChanged<String> open,
) {
  String period = 'all';
  bool allDishes = false;
  var request = api.stats(period);
  return page<bool>(
    context,
    Scaffold(
      appBar: AppBar(
        title: const PaperTitle('餐桌足迹'),
        actions: [
          Builder(
            builder: (ctx) => IconButton(
              tooltip: '食记日历',
              icon: const PenIcon('calendar', Icons.calendar_month_outlined),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: StatefulBuilder(
          builder: (ctx, update) {
            final s = RecipeStyle.of(ctx);
            return Column(
              children: [
                Wrap(
                  spacing: 12,
                  children: [
                    for (final e in const {
                      'all': '全部',
                      'year': '今年',
                      'month': '本月',
                    }.entries)
                      ChoiceChip(
                        label: Text(e.value),
                        selected: period == e.key,
                        onSelected: (_) => update(() {
                          period = e.key;
                          request = api.stats(period);
                        }),
                      ),
                  ],
                ),
                Expanded(
                  child: FutureBuilder(
                    future: request,
                    builder: (ctx, snap) {
                      if (snap.hasError) {
                        return Center(
                          child: TextButton(
                            onPressed: () =>
                                update(() => request = api.stats(period)),
                            child: Text('${api.failure(snap.error!)} · 重试'),
                          ),
                        );
                      }
                      if (snap.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final data = snap.data!;
                      final ranking = rows(data, 'ranking');
                      final months = <String, int>{};
                      for (final e in (data['days'] as Json).entries) {
                        final key = e.key.substring(
                          0,
                          period == 'month' ? 10 : 7,
                        );
                        months[key] = (months[key] ?? 0) + (e.value as int);
                      }
                      final keys = months.keys.toList()..sort();
                      final peak = months.values.fold<int>(
                        1,
                        (v, n) => n > v ? n : v,
                      );
                      return ListView(
                        padding: const EdgeInsets.all(18),
                        children: [
                          NotePaper(
                            child: Column(
                              children: [
                                const Brand(width: 68),
                                if (data['first'] != null)
                                  Text('从 ${data["first"]} 开始'),
                                Text(
                                  '我们一起吃过 ${data["total"]} 顿饭',
                                  style: s.heading(24),
                                ),
                                const PaperRule(),
                                Text(
                                  '做过 ${ranking.length} 道菜   ·   实现 ${data["wishes"]} 个愿望',
                                ),
                              ],
                            ),
                          ),
                          if (keys.isEmpty)
                            const Center(child: Scene(4, width: 135)),
                          if (keys.isNotEmpty) ...[
                            if (keys.length == 1)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Text(
                                  '${keys.single} · 共 ${months.values.single} 顿饭',
                                  style: s.heading(19),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            if (keys.length > 1) ...[
                              PaperTitle(period == 'month' ? '每日用餐' : '每月用餐'),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    for (final key in keys)
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Column(
                                          children: [
                                            Text('${months[key]}'),
                                            Container(
                                              width: 24,
                                              height: 90 * months[key]! / peak,
                                              decoration: BoxDecoration(
                                                color: s.accent,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                            ),
                                            Text(
                                              period == 'month'
                                                  ? key.substring(8)
                                                  : key,
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                            const PaperTitle('常做的菜'),
                            for (final (i, d)
                                in ranking
                                    .take(allDishes ? ranking.length : 5)
                                    .indexed)
                              ListTile(
                                leading: _thumbnail(api, d, 48),
                                title: Text('${i + 1}. ${d["name"]}'),
                                subtitle: LinearProgressIndicator(
                                  value: d['count'] / ranking.first['count'],
                                  color: s.accent,
                                  backgroundColor: s.paper,
                                ),
                                trailing: Text('${d["count"]} 次  ›'),
                                onTap: () => page<void>(
                                  ctx,
                                  History(api, d['id'], d['name'], open),
                                ),
                              ),
                            if (ranking.length > 5)
                              TextButton(
                                onPressed: () =>
                                    update(() => allDishes = !allDishes),
                                child: Text(allDishes ? '收起排行' : '查看全部排行'),
                              ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class History extends StatefulWidget {
  const History(this.api, this.id, this.name, this.open, {super.key});
  final Journal api;
  final String id, name;
  final ValueChanged<String> open;
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  late var request = load();
  Future<List<JournalCard>> load() async {
    final items = <String, JournalCard>{};
    String? next;
    final seen = <String>{};
    do {
      final result = await widget.api.page(dish: widget.id, cursor: next);
      for (final row in result.items) {
        items[row.id] = row;
      }
      next = result.cursor;
      if (next != null && !seen.add(next)) throw StateError('分页重复');
    } while (next != null && mounted);
    return items.values.toList();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const PaperTitle('历次制作记录')),
    body: SafeArea(
      child: FutureBuilder(
        future: request,
        builder: (ctx, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => request = load()),
                child: Text('${widget.api.failure(snap.error!)} · 重试'),
              ),
            );
          }
          if (!snap.hasData) {
            return Column(children: [Text(widget.name), const DelayedBar()]);
          }
          final items = snap.data!;
          if (items.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 48, 20, 24),
              children: [
                const Center(child: Scene(4, width: 168)),
                const SizedBox(height: 16),
                Text(
                  widget.name,
                  textAlign: TextAlign.center,
                  style: RecipeStyle.of(ctx).heading(22),
                ),
                const SizedBox(height: 10),
                const Text('还没有这道菜的制作记录', textAlign: TextAlign.center),
              ],
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(18),
            itemCount: items.length + 1,
            itemBuilder: (ctx, i) {
              if (i == 0) {
                final current = items.first.dishes.firstWhere(
                  (d) => d['dish_id'] == widget.id,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        DishPicture(
                          name: widget.name,
                          cover: current['cover']?['id'],
                          cutout: current['cutout']?['id'],
                          width: 66,
                          fetch: widget.api.recipes.thumbnail,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.name,
                                style: RecipeStyle.of(ctx).heading(21),
                              ),
                              Text(
                                '一起吃过 ${items.length} 次',
                                style: RecipeStyle.of(ctx).heading(18),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (items.length > 1)
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text('首次 ${items.last.date}'),
                          Text('最近 ${items.first.date}'),
                        ],
                      ),
                    const SizedBox(height: 12),
                    const PaperRule(),
                  ],
                );
              }
              final row = items[i - 1];
              final dish = row.dishes.firstWhere(
                (d) => d['dish_id'] == widget.id,
              );
              final photos = List<String>.from(dish['photos'] ?? []);
              return InkWell(
                onTap: () => widget.open(row.id),
                child: NotePaper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${row.date} · ${row.name}  ›',
                        style: RecipeStyle.of(ctx).heading(20),
                      ),
                      if (photos.isNotEmpty) Album(widget.api.recipes, photos),
                      for (final e in dish['writing'] ?? [])
                        Padding(
                          padding: const EdgeInsets.only(top: 9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                children: [
                                  Text(
                                    e["author"],
                                    style: RecipeStyle.of(ctx).heading(16),
                                  ),
                                  if (e["stars"] == null)
                                    const Text("烹饪心得")
                                  else
                                    Text(
                                      "★" * (e["stars"] as int),
                                      style: const TextStyle(
                                        color: Color(0xffc37319),
                                      ),
                                    ),
                                ],
                              ),
                              if (e["body"] != "")
                                Text(
                                  e["body"],
                                  style: const TextStyle(height: 1.5),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
