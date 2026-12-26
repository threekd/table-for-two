import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account_api.dart';
import '../meals/meals.dart';
import '../meals/meal_fields.dart';
import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import '../meals/photos.dart';
import '../recipes/recipes.dart';
import 'records.dart';

Future<Meal?> editRecord(
  BuildContext context,
  Journal journal,
  Meal meal, {
  required bool photos,
}) {
  final theme = Theme.of(context);
  return Navigator.push<Meal>(
    context,
    MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: _Editor(journal, meal, photos)),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor(this.journal, this.meal, this.photos);
  final Meal meal;
  final Journal journal;
  final bool photos;
  @override
  State<_Editor> createState() => _EditorState();
}

class _Entry {
  _Entry(this.id, this.name, this.note);
  final String id, name;
  String? note;
  Json get data => {'dish_id': id, 'note': note};
}

class _EditorState extends State<_Editor> {
  late Meal base = widget.meal;
  late String date = base.date, kind = base.kind;
  late final name = TextEditingController(text: base.custom),
      note = TextEditingController(text: base.note);
  final actual = <_Entry>[], removed = <_Entry>[];
  final photos = <PendingPhoto>[];
  Journal get api => widget.journal;
  bool get managing => widget.photos;
  bool busy = false,
      uploading = false,
      dirty = false,
      ready = false,
      unknown = false;
  String? warning;
  Meal? conflict;
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    reset();
  }

  @override
  void dispose() {
    name.dispose();
    note.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset() {
    dirty = unknown = false;
    warning = null;
    conflict = null;
    date = base.date;
    kind = base.kind;
    name.text = base.custom ?? '';
    note.text = base.note ?? '';
    photos
      ..clear()
      ..addAll(base.photos.map(PendingPhoto.saved));
    actual
      ..clear()
      ..addAll(base.items.map((i) => _Entry(i.dishId, i.name, i.note)));
    removed.clear();
    ready = managing;
    if (!managing) run(initial: true);
  }

  String? clean(String text) => text.trim().isEmpty ? null : text.trim();
  Json get body => {
    'rev': base.rev,
    'meal_date': date,
    'kind': kind,
    'name': clean(name.text),
    'note': clean(note.text),
    'actual_items': [for (final row in actual) row.data],
  };
  List<String> get ids => [for (final p in photos) p.id!];
  void edited() {
    if (!dirty || warning != null) change(() {});
  }

  void change(VoidCallback action) => setState(() {
    dirty = true;
    warning = null;
    action();
  });
  Future<void> add() async {
    final chosen = await chooseDishes(context, api, {
      for (final e in [...actual, ...removed]) e.id,
    });
    if (mounted && chosen != null) {
      change(
        () => actual.addAll(chosen.map((d) => _Entry(d.id, d.name, null))),
      );
    }
  }

  Future<void> day() async {
    final last = DateTime.parse(
      api.table.today ?? DateTime.now().toIso8601String().substring(0, 10),
    );
    final current = DateTime.parse(date);
    final result = await pickMealDate(
      context,
      last.isBefore(current) ? current : last,
      current,
    );
    if (mounted && result != null) {
      change(() => date = result.toIso8601String().substring(0, 10));
    }
  }

  Future<bool> ask(String title, Widget content, String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: content),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(label),
            ),
          ],
        ),
      ) ??
      false;

  Future<bool> confirm(Json preview) async {
    final added = actual
        .where((e) => base.byDish(e.id) == null)
        .map((e) => e.name);
    final affected = rows(preview, 'affected');
    final linked = preview['requires_confirmation'] == true;
    return ask(
      '核对更正内容',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('原来 · ${base.label}'),
          Text(base.items.map((i) => i.name).join('、')),
          const Divider(),
          Text('更正后 · $date · ${clean(name.text) ?? mealKinds[kind]}'),
          if (clean(note.text) != base.note)
            Text('整餐备注 · ${clean(note.text) ?? "已清空"}'),
          for (final e in actual)
            if (e.note != base.byDish(e.id)?.note)
              Text('${e.name} · ${e.note ?? "已清空备注"}'),
          Text('实做 · ${actual.map((e) => e.name).join("、")}'),
          if (added.isNotEmpty) Text('增加 · ${added.join("、")}'),
          for (final a in affected) ...[
            Text('移出 · ${a["name"]}'),
            if ((a['records'] ?? 0) > 0)
              Text('关联的 ${a["records"]} 条照片、评价或心得将隐藏，恢复此菜后可见。'),
            for (final w in rows(a, 'wishes'))
              Text('关联愿望 · ${w["name"]}${w["archived"] ? "（已归档）" : ""}'),
          ],
          if (linked) const Text('将解除以上愿望与这顿饭的关联，保留实现日期和关联菜品。'),
        ],
      ),
      linked ? '解除关联并保存' : '确认更正',
    );
  }

  Future<void> compare() async {
    final latest = await api.detail(base.id);
    if (!mounted) return;
    final same = managing
        ? listEquals(ids, latest.photos)
        : latest.date == date &&
              latest.kind == kind &&
              latest.custom == clean(name.text) &&
              latest.note == clean(note.text) &&
              latest.items.length == actual.length &&
              latest.items.indexed.every(
                (pair) =>
                    pair.$2.dishId == actual[pair.$1].id &&
                    pair.$2.note == actual[pair.$1].note,
              );
    if (same && ready) {
      Navigator.pop(context, latest);
      return;
    }
    unknown = false;
    if (latest.rev != base.rev) {
      conflict = latest;
    }
    warning = conflict == null ? '尚未保存，请核对后再试' : '另一端已更新，请对照后选择';
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> run({bool initial = false}) async {
    if (busy) return;
    if (!initial) FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      warning = null;
    });
    bool sent = false;
    try {
      if (unknown) {
        await compare();
        return;
      }
      final data = managing
          ? <String, dynamic>{'rev': base.rev, 'photo_ids': ids}
          : body;
      if (!managing) {
        final preview = await api.preview(base, data);
        if (!mounted) return;
        if (initial) {
          for (final row in rows(preview, 'restorable')) {
            final item = MealItem(row);
            removed.add(_Entry(item.dishId, item.name, item.note));
          }
          ready = true;
          return;
        }
        if (!await confirm(preview) || !mounted) return;
        data['impact_token'] = preview['impact_token'];
        data['confirmed'] = preview['requires_confirmation'];
      } else if (photos.isEmpty && base.photos.isNotEmpty) {
        if (!await ask('移除全部合照？', const Text('食记封面将改用实做菜品小图。'), '确认移除') ||
            !mounted) {
          return;
        }
      }
      sent = true;
      final result = await api.save(base, data, photos: managing);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      final status = e is AccountError ? e.status : null;
      if (unknown ||
          (sent && (status == null || status >= 500)) ||
          (e is AccountError && e.code == 'revision_conflict')) {
        unknown = true;
        try {
          await compare();
        } catch (err) {
          warning = '无法核实保存结果，草稿已保留。 ${api.failure(err)}';
        }
      } else {
        warning = api.failure(e);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget compareView(Meal other) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('服务器上的记录'),
      if (managing) ...[
        if (other.photos.isEmpty)
          const Text('暂无合照')
        else
          PhotoStrip(api.recipes, other.photos, width: 88),
      ] else ...[
        Text('${other.label} · ${mealKinds[other.kind]}'),
        if (other.note != null) Text(other.note!),
        for (final i in other.items) Text([i.name, ?i.note].join(' · ')),
      ],
      Wrap(
        children: [
          TextButton(
            onPressed: () => setState(() {
              base = other;
              reset();
            }),
            child: const Text('采用对方版本'),
          ),
          if (ready)
            TextButton(
              onPressed: () {
                setState(() {
                  base = other;
                  conflict = null;
                  warning = '请重新核对草稿，再保存';
                  if (!managing) {
                    final known = {
                      for (final e in [...actual, ...removed]) e.id,
                    };
                    for (final i in other.items.where(
                      (i) => !known.contains(i.dishId),
                    )) {
                      removed.add(_Entry(i.dishId, i.name, i.note));
                    }
                  }
                });
              },
              child: const Text('保留我的草稿，重新核对'),
            ),
        ],
      ),
      const Divider(),
      const Text('我的草稿'),
    ],
  );

  List<Widget> fields() => [
    TextButton.icon(
      onPressed: day,
      icon: const Icon(Icons.calendar_today),
      label: Text(date),
    ),
    KindPicker(kind, (v) => change(() => kind = v)),
    ExpansionTile(
      title: const Text('餐次名称与整餐备注'),
      tilePadding: EdgeInsets.zero,
      maintainState: true,
      initiallyExpanded: base.custom != null || base.note != null,
      children: [
        TextField(
          controller: name,
          maxLength: 100,
          onChanged: (_) => edited(),
          decoration: const InputDecoration(labelText: '餐次名称（可选）'),
        ),
        TextField(
          controller: note,
          maxLength: 2000,
          maxLines: null,
          onChanged: (_) => edited(),
          decoration: const InputDecoration(labelText: '整餐备注'),
        ),
      ],
    ),
    Text(
      '实做菜品 · ${actual.length} 道',
      style: Theme.of(context).textTheme.titleMedium,
    ),
    if (actual.isEmpty) const Text('至少保留一道实做菜'),
    for (final (index, e) in actual.indexed)
      Column(
        key: ObjectKey(e),
        children: [
          Row(
            children: [
              DishPicture(
                name: e.name,
                width: 42,
                fetch: api.recipes.thumbnail,
              ),
              Expanded(child: Text(e.name)),
              if (index > 0)
                IconButton(
                  tooltip: '上移',
                  onPressed: () => change(
                    () => actual.insert(index - 1, actual.removeAt(index)),
                  ),
                  icon: const Icon(Icons.arrow_upward),
                ),
              if (index + 1 < actual.length)
                IconButton(
                  tooltip: '下移',
                  onPressed: () => change(
                    () => actual.insert(index + 1, actual.removeAt(index)),
                  ),
                  icon: const Icon(Icons.arrow_downward),
                ),
              IconButton(
                tooltip: '移出${e.name}',
                onPressed: () => change(() {
                  actual.remove(e);
                  removed.add(e);
                }),
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
          TextFormField(
            initialValue: e.note,
            maxLines: null,
            decoration: const InputDecoration(hintText: '逐菜备注'),
            onChanged: (s) {
              edited();
              e.note = clean(s);
            },
          ),
        ],
      ),
    if (removed.isNotEmpty) ...[
      const SizedBox(height: 16),
      const Text('恢复原项'),
      Wrap(
        children: [
          for (final e in removed)
            TextButton(
              onPressed: () => change(() {
                removed.remove(e);
                actual.add(e);
              }),
              child: Text('恢复${e.name}'),
            ),
        ],
      ),
    ],
    OutlinedButton(onPressed: add, child: const Text('添加其他菜')),
  ];

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !dirty,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || busy) return;
      if (await ask('放弃本次编辑？', const Text('未保存的修改会丢失。'), '放弃修改') &&
          context.mounted) {
        Navigator.pop(context);
      }
    },
    child: Scaffold(
      appBar: AppBar(title: PaperTitle(managing ? '管理合照' : '更正这顿饭')),
      body: SafeArea(
        child: Column(
          children: [
            if (busy && ModalRoute.isCurrentOf(context) == true)
              const LinearProgressIndicator(),
            if (warning != null) Text(warning!),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  if (conflict != null) compareView(conflict!),
                  AbsorbPointer(
                    absorbing: busy || unknown || conflict != null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (managing) ...[
                          const Text('第一张用作食记封面'),
                          PhotoPicker(
                            table: api.table,
                            photos: photos,
                            busy: (v) => setState(() => uploading = v),
                            changed: () => change(() {}),
                            savedPreview: (id) =>
                                PhotoStrip(api.recipes, [id], width: 76),
                          ),
                          if (photos.isEmpty) const Text('无合照时显示实做菜品小图'),
                        ] else if (ready)
                          ...fields(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (conflict == null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton(
                  onPressed:
                      busy ||
                          uploading ||
                          (!unknown &&
                              ready &&
                              (managing
                                  ? photos.any((p) => p.id == null) ||
                                        listEquals(ids, base.photos)
                                  : actual.isEmpty))
                      ? null
                      : () => run(initial: !ready),
                  child: Text(
                    unknown
                        ? '核对保存结果'
                        : !ready
                        ? '重新读取'
                        : managing
                        ? '保存合照'
                        : '预览更正',
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
