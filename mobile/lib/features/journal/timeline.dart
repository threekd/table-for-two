import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../meals/meals.dart';
import '../recipes/recipes.dart';
import 'records.dart';
import 'editor.dart';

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
  final scroll = ScrollController();
  final anchor = GlobalKey();
  final cards = <JournalCard>[];
  String? start, end, cursor, error, focus;
  Dish? dish;
  bool loading = false, moreFailed = false;
  int seq = 0;
  bool get filtered => start != null || end != null || dish != null;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({
    bool more = false,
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
        );
        if (!mounted || version != seq) return;
        for (final item in page.items) {
          result[item.id] = item;
        }
        next = page.cursor;
        if (next != null && !seen.add(next)) throw StateError('重复分页');
      } while (next != null &&
          (changed != null
              ? !result.containsKey(changed.id)
              : !more && !reset && result.length < cards.length));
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

  Widget entry(JournalCard c) {
    final style = RecipeStyle.of(context);
    return Card(
      key: c.id == focus ? anchor : ValueKey(c.id),
      elevation: 0,
      color: style.accent.withValues(alpha: .24),
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        onTap: () => widget.open(c.id),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(c.name, style: style.heading(21))),
                  Text(
                    '${c.dishes.length} 道',
                    style: TextStyle(color: style.muted),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 8),
              if (c.cover != null)
                Align(
                  child: DishPicture(
                    cover: c.cover,
                    width: 210,
                    fetch: widget.api.recipes.thumbnail,
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final d in c.dishes)
                        DishPicture(
                          cover: d['cover']?['id'],
                          cutout: d['cutout']?['id'],
                          width: 74,
                          fetch: widget.api.recipes.thumbnail,
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                c.dishes.map((d) => d['name']).join(' · '),
                style: style.heading(17),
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
            if (loading) const LinearProgressIndicator(),
            if (error != null)
              TextButton(
                onPressed: () => load(more: moreFailed),
                child: Text('$error · 重试'),
              ),
            if (!loading && error == null && cards.isEmpty) ...[
              const SizedBox(height: 60),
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
              if (index == 0 || cards[index - 1].date != c.date)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(c.date, style: style.heading(19)),
                ),
              entry(c),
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
      final data = await widget.api.detail(widget.id);
      if (!mounted) return;
      if (record != null && record!.rev != data.rev) widget.changed(data);
      record = data;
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
        title: const Text('食记详情'),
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
                      cover: i.cover,
                      cutout: i.cutout,
                      width: 60,
                      fetch: api.recipes.thumbnail,
                    ),
                    title: Text(i.name),
                    subtitle: i.note == null ? null : Text(i.note!),
                    trailing: const Icon(Icons.menu_book_outlined),
                    onTap: () => widget.read(i),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
