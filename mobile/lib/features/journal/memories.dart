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
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(mine == null ? '写$title' : '编辑$title'),
            onPressed: () async {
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
      for (final row in notes)
        NotePaper(
          tint: topic == 'rating'
              ? null
              : Color.alphaBlend(
                  style.marker.withValues(alpha: .16),
                  style.paper,
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(row['author'], style: style.heading(18)),
              if (row['stars'] != null)
                Text(
                  '★' * (row['stars'] as int),
                  style: const TextStyle(
                    fontSize: 21,
                    color: Color(0xffcc770d),
                  ),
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
            child: Text(
              '${widget.meal.label} · ${widget.item?.name ?? widget.meal.names.join("、")}',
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
          TextField(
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
            if (photos.isNotEmpty)
              NotePaper(
                child: PhotoStrip(widget.api.recipes, photos, width: 230),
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
            for (final topic in ['rating', 'lesson'])
              writingSection(context, widget.api, data, topic, i, update),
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
          ],
        ),
      ),
    );
  }
}

Future<Meal?> photoForm(
  BuildContext context,
  Journal api, {
  Memory? data,
  MealItem? item,
  ValueChanged<Memory>? changed,
}) => page<Meal>(context, PhotoForm(api, data, item, changed));

class PhotoForm extends StatefulWidget {
  const PhotoForm(this.api, this.data, this.item, this.changed, {super.key});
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
  late DateTime day = upper;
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
    return PopScope(
      canPop: !busy,
      child: Scaffold(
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
                      final value = await showDatePicker(
                        context: context,
                        firstDate: DateTime(1),
                        lastDate: upper,
                        initialDate: day,
                      );
                      if (mounted && value != null) setState(() => day = value);
                    },
                    child: Text(isoDay(day)),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final e in mealKinds.entries)
                        ChoiceChip(
                          label: Text(e.value),
                          selected: kind == e.key,
                          onSelected: (_) => setState(() => kind = e.key),
                        ),
                    ],
                  ),
                  const PaperTitle('实际做了哪些菜？'),
                  for (final dish in dishes.values)
                    ListTile(
                      title: Text(dish.name),
                      trailing: IconButton(
                        onPressed: () => setState(() => dishes.remove(dish.id)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ),
                  TextButton(
                    onPressed: () async {
                      final dish = await chooseDish(
                        context,
                        widget.api,
                        exclude: dishes.keys.toSet(),
                      );
                      if (mounted && dish != null) {
                        setState(() => dishes[dish.id] = dish);
                      }
                    },
                    child: const Text('＋ 添加菜品'),
                  ),
                  const PaperRule(),
                  const Text('整餐合照（可选）'),
                ] else
                  Text(widget.item!.name),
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
                FilledButton(
                  onPressed:
                      busy ||
                          uploading ||
                          photos.any((p) => p.id == null) ||
                          (adding && dishes.isEmpty)
                      ? null
                      : save,
                  child: Text(adding ? '保存这顿饭' : '保存成品照'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
