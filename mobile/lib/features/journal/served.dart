part of 'timeline.dart';

class ServedTable extends StatefulWidget {
  const ServedTable({
    super.key,
    required this.api,
    required this.meal,
    required this.changed,
    required this.read,
    required this.open,
  });
  final Journal api;
  final Meal meal;
  final ValueChanged<Meal> changed;
  final ValueChanged<MealItem> read;
  final VoidCallback open;
  @override
  State<ServedTable> createState() => _ServedTableState();
}

class _ServedTableState extends State<ServedTable> {
  _ServedDishState? current;
  Ratings get ratings => widget.api.ratings;
  Journal get api => widget.api;
  Memory? get memory => ratings.data(widget.meal.id);
  @override
  void initState() {
    super.initState();
    _fetch();
  }

  void _fetch() {
    if (memory == null || memory!.meal.rev < widget.meal.rev) {
      unawaited(ratings.read(widget.meal.id));
    }
  }

  @override
  void didUpdateWidget(ServedTable old) {
    super.didUpdateWidget(old);
    if (old.meal.id != widget.meal.id || old.meal.rev != widget.meal.rev) {
      _fetch();
    }
  }

  Future<void> edit(Meal m, bool photos) async {
    if (!mounted) return;
    final result = await editRecord(context, api, m, photos: photos);
    if (!mounted) return;
    if (result != null) widget.changed(result);
    await ratings.read(m.id);
  }

  Future<void> more(Meal m) async {
    final result = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PaperTitle(m.name),
              ListTile(
                leading: Icon(
                  m.photos.isEmpty
                      ? Icons.photo_camera_outlined
                      : Icons.photo_library_outlined,
                ),
                title: Text(m.photos.isEmpty ? '补拍合照' : '管理合照'),
                trailing: m.photos.isEmpty
                    ? null
                    : Text('${m.photos.length} 张'),
                onTap: () => Navigator.pop(ctx, 1),
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('更正这顿饭'),
                onTap: () => Navigator.pop(ctx, 2),
              ),
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: const Text('查看完整食记'),
                onTap: () => Navigator.pop(ctx, 3),
              ),
              const PaperRule(),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result == 3) {
      widget.open();
      return;
    }
    await edit(m, result == 1);
  }

  Future<void> diary(Memory d) async {
    final mine = d.notes('diary').where((n) => n['mine'] == true).firstOrNull;
    final result = await page<Memory>(
      context,
      Scaffold(
        appBar: AppBar(title: PaperTitle(mine == null ? '写日记' : '编辑日记')),
        body: SafeArea(child: WritingEditor(api, d.meal, null, 'diary', mine)),
      ),
    );
    if (result != null && mounted) ratings.accept(result, written: true);
  }

  Future<void> detail(Memory d, MealItem item) async {
    await page<void>(
      context,
      DishMemory(api, d, item, widget.read, widget.changed),
    );
    if (mounted) await ratings.read(d.meal.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ratings,
    builder: (ctx, _) {
      final d = memory;
      final m = d != null && d.meal.rev >= widget.meal.rev
          ? d.meal
          : widget.meal;
      final style = RecipeStyle.of(context);
      final ready = d != null && d.meal.rev >= widget.meal.rev;
      final actual = m.items.where((i) => !i.skipped);
      final simple = actual.where((i) => i.simple).toList();
      return NotePaper(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Swash(
                      color: style.accent,
                      underline: m.name.length > 7,
                      child: Text(m.name, style: style.heading(22)),
                    ),
                  ),
                ),
                const Swash(color: Color(0x33649b44), child: Text('已完成 ✓')),
                Text(
                  simple.isEmpty ? '${m.count} 道菜' : '${m.count} 项',
                  style: style.heading(17),
                ),
                IconButton(
                  tooltip: '餐次操作',
                  onPressed: () => more(m),
                  icon: const PenIcon('more', Icons.more_horiz),
                ),
              ],
            ),
            if (m.note != null) _Excerpt('✎ ${m.note}', muted: true),
            if (m.photos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Album(
                    api.recipes,
                    m.photos,
                    ratio: 1.85,
                    manage: () => edit(m, true),
                  ),
                ),
              ),
            if (ratings.failures.contains(m.id))
              TextButton(
                onPressed: () => ratings.read(m.id),
                child: const Text('未能刷新评价 · 重试'),
              ),
            const PaperRule(),
            for (final item in actual.where((i) => !i.simple)) ...[
              _ServedDish(
                key: ValueKey(item.id),
                api: api,
                item: item,
                data: ready ? d : null,
                open: ready ? () => detail(d, item) : null,
              ),
              const PaperRule(),
            ],
            if (simple.isNotEmpty) ...[
              _SimpleItems(
                api: api,
                data: ready ? d : null,
                items: simple,
                mixed: simple.length < actual.length,
                onOpen: ready ? (item) => detail(d, item) : null,
              ),
              const PaperRule(),
            ],
            Wrap(
              alignment: WrapAlignment.spaceAround,
              children: [
                TextButton.icon(
                  onPressed: ready ? () => diary(d) : null,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(
                    d?.notes('diary').any((e) => e['mine'] == true) == true
                        ? '编辑日记'
                        : '写日记',
                  ),
                ),
                TextButton(onPressed: widget.open, child: const Text('食记详情 ›')),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _ServedDish extends StatefulWidget {
  const _ServedDish({
    super.key,
    required this.api,
    required this.item,
    required this.data,
    required this.open,
  });
  final Journal api;
  final MealItem item;
  final Memory? data;
  final VoidCallback? open;
  @override
  State<_ServedDish> createState() => _ServedDishState();
}

class _ServedDishState extends State<_ServedDish> with WidgetsBindingObserver {
  Journal get api => widget.api;
  MealItem get item => widget.item;
  final controller = TextEditingController();
  final focus = FocusNode();
  final editorKey = GlobalKey();
  bool editing = false;
  Score? initial;
  int stars = 0;
  bool get dirty =>
      controller.text != (initial?.body ?? '') ||
      stars != (initial?.stars ?? 0);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Timer? keyboardSettled;
  // Scaffold consumes the view insets. Wait for the resized viewport instead.
  @override
  void didChangeMetrics() {
    if (!editing) return;
    keyboardSettled?.cancel();
    keyboardSettled = Timer(const Duration(milliseconds: 120), reveal);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keyboardSettled?.cancel();
    controller.dispose();
    focus.dispose();
    super.dispose();
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = editorKey.currentContext;
      if (mounted && focus.hasFocus && c != null) {
        Scrollable.ensureVisible(
          c,
          alignment: 0.55,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
  }

  void close() {
    focus.unfocus();
    setState(() => editing = false);
  }

  Future<bool> confirm(bool clear) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: PaperTitle(clear ? '清除这道菜的评价？' : '评价还没有保存'),
          content: Text(clear ? '将清除自己的星级和文字，对方的评价会保留。' : '放弃本次修改？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(clear ? '取消' : '继续编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(clear ? '清除' : '放弃修改'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> cancel() async {
    if ((!dirty || await confirm(false)) && mounted) close();
  }

  Future<void> submit(Memory d, {bool clear = false}) async {
    final before = initial;
    if (clear &&
        ((before?.body.isNotEmpty ?? false) ||
            controller.text.trim().isNotEmpty) &&
        !await confirm(true)) {
      return;
    }
    if (!mounted) return;
    final ratings = api.ratings;
    final meal = d.meal.id, id = item.id;
    if (clear || dirty) {
      ratings.select(
        meal,
        id,
        before,
        clear ? null : (stars: stars, body: controller.text.trim()),
        immediate: true,
      );
    }
    close();
    if (clear && before != null && before.body.isEmpty) {
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            content: Text('已清除「${item.name}」的评分'),
            action: SnackBarAction(
              label: '撤销',
              onPressed: () {
                if (ratings.closed) return;
                final latest = ratings.data(meal);
                if (latest != null && ratings.score(latest, id) == null) {
                  ratings.select(meal, id, null, before, immediate: true);
                }
              },
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final open = widget.open;
    final style = RecipeStyle.of(context);
    final ratings = api.ratings;
    final mine = d == null ? null : ratings.score(d, item.id);
    final e = d == null ? null : ratings.pending(d.meal.id, item.id);
    final photo = d?.photos(item.id).firstOrNull;
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    final width = large || MediaQuery.sizeOf(context).width < 360 ? 65.0 : 80.0;
    final picture = InkWell(
      onTap: open,
      child: photo == null
          ? DishPicture(
              name: item.name,
              cover: item.cover,
              cutout: item.cutout,
              width: width,
              fetch: api.recipes.thumbnail,
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox.square(
                dimension: width,
                child: Snapshot(api.recipes, photo),
              ),
            ),
    );
    final other = d
        ?.notes('rating', item.id)
        .where((v) => v['mine'] == false)
        .firstOrNull;
    void edit() async {
      final table = context.findAncestorStateOfType<_ServedTableState>()!;
      final previous = table.current;
      if (previous != null && previous.mounted && previous.editing) {
        await previous.cancel();
        if (!context.mounted || previous.editing) return;
      }
      table.current = this;
      if (e != null && e.conflict) {
        _resolve(context, ratings, e);
        return;
      }
      initial = mine;
      stars = mine?.stars ?? 0;
      controller.text = mine?.body ?? '';
      setState(() => editing = true);
      focus.requestFocus();
      reveal();
    }

    Widget avatar(Json? r) => Semantics(
      label: r?['author'] ?? '我',
      child: AccountPortrait(
        api: api.recipes.api,
        session: api.recipes.session,
        id: r == null
            ? (api.recipes.session.profile['member']?['avatar_id'])
            : r['avatar_id'],
        portrait: r == null
            ? null
            : {
                'id': r['author_id'] ?? '2',
                'avatar_preset': r['avatar_preset'],
              },
        radius: 10,
      ),
    );
    Widget scores() => LayoutBuilder(
      builder: (ctx, box) {
        if (d == null) {
          return const SizedBox(height: 44, child: Center(child: DelayedBar()));
        }
        final pair = other != null;
        final side = pair && box.maxWidth >= 210 && !large && !editing;
        final own = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pair) avatar(null),
            Flexible(
              child: _stars(
                editing ? stars : mine?.stars ?? 0,
                size: side ? 18 : 24,
                name: item.name,
                tap: (n) {
                  if (editing) {
                    setState(() => stars = n);
                    return;
                  }
                  if (e != null && e.conflict) {
                    _resolve(context, ratings, e);
                    return;
                  }
                  ratings.select(d.meal.id, item.id, mine, (
                    stars: n,
                    body: mine?.body ?? '',
                  ));
                },
              ),
            ),
          ],
        );
        if (other == null) return own;
        final theirs = Semantics(
          label: "${other['author']} ${other['stars']} 星",
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              avatar(other),
              const SizedBox(width: 4),
              _stars(other['stars'], size: side ? 13 : 17),
            ],
          ),
        );
        if (side) {
          return Row(
            children: [
              Expanded(child: own),
              const SizedBox(width: 5),
              theirs,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [own, theirs],
        );
      },
    );
    final length = controller.text.characters.length;
    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (done, _) {
        if (!done && editing && ModalRoute.of(context)?.isCurrent == true) {
          cancel();
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                picture,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: open,
                        child: Text(item.name, style: style.heading(21)),
                      ),
                      if (item.note != null)
                        _Excerpt(item.note!, muted: true, lines: 1),
                      scores(),
                    ],
                  ),
                ),
              ],
            ),
            if (editing)
              Padding(
                key: editorKey,
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  children: [
                    TextField(
                      controller: controller,
                      focusNode: focus,
                      maxLength: 2000,
                      minLines: 3,
                      maxLines: 5,
                      scrollPadding: const EdgeInsets.only(bottom: 90),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: '写下感受（可选）',
                        counterText: length >= 1800 ? '$length / 2000' : '',
                        filled: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (stars == 0) const Text('请先点亮星星'),
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        if (initial != null)
                          IconButton(
                            tooltip: '清除我的评价',
                            onPressed: d == null
                                ? null
                                : () => submit(d, clear: true),
                            icon: const PenIcon(
                              'trash',
                              Icons.delete_outline,
                              size: 19,
                            ),
                          ),
                        TextButton(onPressed: cancel, child: const Text('取消')),
                        FilledButton(
                          onPressed: d == null || stars == 0
                              ? null
                              : () => submit(d),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else if (d != null)
              Semantics(
                label: '编辑${item.name}评价',
                child: InkWell(
                  onTap: edit,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Row(
                      children: [
                        if (mine == null || mine.body.isEmpty) ...[
                          const PenIcon('edit', Icons.edit_outlined, size: 16),
                          const SizedBox(width: 6),
                          Text('评价', style: TextStyle(color: style.muted)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Divider(
                              color: style.muted.withValues(alpha: .3),
                            ),
                          ),
                        ] else ...[
                          if (other != null) ...[
                            avatar(null),
                            const SizedBox(width: 7),
                          ],
                          Expanded(child: _Excerpt(mine.body, edit: edit)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            if (other != null && other['body'] != '')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    avatar(other),
                    const SizedBox(width: 7),
                    Expanded(child: _Excerpt(other['body'], muted: true)),
                  ],
                ),
              ),
            if (e != null && e.message != null)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    e.message!,
                    style: TextStyle(
                      color: e.message == '未能保存'
                          ? const Color(0xffa54136)
                          : style.muted,
                      fontSize: 13,
                    ),
                  ),
                  if (e.conflict)
                    TextButton(
                      onPressed: () => _resolve(context, ratings, e),
                      child: const Text('选择版本'),
                    )
                  else if (e.message == '未确认保存结果')
                    TextButton(
                      onPressed: () => ratings.reconcile(e),
                      child: const Text('核对'),
                    )
                  else if (e.message == '未能保存') ...[
                    TextButton(
                      onPressed: () {
                        e.message = '重新保存中…';
                        ratings.signal();
                        ratings.send(e);
                      },
                      child: const Text('重试'),
                    ),
                    TextButton(
                      onPressed: () => ratings.finish(e),
                      child: const Text('恢复原评价'),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Excerpt extends StatefulWidget {
  const _Excerpt(this.text, {this.edit, this.muted = false, this.lines = 2});
  final String text;
  final VoidCallback? edit;
  final bool muted;
  final int lines;
  @override
  State<_Excerpt> createState() => _ExcerptState();
}

class _ExcerptState extends State<_Excerpt> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, box) {
      final style = DefaultTextStyle.of(ctx).style.copyWith(
        fontSize: widget.muted ? 14 : 15,
        height: 1.55,
        color: widget.muted
            ? RecipeStyle.of(ctx).muted
            : RecipeStyle.of(ctx).ink,
      );
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        textDirection: Directionality.of(ctx),
        textScaler: MediaQuery.textScalerOf(ctx),
        maxLines: widget.lines,
      )..layout(maxWidth: box.maxWidth);
      final overflow = painter.didExceedMaxLines;
      painter.dispose();
      void toggle() => setState(() => expanded = !expanded);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: widget.edit ?? (overflow ? toggle : null),
            child: Text(
              widget.text,
              style: style,
              maxLines: expanded ? null : widget.lines,
              overflow: expanded ? null : TextOverflow.ellipsis,
            ),
          ),
          if (overflow)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: toggle,
                child: Text(expanded ? '收起' : '展开'),
              ),
            ),
        ],
      );
    },
  );
}
