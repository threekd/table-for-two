import 'package:material_ui/material_ui.dart';

import '../../design/feedback.dart';
import '../../design/recipe_style.dart';
import '../../design/dish_picture.dart';
import '../recipes/recipes.dart';
import '../account/account_api.dart';
import 'meals.dart';
import 'draft_changes.dart';
import '../menu/selection.dart';

enum ActionType { create, submit, meal, item, abandon }

Future<Meal?> editPlan(
  BuildContext context,
  MealTable table,
  ActionType action, {
  Meal? meal,
  MealItem? item,
}) => showModalBottomSheet<Meal>(
  context: context,
  isScrollControlled: true,
  enableDrag: false,
  showDragHandle: false,
  useSafeArea: true,
  builder: (_) =>
      PlanEditor(table: table, action: action, meal: meal, item: item),
);

String? _text(String s) => s.trim().isEmpty ? null : s.trim();

class PlanEditor extends StatefulWidget {
  const PlanEditor({
    super.key,
    required this.table,
    required this.action,
    this.meal,
    this.item,
  });
  final MealTable table;
  final ActionType action;
  final Meal? meal;
  final MealItem? item;
  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  MealTable get table => widget.table;
  late final photos = RecipeRepository(table.api.api, table.api.session);
  ActionType get action => widget.action;
  bool get submitting => action == ActionType.submit;
  bool get creating => action == ActionType.create || submitting;
  late Meal? base = widget.meal;
  late String kind = base?.kind ?? 'dinner';
  late String? day = base?.date;
  bool skipped = false;
  late final name = TextEditingController(text: widget.meal?.custom);
  late final note = TextEditingController(
    text: widget.item == null ? widget.meal?.note : widget.item?.note,
  );
  late final List<Pick> picks = submitting ? table.draft.picks : const [];
  List<Meal> choices = [];
  final restore = <String>{}, replace = <String>{};
  DraftChanges? sent;
  DraftChanges get plan => DraftChanges(picks, base, restore, replace);
  bool showMealNote = false;

  bool loading = false,
      comparing = false,
      saving = false,
      choose = false,
      blocked = false,
      recheck = false;
  String? error;
  Creation? get pending => creating ? table.pending : null;
  MealItem? get latestItem => base?.byDish(widget.item?.dishId ?? '');

  bool get dirty =>
      pending == null &&
      (comparing ||
          restore.isNotEmpty ||
          replace.isNotEmpty ||
          _text(note.text) !=
              (widget.item == null ? widget.meal?.note : widget.item!.note) ||
          _text(name.text) != widget.meal?.custom ||
          (widget.item != null && skipped && !widget.item!.skipped));
  bool asking = false;
  Future<void> leave() async {
    if (asking || saving) return;
    asking = true;
    final discard =
        !dirty ||
        await confirmNote(
          context,
          title: '放弃这次修改？',
          explanation: '离开后，刚写的内容不会保存。',
          action: '放弃修改',
        );
    asking = false;
    if (mounted && discard) Navigator.pop(context);
  }

  @override
  void initState() {
    super.initState();
    if (creating && pending == null) load();
  }

  @override
  void dispose() {
    name.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final page = await table.api.list(active: true);
      if (!mounted) return;
      table.today = page.today;
      choices = page.meals.where((m) => m.active).toList();
      if (submitting) {
        final earlier = await table.api.list(earlier: true, day: page.today);
        if (!mounted) return;
        choices.addAll(
          earlier.meals.where(
            (m) => m.active && !choices.any((c) => c.id == m.id),
          ),
        );

        final target = table.target ?? table.current;
        final candidate =
            choices.where((m) => m.id == target?.id).firstOrNull ??
            (choices.length == 1 ? choices.first : null);
        choose = candidate == null && choices.isNotEmpty;
        if (candidate != null) await select(candidate);
      }
    } catch (e) {
      if (!mounted) return;
      if (e is AccountError && e.status == 401) {
        await table.expired();
        return;
      }
      error = '无法获取家庭日期和餐次';
      blocked = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> select(Meal? meal) async {
    if (submitting && meal != null && _text(note.text) != null) {
      final discard = await confirmNote(
        context,
        title: '放弃新餐次的备注？',
        explanation: '切换到已有餐次后，刚写的整餐备注不会保存。已选菜品和口味备注会保留。',
        action: '放弃并切换',
      );
      if (!mounted || !discard) return;
    }
    setState(() {
      loading = true;
      error = null;
      blocked = false;
    });
    try {
      final result = meal == null ? null : await table.api.get(meal.id);
      if (!mounted) return;
      if (result != null && !result.active) {
        throw const AccountError('这顿饭已经开饭', 409);
      }
      if (submitting && result != null) note.clear();
      base = result;
      restore.clear();
      replace.clear();
      sent = null;
      if (result != null) {
        choices = [for (final m in choices) m.id == result.id ? result : m];
      }
      recheck = false;
      comparing = false;
      if (!submitting) table.setTarget(result);
      choose = false;
    } catch (e) {
      if (!mounted) return;
      if (e is AccountError && e.status == 401) {
        await table.expired();
        return;
      }
      if (e is AccountError && (e.status == 410 || e.status == 409)) {
        choices.removeWhere((m) => m.id == meal?.id);
        table.setTarget(null);
        error = '这顿饭已结束或放弃，请重新选择';
      } else {
        error = '无法读取目标餐次，请重新选择';
      }
      choose = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Json changes() {
    if (action == ActionType.item) {
      return {
        'edit': [
          {
            'item_id': widget.item!.id,
            if (_text(note.text) != widget.item!.note) 'note': _text(note.text),
            if (skipped != widget.item!.skipped) 'is_skipped': skipped,
          },
        ],
      };
    }
    final add = [
      for (final p in picks) {'dish_id': p.dish.id, 'note': _text(p.note)},
    ];
    if (submitting && base != null) return sent!.patch;
    return {
      if (creating || kind != widget.meal!.kind) 'kind': kind,
      if (day != null && (creating || day != widget.meal!.date))
        'meal_date': day,
      if (creating || _text(name.text) != widget.meal!.custom)
        'name': _text(name.text),
      if (creating || _text(note.text) != widget.meal!.note)
        'note': _text(note.text),
      if (creating) 'items': add,
    };
  }

  bool matches(Meal result) {
    if (!result.active || action == ActionType.abandon) return false;
    if (action == ActionType.item) {
      final i = result.byDish(widget.item!.dishId);
      return i?.id == widget.item!.id &&
          (_text(note.text) == widget.item!.note ||
              i!.note == _text(note.text)) &&
          (skipped == widget.item!.skipped || i!.skipped == skipped);
    }
    if (submitting) return sent?.matches(result) ?? false;
    final current = {
      'kind': result.kind,
      'meal_date': result.date,
      'name': result.custom,
      'note': result.note,
    };
    return changes().entries.every(
      (entry) => current[entry.key] == entry.value,
    );
  }

  Future<void> reconcile(bool uncertain) async {
    final original = base!;
    try {
      final fresh = await table.api.get(original.id);
      if (!mounted) return;
      base = fresh;
      recheck = false;
      if (uncertain && matches(fresh)) {
        await table.write(
          () async => fresh,
          show: submitting,
          submitted: submitting ? submitted : null,
        );
        if (mounted) Navigator.pop(context, fresh);
        return;
      }
      if (submitting) {
        restore.clear();
        replace.clear();
        sent = null;
        choices = [
          for (final m in choices)
            if (m.id != fresh.id) m else if (fresh.active) fresh,
        ];
      }
      if (!fresh.active) {
        blocked = true;
        if (table.target?.id == fresh.id) table.setTarget(null);
        error = '对方已开饭，不能再改这顿饭';
      } else {
        final i = latestItem;
        comparing = action == ActionType.item || action == ActionType.meal;
        final latest = i == null
            ? '${fresh.label} · ${mealKinds[fresh.kind]} · ${fresh.note ?? "无整餐备注"}\n${fresh.items.map((i) => i.name + (i.skipped ? "（不做）" : "")).join("、")}'
            : '${i.name} · ${i.note ?? "无备注"} · ${i.skipped ? "本次不做" : "计划制作"}';
        error = '餐次已更新，请核对后再确认。\n当前内容　$latest';
      }
      await table.refresh();
    } on AccountError catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        await table.expired();
        return;
      }
      if (e.status == 410) {
        table.forget(original.id);
        if (action == ActionType.abandon) {
          Navigator.pop(context, original);
        } else {
          error = '该餐次已放弃，已保留未提交的菜';
          blocked = true;
        }
        await table.refresh();
        return;
      }
      recheck = true;
      error = '请联网后先核对原餐次';
    } catch (_) {
      recheck = true;
      error = '请先核对最新餐次';
    }
  }

  Map<String, String> get submitted =>
      sent?.submitted ?? {for (final p in picks) p.dish.id: p.note};

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    final original = base;
    try {
      if (recheck) {
        await reconcile(true);
        return;
      }
      if (original == null) {
        final intent = table.pending ??= Creation(changes(), submitted);
        final result = await table.write(
          () => table.api.create(intent),
          show: true,
          submitted: intent.submitted.isEmpty ? null : intent.submitted,
        );
        table.pending = null;
        if (mounted) Navigator.pop(context, result);
      } else if (action == ActionType.abandon) {
        await table.write(() async {
          await table.api.abandon(original);
          return null;
        }, remove: original.id);
        if (mounted) Navigator.pop(context, original);
      } else {
        if (submitting) {
          sent = plan;
          if (sent!.count == 0) return;
        }
        final data = changes();
        final result = await table.write(
          () => table.api.patch(original, data),
          show: submitting,
          submitted: submitting ? submitted : null,
        );
        if (mounted) Navigator.pop(context, result);
      }
    } catch (e) {
      if (!mounted) return;
      final problem = e is AccountError ? e : null;
      final uncertain = problem?.status == null || problem!.status! >= 500;
      if (original == null) {
        if (!uncertain) table.pending = null;
        if (problem?.status == 410) table.setTarget(null);
      } else if (uncertain || problem.status == 410 || problem.status == 409) {
        await reconcile(uncertain);
        if (!mounted || problem?.code != 'dish_unlisted') return;
      }
      final invalid = problem?.paths
          .where((path) => path.startsWith('add.') || path.startsWith('items.'))
          .map((p) => int.tryParse(p.split('.').elementAtOrNull(1) ?? ''))
          .nonNulls
          .where((i) => i >= 0 && i < (sent?.add.length ?? picks.length))
          .map(
            (i) => sent == null
                ? picks[i].dish.name
                : picks
                      .firstWhere((p) => p.dish.id == sent!.add[i]['dish_id'])
                      .dish
                      .name,
          )
          .join('、');
      error = uncertain
          ? '结果未知，保留原请求，请核对'
          : '${problem.message} ${invalid ?? ""}';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> datePicker() async {
    final last = DateTime.parse(table.today!);
    final picked = await showDatePicker(
      context: context,
      initialDate: day == null ? last : DateTime.parse(day!),
      firstDate: DateTime(1),
      lastDate: last,
    );
    if (picked != null && mounted) {
      setState(() => day = picked.toIso8601String().substring(0, 10));
    }
  }

  Widget destination(Meal m) {
    final selected = !choose && m.id == base?.id;
    final same =
        choices
            .where((other) => other.date == m.date && other.name == m.name)
            .length >
        1;
    final time = TimeOfDay.fromDateTime(m.created).format(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? RecipeStyle.of(context).accent : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          selected: selected,
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          horizontalTitleGap: 8,
          minLeadingWidth: 20,
          leading: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 20,
          ),
          title: Text('${m.date == table.today ? "今天" : m.date} · ${m.name}'),
          subtitle: same ? Text('$time　${m.names.join("、")}') : null,
          trailing: Text('已有 ${m.count} 道'),
          onTap: selected ? null : () => select(m),
        ),
      ),
    );
  }

  Widget draftRow(Pick pick) {
    final id = pick.dish.id;
    final existing = base?.byDish(id);
    final different =
        existing != null &&
        _text(pick.note) != null &&
        _text(pick.note) != existing.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: DishPicture(
            name: pick.dish.name,
            ingredients: pick.dish.ingredients,
            width: 56,
            cover: pick.dish.cover,
            cutout: pick.dish.cutout,
            fetch: photos.thumbnail,
          ),
          title: Text(
            pick.dish.name,
            style: RecipeStyle.of(context).heading(18),
          ),
          subtitle: pick.note.isEmpty ? null : Text('本次备注　${pick.note}'),
          trailing: existing == null
              ? null
              : Text(existing.skipped ? '本次不做' : '餐桌已有'),
        ),
        if (existing != null) ...[
          if (existing.note != null) Text('餐桌备注　${existing.note}'),
          if (existing.skipped)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('恢复这道菜'),
              value: restore.contains(id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  restore.add(id);
                } else {
                  restore.remove(id);
                  replace.remove(id);
                }
              }),
            ),
          if (different && (!existing.skipped || restore.contains(id)))
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('用本次备注替换餐桌备注'),
              value: replace.contains(id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  replace.add(id);
                } else {
                  replace.remove(id);
                }
              }),
            ),
        ],
        const PaperRule(),
      ],
    );
  }

  Widget submission(BuildContext context) {
    final selected = base;
    final diff = plan;
    final noChange = selected != null && diff.count == 0;
    final locked = loading || saving;
    final prior = choices.where((m) => m.date != table.today);
    final count = diff.count;
    final label = recheck
        ? '核对原餐次'
        : noChange
        ? '查看餐桌'
        : selected == null
        ? '新建${mealKinds[kind]}并加入 $count 道'
        : diff.add.isEmpty
        ? '确认更新 $count 道'
        : '加入${selected.name} · $count 道';
    return PopScope(
      canPop: !saving && !dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leave();
      },
      child: SheetFrame(
        header: Row(
          children: [
            const Expanded(child: PaperTitle('加入餐桌')),
            IconButton(
              tooltip: '关闭',
              onPressed: saving ? null : leave,
              icon: const PenIcon('close', Icons.close),
            ),
          ],
        ),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (locked)
                const LinearProgressIndicator()
              else if (blocked)
                TextButton(
                  onPressed: () {
                    blocked = false;
                    base = null;
                    load();
                  },
                  child: const Text('重新加载'),
                )
              else if (!recheck) ...[
                if (choices.isNotEmpty) ...[
                  Text('选择餐次', style: RecipeStyle.of(context).heading(19)),
                  for (final m in choices.where((m) => m.date == table.today))
                    destination(m),
                  if (prior.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      initiallyExpanded: prior.any((m) => m.id == selected?.id),
                      title: const Text('之前未完成'),
                      children: [for (final m in prior) destination(m)],
                    ),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    selected == null && !choose
                        ? Icons.radio_button_checked
                        : Icons.add_circle_outline,
                  ),
                  title: const Text('新建餐次'),
                  onTap: () => select(null),
                ),
                if (selected == null && !choose) ...[
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final k in mealKinds.entries)
                        ChoiceChip(
                          label: Text(k.value),
                          selected: kind == k.key,
                          onSelected: (_) => setState(() => kind = k.key),
                        ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: datePicker,
                    icon: const PenIcon('calendar', Icons.calendar_month),
                    label: Text(day ?? '今天 · ${table.today}'),
                  ),
                  if (!showMealNote)
                    TextButton(
                      onPressed: () => setState(() => showMealNote = true),
                      child: const Text('＋ 添加整餐备注'),
                    )
                  else
                    TextField(
                      controller: note,
                      maxLength: 2000,
                      maxLines: 3,
                      minLines: 1,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: '整餐备注'),
                    ),
                ],
                const PaperRule(),
                const SizedBox(height: 10),
                Text(
                  '本次选择 ${picks.length} 道菜',
                  style: RecipeStyle.of(context).heading(19),
                ),
                for (final p in picks) draftRow(p),
                if (diff.submitted.length < picks.length)
                  Text(
                    '未提交的 ${picks.length - diff.submitted.length} 道会留在已选清单，已有菜品默认跳过。',
                  ),
              ],
            ],
          ),
        ),
        footer: locked || blocked || choose && !recheck
            ? null
            : FilledButton(
                onPressed: () async {
                  if (!recheck && noChange) {
                    setState(() => saving = true);
                    await table.manualRefresh(select: selected.id);
                    if (!mounted) return;
                    if (table.error == null &&
                        table.current?.id == selected.id &&
                        context.mounted) {
                      Navigator.pop(context, table.current);
                    } else {
                      setState(() {
                        saving = false;
                        error = '无法读取目标餐次，请重新核对';
                        blocked = true;
                      });
                    }
                  } else {
                    await save();
                  }
                },
                child: Text(label),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meal = base;
    if (submitting && pending == null) return submission(context);

    final unresolved = pending;
    final label = switch (action) {
      ActionType.create => '新建餐次',
      ActionType.submit => '加入餐桌',
      ActionType.meal => '保存餐次',
      ActionType.item => '保存这道菜',
      ActionType.abandon => '确认放弃',
    };
    return PopScope(
      canPop: !saving && !dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leave();
      },
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            children: [
              PaperTitle(switch (action) {
                ActionType.submit => '加入餐桌',
                ActionType.item => widget.item!.name,
                ActionType.abandon => '放弃餐次？',
                ActionType.create => '新建餐次',
                ActionType.meal => '编辑餐次',
              }),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (loading)
                const LinearProgressIndicator()
              else if (saving)
                const LinearProgressIndicator()
              else if (unresolved != null) ...[
                const Center(child: Brand(face: 6, width: 80)),
                const Center(child: PaperTitle('正在等待确认')),
                Text(
                  '上次创建结果未知，按原清单核对。\n${unresolved.body["meal_date"] ?? "提交当天"} · ${unresolved.body["name"] ?? mealKinds[unresolved.body["kind"]]} · ${unresolved.submitted.length} 道',
                ),
                FilledButton(onPressed: save, child: const Text('用原请求核对')),
              ] else if (choose) ...[
                for (final m in choices)
                  ListTile(
                    title: Text(m.label),
                    subtitle: Text(m.hint),
                    onTap: () => select(m),
                  ),
                TextButton(
                  onPressed: () => select(null),
                  child: const Text('另建餐次'),
                ),
              ] else if (blocked && meal == null)
                TextButton(
                  onPressed: () {
                    blocked = false;
                    load();
                  },
                  child: const Text('重新加载'),
                )
              else ...[
                if (meal != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(meal.label),
                    subtitle: Text(meal.hint),
                  ),
                if (comparing && meal != null) ...[
                  NotePaper(
                    child: Text(
                      '餐桌上的备注　${(latestItem == null ? meal.note : latestItem!.note) ?? "无"}',
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('采用最新内容，放弃本次修改'),
                  ),
                ],
                if (action == ActionType.abandon) ...[
                  Text(
                    '计划 ${meal!.count} 道，本次不做 ${meal.items.length - meal.count} 道。双方餐桌都会移除这顿饭，不会生成食记。',
                  ),
                  OutlinedButton(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context),
                    child: const Text('保留餐次'),
                  ),
                ] else if (action == ActionType.item) ...[
                  if (widget.item!.skipped) const Text('保存后将同步恢复到双方餐桌。'),
                  SwitchListTile(
                    title: const Text('本次不做'),
                    value: skipped,
                    onChanged: (v) => setState(() => skipped = v),
                  ),
                ] else if (meal == null || action == ActionType.meal) ...[
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final entry in mealKinds.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: kind == entry.key,
                          onSelected: (_) => setState(() => kind = entry.key),
                        ),
                    ],
                  ),
                  TextButton(
                    onPressed: datePicker,
                    child: Text(day ?? '家庭今天 · ${table.today}'),
                  ),
                  if (meal != null)
                    TextField(
                      controller: name,
                      maxLength: 100,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: '自定义名称（可选）'),
                    ),
                ],
                if (action == ActionType.item ||
                    action == ActionType.meal ||
                    meal == null)
                  TextField(
                    controller: note,
                    onChanged: (_) => setState(() {}),
                    maxLength: 2000,
                    minLines: 1,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: comparing
                          ? '我刚写的'
                          : action == ActionType.item
                          ? '逐菜备注'
                          : '整餐备注',
                    ),
                  ),
                if (!blocked)
                  FilledButton(
                    style: action == ActionType.abandon
                        ? FilledButton.styleFrom(
                            backgroundColor: const Color(0xffad3926),
                          )
                        : null,
                    onPressed: save,
                    child: Text(recheck ? '核对原餐次' : label),
                  ),
              ],
              TextButton(
                onPressed: saving ? null : leave,
                child: Text(unresolved == null ? '取消' : '稍后处理'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
