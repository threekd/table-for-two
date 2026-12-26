part of 'timeline.dart';

const _flags = {'photos': '有照片', 'diary': '有日记', 'lesson': '有心得'};
String _ym(DateTime d) => isoDay(d).substring(0, 7);
String _short(String date) {
  final d = DateTime.parse(date);
  return '${d.month}月${d.day}日';
}

class _Query {
  String q = '', period = '全部';
  String? from, to;
  final dishes = <String, String>{};
  final kinds = <String>{}, content = <String>{};
  _Query copy() => _Query()
    ..q = q
    ..from = from
    ..to = to
    ..period = period
    ..dishes.addAll(dishes)
    ..kinds.addAll(kinds)
    ..content.addAll(content);
  bool get active =>
      q.isNotEmpty ||
      from != null ||
      dishes.isNotEmpty ||
      kinds.isNotEmpty ||
      content.isNotEmpty;
  void dates(String? a, String? b, [String label = '自定义']) {
    from = a;
    to = b;
    period = a == null ? '全部' : label;
  }

  String get label {
    if (from == null) return '全部';
    if (period != '自定义') return period;
    if (from == to) return from!;
    return '$from 至 $to';
  }

  Map<String, dynamic> get params => {
    'by_kind': 'true',
    'limit': '20',
    if (q.isNotEmpty) 'q': q,
    if (dishes.length > 1) 'dish_ids': dishes.keys.toList(),
    if (kinds.isNotEmpty) 'kinds': kinds.toList(),
    if (content.isNotEmpty) 'content': content.toList(),
  };
}

Widget _chip(String text, bool on, VoidCallback tap, {bool remove = false}) =>
    Builder(
      builder: (ctx) {
        final style = RecipeStyle.of(ctx);
        return Semantics(
          button: true,
          selected: on,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Material(
              color: on ? style.accent : Colors.transparent,
              shape: StadiumBorder(
                side: BorderSide(color: on ? style.accent : style.rule),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: tap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (on && !remove) const Icon(Icons.check, size: 16),
                      Flexible(child: Text(text, style: style.heading(16))),
                      if (remove) const Icon(Icons.close, size: 15),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
Widget _actions(
  BuildContext context,
  String secondary,
  VoidCallback reset,
  String main,
  VoidCallback apply,
) => Row(
  children: [
    TextButton(
      onPressed: reset,
      child: Text(
        secondary,
        style: const TextStyle(decoration: TextDecoration.underline),
      ),
    ),
    const SizedBox(width: 12),
    Expanded(
      child: FilledButton(
        onPressed: apply,
        child: Text(main, textAlign: TextAlign.center),
      ),
    ),
  ],
);
Widget _section(BuildContext context, IconData icon, String title) => Column(
  children: [
    const SizedBox(height: 6),
    const PaperRule(),
    const SizedBox(height: 6),
    Row(
      children: [
        Icon(icon, size: 19),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: RecipeStyle.of(context).heading(18)),
        ),
      ],
    ),
  ],
);
Future<_Query?> _search(
  BuildContext context,
  Journal api,
  _Query initial,
  DateTime today,
) async {
  var draft = initial.copy();
  return showModalBottomSheet<_Query>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        void apply() => Navigator.pop(ctx, draft..q = draft.q.trim());
        void reset() => update(() => draft = _Query());
        Widget choices(Map<String, String> options, Set<String> selected) =>
            Wrap(
              spacing: 6,
              children: [
                for (final e in options.entries)
                  _chip(
                    e.value,
                    selected.contains(e.key),
                    () => update(() {
                      if (!selected.add(e.key)) selected.remove(e.key);
                    }),
                  ),
              ],
            );
        Future<void> select() async {
          FocusScope.of(ctx).unfocus();
          final chosen = await _pickHistory(ctx, api, draft.dishes);
          if (ctx.mounted && chosen != null) {
            update(
              () => draft.dishes
                ..clear()
                ..addAll(chosen),
            );
          }
        }

        return SheetFrame(
          header: const SheetTitle('查找食记'),
          footer: _actions(ctx, '重置', reset, '查看食记', apply),
          body: ListView(
            shrinkWrap: true,
            children: [
              TextFormField(
                key: ObjectKey(draft),
                initialValue: draft.q,
                maxLength: 100,
                textInputAction: TextInputAction.search,
                onFieldSubmitted: (_) => apply(),
                onChanged: (v) => update(() => draft.q = v),
                decoration: InputDecoration(
                  hintText: '搜索菜名、餐次或日记',
                  counterText: '',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: draft.q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.cancel_outlined),
                          tooltip: '清除关键词',
                          onPressed: () =>
                              update(() => draft = draft.copy()..q = ''),
                        ),
                ),
              ),
              if (MediaQuery.viewInsetsOf(ctx).bottom > 0)
                const Text('可搜索菜名、餐次、备注、日记和心得'),
              _section(ctx, Icons.calendar_today_outlined, '用餐日期'),
              Wrap(
                spacing: 6,
                children: [
                  for (final label in ['全部', '本周', '本月', '今年'])
                    _chip(
                      label,
                      draft.period == label,
                      () => update(() {
                        final day = switch (label) {
                          '本周' => DateTime(
                            today.year,
                            today.month,
                            today.day - today.weekday + 1,
                          ),
                          '本月' => DateTime(today.year, today.month),
                          '今年' => DateTime(today.year),
                          _ => null,
                        };
                        draft.dates(
                          day == null ? null : isoDay(day),
                          day == null ? null : isoDay(today),
                          label,
                        );
                      }),
                    ),
                ],
              ),
              TextButton(
                onPressed: () async {
                  FocusScope.of(ctx).unfocus();
                  final value = await _calendar(
                    ctx,
                    api,
                    today,
                    range: true,
                    initial: draft,
                  );
                  if (ctx.mounted && value != null) {
                    update(() => draft.dates(value.from, value.to));
                  }
                },
                child: Text(draft.period == '自定义' ? draft.label : '自定义日期范围  ›'),
              ),
              _section(ctx, Icons.restaurant_menu, '包含菜品'),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 112),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    children: [
                      for (final e in draft.dishes.entries)
                        _chip(
                          e.value,
                          true,
                          () => update(() => draft.dishes.remove(e.key)),
                          remove: true,
                        ),
                      TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: Text(draft.dishes.isEmpty ? '选择菜品' : '添加菜品'),
                        onPressed: select,
                      ),
                    ],
                  ),
                ),
              ),
              _section(ctx, Icons.restaurant, '餐次'),
              choices(mealKinds, draft.kinds),
              _section(ctx, Icons.edit_note, '记录内容'),
              choices(_flags, draft.content),
            ],
          ),
        );
      },
    ),
  );
}

Future<Map<String, String>?> _pickHistory(
  BuildContext context,
  Journal api,
  Map<String, String> current,
) {
  var request = api.stats('all');
  var text = '';
  final selected = {...current};
  return showModalBottomSheet<Map<String, String>>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => SheetFrame(
        header: const SheetTitle('选择菜品'),
        footer: _actions(
          ctx,
          '清空',
          () => update(selected.clear),
          '确定（${selected.length}）',
          () => Navigator.pop(ctx, selected),
        ),
        body: FutureBuilder(
          future: request,
          builder: (ctx, snap) {
            if (snap.hasError) {
              return TextButton(
                onPressed: () => update(() => request = api.stats('all')),
                child: Text('${api.failure(snap.error!)} · 重试'),
              );
            }
            final list = snap.hasData
                ? rows(snap.data!, 'ranking')
                      .where(
                        (d) =>
                            d['name'].toString().toLowerCase().contains(text),
                      )
                      .toList()
                : <Json>[];
            return CustomScrollView(
              shrinkWrap: true,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        onChanged: (v) =>
                            update(() => text = v.trim().toLowerCase()),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: '搜索做过的菜',
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 108),
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 6,
                            children: [
                              for (final e in selected.entries)
                                _chip(
                                  e.value,
                                  true,
                                  () => update(() => selected.remove(e.key)),
                                  remove: true,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const Text('包含任意一道即可'),
                      if (!snap.hasData)
                        const DelayedBar()
                      else if (list.isEmpty)
                        const Text('没有匹配的菜品'),
                      if (selected.length >= 100) const Text('一次最多选择 100 道菜'),
                    ],
                  ),
                ),
                SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (ctx, index) {
                    final d = list[index];
                    final String id = d['id'], name = d['name'];
                    final on = selected.containsKey(id);
                    return Column(
                      children: [
                        const PaperRule(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: DishPicture(
                            name: name,
                            width: 52,
                            fetch: api.recipes.thumbnail,
                          ),
                          title: Text(name),
                          trailing: Icon(
                            on ? Icons.check_circle : Icons.circle_outlined,
                            color: on ? RecipeStyle.of(ctx).ink : null,
                          ),
                          onTap: () => update(() {
                            if (on) {
                              selected.remove(id);
                            } else if (selected.length < 100) {
                              selected[id] = name;
                            }
                          }),
                        ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
