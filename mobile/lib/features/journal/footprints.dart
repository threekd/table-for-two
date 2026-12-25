part of 'timeline.dart';

String isoDay(DateTime day) => day.toIso8601String().substring(0, 10);

Future<String?> calendar(BuildContext context, Journal api) {
  final today = DateTime.parse(api.table.today ?? isoDay(DateTime.now()));
  var month = DateTime(today.year, today.month);
  var request = api.stats('all');
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: StatefulBuilder(
        builder: (ctx, update) => FutureBuilder(
          future: request,
          builder: (ctx, snap) {
            if (snap.hasError) {
              return TextButton(
                onPressed: () => update(() => request = api.stats('all')),
                child: Text('${api.failure(snap.error!)} · 重试'),
              );
            }
            if (!snap.hasData) return const LinearProgressIndicator();
            final days = snap.data!['days'] as Json;
            final count = days.entries
                .where((e) => e.key.startsWith(isoDay(month).substring(0, 7)))
                .fold<int>(0, (n, e) => n + (e.value as int));
            final offset = month.weekday - 1;
            final last = DateTime(month.year, month.month + 1, 0);
            final s = RecipeStyle.of(ctx);
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
              children: [
                const PaperTitle('食记日历'),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      onPressed: () => update(
                        () => month = DateTime(month.year, month.month - 1),
                      ),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '${month.year}年 ${month.month}月',
                      style: s.heading(20),
                    ),
                    IconButton(
                      onPressed: last.isBefore(today)
                          ? () => update(
                              () =>
                                  month = DateTime(month.year, month.month + 1),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Table(
                  children: [
                    TableRow(
                      children: [
                        for (final d in '一二三四五六日'.split(''))
                          Center(child: Text(d)),
                      ],
                    ),
                    for (int start = 1 - offset; start <= last.day; start += 7)
                      TableRow(
                        children: [
                          for (int d = start; d < start + 7; d++)
                            if (d < 1 || d > last.day)
                              const SizedBox()
                            else
                              Builder(
                                builder: (ctx) {
                                  final date = DateTime(
                                    month.year,
                                    month.month,
                                    d,
                                  );
                                  final key = isoDay(date);
                                  return InkWell(
                                    onTap: date.isAfter(today)
                                        ? null
                                        : () => Navigator.pop(ctx, key),
                                    child: Container(
                                      height: 48,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: date == today ? s.accent : null,
                                        border: Border.all(
                                          color: s.rule.withValues(alpha: .14),
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            '$d',
                                            style: TextStyle(
                                              color: date.isAfter(today)
                                                  ? s.rule
                                                  : s.ink,
                                            ),
                                          ),
                                          if (days[key] != null)
                                            const Icon(
                                              Icons.circle,
                                              size: 5,
                                              color: Colors.deepOrange,
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                        ],
                      ),
                  ],
                ),
                Text('本月记录了 $count 顿饭', textAlign: TextAlign.center),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, isoDay(today)),
                      child: const Text('回到今天'),
                    ),
                    FilledButton(
                      onPressed: () =>
                          Navigator.pop(ctx, isoDay(month).substring(0, 7)),
                      child: const Text('查看整月'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

Future<void> openStats(
  BuildContext context,
  Journal api,
  ValueChanged<String> open,
) {
  String period = 'all';
  var request = api.stats(period);
  return page<void>(
    context,
    Scaffold(
      appBar: AppBar(title: const PaperTitle('餐桌足迹')),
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
                                const Brand(width:68),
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
                          if (keys.isNotEmpty) ...[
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
                            const PaperTitle('常做的菜'),
                            for (final (i, d) in ranking.indexed)
                              ListTile(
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
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.data!;
          return ListView.builder(
            padding: const EdgeInsets.all(18),
            itemCount: items.length + 1,
            itemBuilder: (ctx, i) {
              if (i == 0) {
                return PaperTitle('${widget.name} · 一起吃过 ${items.length} 次');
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
                      if (photos.isNotEmpty)
                        PhotoStrip(widget.api.recipes, photos, width: 160),
                      for (final e in dish['writing'] ?? [])
                        Text(
                          '${e["author"]} · ${e["stars"] == null ? "心得" : "★" * (e["stars"] as int)}  ${e["body"]}',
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
