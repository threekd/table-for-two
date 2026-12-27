part of 'timeline.dart';

const _descriptions = ['', '不太合口味', '还有进步空间', '还不错', '好吃', '下次还想吃'];

Widget _stars(
  int value, {
  ValueChanged<int>? tap,
  double size = 24,

  String name = '',
}) {
  final active = tap != null;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (int n = 1; n <= 5; n++)
        if (active)
          Flexible(
            child: IconButton(
              tooltip: '$name$n 星',
              constraints: BoxConstraints(
                maxWidth: size > 30
                    ? 56
                    : size < 20
                    ? 25
                    : 36,
                minHeight: 48,
              ),
              padding: EdgeInsets.zero,
              onPressed: () {
                if (value != n) {
                  HapticFeedback.selectionClick();
                  tap(n);
                }
              },
              icon: TweenAnimationBuilder<double>(
                key: ValueKey((n, value)),
                tween: Tween(begin: value == n ? 1.12 : 1, end: 1),
                duration: const Duration(milliseconds: 150),
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: _star(n <= value, size),
              ),
            ),
          )
        else
          _star(n <= value, size),
    ],
  );
}

Widget _star(bool on, double size) => Icon(
  on ? Icons.star_rounded : Icons.star_border_rounded,
  size: size,
  color: on ? const Color(0xffe8a633) : const Color(0xff927d70),
);

Future<void> _resolve(
  BuildContext context,
  Ratings ratings,
  RatingEdit e,
) async {
  final m = ratings.data(e.meal);
  if (m == null) return;
  final remote = mineFor(m, e.item);
  bool? choice;
  final style = RecipeStyle.of(context);
  final selected = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PaperTitle('这条评价有新修改'),
              Text(
                '${m.meal.label} · ${m.meal.items.where((i) => i.id == e.item).firstOrNull?.name ?? ""}',
              ),
              for (final local in [false, true])
                Builder(
                  builder: (_) {
                    final v = local ? e.after : remote;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: choice == local,
                      selectedTileColor: style.marker.withValues(alpha: .18),
                      leading: Icon(
                        choice == local
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                      ),
                      title: Wrap(
                        spacing: 10,
                        children: [
                          Text(local ? '这台设备' : '另一台设备'),
                          if (v != null) _stars(v.stars, size: 17),
                        ],
                      ),
                      subtitle: Text(v?.body ?? '清除评价'),
                      onTap: () => update(() => choice = local),
                    );
                  },
                ),
              FilledButton(
                onPressed: choice == null
                    ? null
                    : () => Navigator.pop(ctx, choice),
                child: Text(
                  choice == null
                      ? '确认选择'
                      : choice!
                      ? '保留本机修改'
                      : '使用最新评价',
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('稍后处理'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (selected != null && !ratings.closed) {
    await ratings.resolve(e, remote, selected);
  }
}

Future<Memory?> _editScore(
  BuildContext context,
  Journal api,
  Memory data,
  MealItem item, {
  bool focus = false,
}) async {
  final ratings = api.ratings;
  final meal = data.meal.id;
  final before = ratings.score(data, item.id);
  final result = await showModalBottomSheet<Memory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _ScoreEditor(api, data, item, focus),
  );
  if (context.mounted &&
      before != null &&
      before.body.isEmpty &&
      result != null &&
      mineFor(result, item.id) == null) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('已清除「${item.name}」的评分'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!ratings.closed && ratings.pending(meal, item.id) == null) {
                ratings.select(meal, item.id, null, before, immediate: true);
              }
            },
          ),
        ),
      );
  }
  return result;
}

class _ScoreEditor extends StatefulWidget {
  const _ScoreEditor(this.api, this.data, this.item, this.focus);
  final Journal api;
  final Memory data;
  final MealItem item;
  final bool focus;
  @override
  State<_ScoreEditor> createState() => _ScoreEditorState();
}

class _ScoreEditorState extends State<_ScoreEditor> {
  Ratings get ratings => widget.api.ratings;
  MealItem get item => widget.item;
  Meal get meal => widget.data.meal;
  late final old = ratings.score(widget.data, item.id);
  late final body = TextEditingController(text: old?.body);
  late int stars = old?.stars ?? 0;
  bool busy = false;
  String? error;
  bool get dirty =>
      stars != (old?.stars ?? 0) || body.text != (old?.body ?? '');
  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<bool> confirm(bool clear) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: PaperTitle(clear ? '清除这道菜的评价？' : '评价还没有保存'),
          content: Text(clear ? '将同时清除你的星级和文字，不会影响对方的评价。' : '放弃后，将不会保留本次修改。'),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, !clear),
              child: Text(clear ? '取消' : '放弃修改'),
            ),
            FilledButton(
              style: clear
                  ? FilledButton.styleFrom(
                      backgroundColor: const Color(0xffa54136),
                    )
                  : null,
              onPressed: () => Navigator.pop(ctx, clear),
              child: Text(clear ? '清除' : '继续编辑'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> save({bool clear = false}) async {
    if (busy) return;
    if (clear &&
        ((old?.body.isNotEmpty ?? false) || body.text.trim().isNotEmpty) &&
        !await confirm(true)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    final e = ratings.select(
      meal.id,
      item.id,
      old,
      clear ? null : (stars: stars, body: body.text.trim()),
    );
    await ratings.send(e);
    if (!mounted) return;
    if (e.conflict) await _resolve(context, ratings, e);
    if (!mounted) return;
    final saved = ratings.data(meal.id);
    if (ratings.pending(meal.id, item.id) == null && saved != null) {
      Navigator.pop(context, saved);
    } else {
      setState(() {
        busy = false;
        error = e.message ?? '未能保存，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final photo = widget.data.photos(item.id).firstOrNull;
    final count = body.text.characters.length;
    return PopScope(
      canPop: !busy && !dirty,
      onPopInvokedWithResult: (done, _) async {
        if (!done && !busy && await confirm(false) && mounted) {
          Navigator.pop(this.context);
        }
      },
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, kb + 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    const PaperTitle('味道怎么样？'),
                    Row(
                      children: [
                        DishPicture(
                          name: item.name,
                          cover: photo ?? item.cover,
                          cutout: photo == null ? item.cutout : null,
                          width: 56,
                          fetch: widget.api.recipes.thumbnail,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.name, style: style.heading(19)),
                              Text(
                                meal.label,
                                style: TextStyle(
                                  color: style.muted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Center(
                      child: _stars(
                        stars,
                        size: 36,
                        tap: (n) {
                          if (!busy) setState(() => stars = n);
                        },
                      ),
                    ),
                    Text(
                      _descriptions[stars],
                      textAlign: TextAlign.center,
                      style: style.heading(17),
                    ),
                    TextField(
                      controller: body,
                      autofocus: widget.focus,
                      enabled: !busy,
                      minLines: 3,
                      maxLines: 6,
                      maxLength: 2000,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: '写下感受（可选）',
                        counterText: count >= 1800 ? '$count / 2000' : '',
                        helperText: count == 2000 ? '已达字数上限' : null,
                        filled: true,
                      ),
                    ),
                    if (error != null) Text(error!),
                  ],
                ),
              ),
              FilledButton(
                onPressed: !dirty || busy || stars == 0 ? null : () => save(),
                child: Text(busy ? '保存中…' : '保存评价'),
              ),
              if (old != null && kb == 0)
                TextButton(
                  onPressed: busy ? null : () => save(clear: true),
                  child: const Text('清除我的评价'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
