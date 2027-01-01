part of 'timeline.dart';

Future<T?> page<T>(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  return Navigator.push<T>(
    context,
    MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: child),
    ),
  );
}

const topics = {'diary': '日记', 'rating': '评价', 'lesson': '烹饪心得'};

Widget writingSection(
  BuildContext context,
  Journal api,
  Memory data,
  String topic,
  MealItem? item,
  ValueChanged<Memory> changed,
) {
  final notes = data.notes(topic, item?.id);
  final mine = notes.where((row) => row['mine'] == true).firstOrNull;
  final title = topics[topic]!;
  final style = RecipeStyle.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(switch (topic) {
            'diary' => '我们的日记',
            'rating' => '味道怎么样？',
            _ => title,
          }, style: style.heading(20)),
          if (topic != 'lesson' || item?.simple != true || mine != null)
            TextButton.icon(
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(mine == null ? '写$title' : '编辑$title'),
              onPressed: () async {
                if (topic == 'rating' && item != null && api.ratings.enabled) {
                  final fresh = await _editScore(context, api, data, item);
                  if (context.mounted && fresh != null) changed(fresh);
                  return;
                }
                final editor = WritingEditor(api, data.meal, item, topic, mine);
                final fresh = topic == 'diary'
                    ? await page<Memory>(
                        context,
                        Scaffold(
                          appBar: AppBar(title: const PaperTitle('写日记')),
                          body: SafeArea(child: editor),
                        ),
                      )
                    : await showModalBottomSheet<Memory>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (ctx) => SafeArea(
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
                            ),
                            child: editor,
                          ),
                        ),
                      );
                if (context.mounted && fresh != null) changed(fresh);
              },
            ),
        ],
      ),
      if (topic == 'rating')
        _Ratings(api, notes.toList(), full: true)
      else
        for (final row in notes)
          NotePaper(
            tint: Color.alphaBlend(
              (row['mine'] == true ? style.marker : style.accent).withValues(
                alpha: .24,
              ),
              style.paper,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      child: Text(
                        row['author'].toString().characters.firstOrNull ?? '我',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(row['author'], style: style.heading(18)),
                    ),
                  ],
                ),
                if (row['body'] != '')
                  SelectableText(
                    row['body'],
                    style: const TextStyle(height: 1.7),
                  ),
              ],
            ),
          ),
    ],
  );
}

class _Ratings extends StatelessWidget {
  const _Ratings(this.api, this.rows, {this.full = false});
  final Journal api;
  final List<Json> rows;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final compact =
        !full &&
        rows.length == 2 &&
        rows.every((row) => (row['body'] as String).trim().isEmpty);

    Widget review(Json row, {bool inline = false}) {
      final stars = row['stars'] as int;
      final String author = row['author'];
      final String body = row['body'];
      final score = Text(
        '★' * stars + '☆' * (5 - stars),
        semanticsLabel: inline ? '$author，$stars 星' : '$stars 星',
        style: TextStyle(
          fontSize: full ? 17 : 14,
          color: style.painted ? const Color(0xffb97725) : style.ink,
        ),
      );
      final avatar = AccountPortrait(
        api: api.recipes.api,
        session: api.recipes.session,
        id: row['avatar_id'],
        radius: full ? 15 : 12,
        portrait: {
          'id': row['author_id'] ?? (row['mine'] == true ? '1' : '2'),
          'avatar_preset': row['avatar_preset'],
        },
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: inline
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            avatar,
            const SizedBox(width: 7),
            Expanded(
              child: inline
                  ? score
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 9,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              author,
                              style: TextStyle(
                                fontSize: full ? 15 : 13,
                                color: style.muted,
                              ),
                            ),
                            score,
                          ],
                        ),
                        if (body.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: full
                                ? SelectableText(
                                    body,
                                    style: const TextStyle(height: 1.55),
                                  )
                                : Text(
                                    body,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      height: 1.45,
                                    ),
                                  ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final pair =
            compact &&
            constraints.maxWidth >=
                2 * (40 + MediaQuery.textScalerOf(context).scale(14) * 5);
        return pair
            ? Row(
                children: [
                  for (final row in rows)
                    Expanded(child: review(row, inline: true)),
                ],
              )
            : Column(children: [for (final row in rows) review(row)]);
      },
    );
  }
}

class WritingEditor extends StatefulWidget {
  const WritingEditor(
    this.api,
    this.meal,
    this.item,
    this.topic,
    this.mine, {
    super.key,
  });
  final Journal api;
  final Meal meal;
  final MealItem? item;
  final String topic;
  final Json? mine;
  @override
  State<WritingEditor> createState() => _WritingEditorState();
}

class _WritingEditorState extends State<WritingEditor> {
  late final body = TextEditingController(text: widget.mine?['body']);
  late int stars = widget.mine?['stars'] ?? 0;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final fresh = await widget.api.saveMemory(widget.meal, 'writing', {
        'topic': widget.topic,
        'body': body.text,
        'item_id': ?widget.item?.id,
        if (stars > 0) 'stars': stars,
      });
      if (mounted) Navigator.pop(context, fresh);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = widget.api.failure(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rating = widget.topic == 'rating';
    final diary = widget.topic == 'diary';
    final dirty =
        body.text != (widget.mine?['body'] ?? '') ||
        stars != (widget.mine?['stars'] ?? 0);
    return PopScope(
      canPop: !dirty && !busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || busy) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('放弃未保存的文字和修改？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('继续编辑'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('放弃'),
              ),
            ],
          ),
        );
        if (mounted && discard == true) Navigator.pop(this.context);
      },
      child: ListView(
        shrinkWrap: !diary,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
        children: [
          if (!diary) PaperTitle(rating ? '味道怎么样？' : '烹饪心得'),
          NotePaper(
            child: Row(
              children: [
                if (widget.item != null)
                  DishPicture(
                    name: widget.item!.name,
                    cover: widget.item!.cover,
                    fetch: widget.api.recipes.thumbnail,
                    width: 54,
                  )
                else
                  const Icon(Icons.auto_stories_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${widget.meal.label} · ${widget.item?.name ?? widget.meal.names.join("、")}',
                  ),
                ),
              ],
            ),
          ),
          if (rating)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '$i 星',
                      icon: Icon(
                        i <= stars ? Icons.star : Icons.star_border,
                        color: const Color(0xffdf931b),
                        size: 38,
                      ),
                      onPressed: busy ? null : () => setState(() => stars = i),
                    ),
                ],
              ),
            ),
          if (rating && stars > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                const ['', '不太合口味', '还有进步空间', '还不错', '好吃', '下次还想吃'][stars],
                textAlign: TextAlign.center,
                style: RecipeStyle.of(context).heading(18),
              ),
            ),
          if (widget.topic == 'lesson')
            _PreviousLesson(widget.api, widget.meal, widget.item!),
          TextField(
            style: diary
                ? RecipeStyle.of(context).heading(18).copyWith(height: 1.75)
                : null,
            controller: body,
            enabled: !busy,
            maxLength: 2000,
            minLines: diary ? 10 : 3,
            maxLines: null,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: rating
                  ? '写下感受（可选）'
                  : diary
                  ? '这顿饭，有什么想记下的？'
                  : '这次的火候、用量，下次想怎么做？',
              filled: true,
              fillColor: diary ? const Color(0xfffff8e8) : Colors.white,
            ),
          ),
          if (error != null) SelectableText(error!),
          FilledButton(
            onPressed: busy || !dirty || (rating && stars == 0) ? null : save,
            child: Text(
              !rating && body.text.trim().isEmpty && widget.mine != null
                  ? '清除我的${topics[widget.topic]}'
                  : '保存${topics[widget.topic]}',
            ),
          ),
        ],
      ),
    );
  }
}

class DishMemory extends StatefulWidget {
  const DishMemory(
    this.api,
    this.data,
    this.item,
    this.read,
    this.changed, {
    super.key,
  });
  final Journal api;
  final Memory data;
  final MealItem item;
  final ValueChanged<MealItem> read;
  final ValueChanged<Meal> changed;
  @override
  State<DishMemory> createState() => _DishMemoryState();
}

class _DishMemoryState extends State<DishMemory> {
  late Memory data = widget.data;
  void update(Memory value) {
    setState(() => data = value);
    widget.changed(value.meal);
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final photos = data.photos(i.id);
    return Scaffold(
      appBar: AppBar(
        title: PaperTitle(i.name),
        actions: [
          if (!i.simple)
            TextButton(
              onPressed: () => widget.read(i),
              child: const Text('查看菜谱'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(data.meal.label),
            const PaperRule(),
            TextButton(
              onPressed: () async {
                await page<void>(
                  context,
                  History(widget.api, i.dishId, i.name, (id) {
                    Navigator.pop(context);
                    if (id == data.meal.id) return;
                    page<void>(
                      context,
                      JournalDetail(
                        widget.api,
                        id,
                        widget.changed,
                        widget.read,
                      ),
                    );
                  }),
                );
              },
              child: const Text('查看历次制作记录  ›'),
            ),
            if (photos.isNotEmpty)
              NotePaper(
                tint: Colors.white,
                child: Album(widget.api.recipes, photos),
              ),
            TextButton.icon(
              onPressed: () async {
                Memory? fresh;
                await photoForm(
                  context,
                  widget.api,
                  data: data,
                  item: i,
                  changed: (v) => fresh = v,
                );
                if (mounted && fresh != null) update(fresh!);
              },
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(photos.isEmpty ? '添加成品照' : '管理成品照'),
            ),
            if (i.note != null) Text('本次备注 · ${i.note}'),
            for (final topic in [
              if (!i.simple) 'rating',
              if (!i.simple || data.notes('lesson', i.id).isNotEmpty) 'lesson',
            ])
              writingSection(context, widget.api, data, topic, i, update),
          ],
        ),
      ),
    );
  }
}

Future<Meal?> photoForm(
  BuildContext context,
  Journal api, {
  DateTime? initial,
  Memory? data,
  MealItem? item,
  ValueChanged<Memory>? changed,
}) =>
    page<Meal>(context, PhotoForm(api, data, item, changed, initial: initial));

class PhotoForm extends StatefulWidget {
  const PhotoForm(
    this.api,
    this.data,
    this.item,
    this.changed, {
    super.key,
    this.initial,
  });
  final DateTime? initial;
  final Journal api;
  final Memory? data;
  final MealItem? item;
  final ValueChanged<Memory>? changed;
  @override
  State<PhotoForm> createState() => _PhotoFormState();
}

class _PhotoFormState extends State<PhotoForm> {
  late final upper = DateTime.parse(
    widget.api.table.today ?? DateTime.now().toIso8601String(),
  );
  late DateTime day = widget.initial ?? upper;
  final key = const Uuid().v4();
  String kind = 'dinner';
  final dishes = <String, Dish>{};
  late final photos = [
    for (final id in widget.data?.photos(widget.item!.id) ?? <String>[])
      PendingPhoto.saved(id),
  ];
  bool busy = false, uploading = false;
  String? error;
  Future<void> save() async {
    setState(() => busy = true);
    try {
      final ids = photos.map((p) => p.id!).toList();
      final data = widget.data;
      if (data == null) {
        final meal = await widget.api.backfill({
          'key': key,
          'kind': kind,
          'meal_date': isoDay(day),
          'actual_items': [
            for (final id in dishes.keys) {'dish_id': id},
          ],
          'photo_ids': ids,
        });
        if (mounted) Navigator.pop(context, meal);
      } else {
        final fresh = await widget.api.saveMemory(
          data.meal,
          'items/${widget.item!.id}/photos',
          {'photo_ids': ids},
        );
        if (!mounted) return;
        widget.changed!(fresh);
        Navigator.pop(context, fresh.meal);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = widget.api.failure(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final adding = widget.data == null;
    final changed = adding
        ? dishes.isNotEmpty ||
              photos.isNotEmpty ||
              day != (widget.initial ?? upper) ||
              kind != 'dinner'
        : photos.map((p) => p.id).join(',') !=
                  widget.data!.photos(widget.item!.id).join(',') ||
              photos.any((p) => p.id == null);
    return PopScope(
      canPop: !busy && !uploading && !changed,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || busy || uploading) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('放弃本次编辑？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('继续编辑'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('放弃修改'),
              ),
            ],
          ),
        );
        if (discard == true && mounted) Navigator.pop(this.context);
      },
      child: Scaffold(
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed:
                  busy ||
                      uploading ||
                      !changed ||
                      photos.any((p) => p.id == null) ||
                      (adding && dishes.isEmpty)
                  ? null
                  : save,
              child: Text(adding ? '保存这顿饭' : '保存成品照'),
            ),
          ),
        ),
        appBar: AppBar(title: PaperTitle(adding ? '补记一顿饭' : '管理成品照')),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (adding) ...[
                  OutlinedButton(
                    onPressed: () async {
                      final value = await pickMealDate(context, upper, day);
                      if (mounted && value != null) setState(() => day = value);
                    },
                    child: Text(isoDay(day)),
                  ),
                  KindPicker(kind, (v) => setState(() => kind = v)),
                  const PaperTitle('实际做了哪些菜？'),
                  for (final dish in dishes.values)
                    ListTile(
                      leading: DishPicture(
                        name: dish.name,
                        width: 48,
                        fetch: widget.api.recipes.thumbnail,
                      ),
                      title: Text(dish.name),
                      trailing: IconButton(
                        onPressed: () => setState(() => dishes.remove(dish.id)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ),
                  TextButton(
                    onPressed: () async {
                      final chosen = await chooseDishes(
                        context,
                        widget.api,
                        dishes.keys.toSet(),
                      );
                      if (mounted && chosen != null) {
                        setState(
                          () => dishes.addEntries(
                            chosen.map((d) => MapEntry(d.id, d)),
                          ),
                        );
                      }
                    },
                    child: const Text('＋ 添加菜品'),
                  ),
                  const PaperRule(),
                  const Text('整餐合照（可选）'),
                ] else
                  PaperTitle(widget.item!.name),
                const Text('第一张用作封面'),
                PhotoPicker(
                  table: widget.api.table,
                  singleDish: !adding,
                  photos: photos,
                  busy: (v) => setState(() => uploading = v),
                  changed: () => setState(() {}),
                  savedPreview: (id) =>
                      PhotoStrip(widget.api.recipes, [id], width: 70),
                ),
                if (error != null) Text(error!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviousLesson extends StatefulWidget {
  const _PreviousLesson(this.api, this.meal, this.item);
  final Journal api;
  final Meal meal;
  final MealItem item;
  @override
  State<_PreviousLesson> createState() => _PreviousLessonState();
}

class _PreviousLessonState extends State<_PreviousLesson> {
  Future<String>? future;
  Future<String> load() async {
    String? cursor;
    do {
      final data = await widget.api.page(
        dish: widget.item.dishId,
        end: widget.meal.date,
        cursor: cursor,
      );
      for (final c in data.items) {
        if (c.id == widget.meal.id ||
            c.date == widget.meal.date &&
                int.tryParse(c.id) != null &&
                int.parse(c.id) >= (int.tryParse(widget.meal.id) ?? 0)) {
          continue;
        }
        for (final d in c.dishes.where(
          (d) => d['dish_id'] == widget.item.dishId,
        )) {
          for (final note in d['writing'] ?? []) {
            if (note['topic'] == 'lesson') {
              return '${c.date} · ${note["author"]}\n${note["body"]}';
            }
          }
        }
      }
      cursor = data.cursor;
    } while (mounted && cursor != null);
    return '还没有更早的心得';
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('上次制作心得'),
    onExpansionChanged: (open) {
      if (open) setState(() => future = load());
    },
    children: [
      FutureBuilder(
        future: future,
        builder: (_, s) => Text(s.hasError ? '暂时无法读取，请重新展开' : s.data ?? '读取中…'),
      ),
    ],
  );
}
