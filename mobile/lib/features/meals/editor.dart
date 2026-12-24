import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import '../account/account_api.dart';
import 'meals.dart';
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
  ActionType get action => widget.action;
  bool get submitting => action == ActionType.submit;
  bool get creating => action == ActionType.create || submitting;
  late Meal? base = widget.meal;
  late String kind = base?.kind ?? 'dinner';
  late String? day = base?.date;
  bool skipped = false;
  late final name = TextEditingController(text: base?.custom);
  late final note = TextEditingController(
    text: widget.item == null ? base?.note : widget.item?.note,
  );
  late final List<Pick> picks = submitting ? table.draft.picks : const [];
  List<Meal> choices = [];
  bool loading = false,
      comparing = false,
      saving = false,
      choose = false,
      blocked = false,
      recheck = false;
  String? error;
  Creation? get pending => creating ? table.pending : null;
  MealItem? get latestItem => base?.byDish(widget.item?.dishId ?? '');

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
      choices = page.meals;
      if (submitting) {
        final target = table.target;
        if (target != null && !choices.any((m) => m.id == target.id)) {
          choices.add(target);
        }
        final candidate =
            target ?? (choices.length == 1 ? choices.first : null);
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
      base = result;
      recheck = false;
      comparing = false;
      table.setTarget(result);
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
    if (submitting && base != null) return {'add': add};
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
    if (submitting) {
      return picks.every((p) {
        final i = result.byDish(p.dish.id);
        return i != null && !i.skipped && i.note == _text(p.note);
      });
    }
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

  Map<String, String> get submitted => {
    for (final p in picks) p.dish.id: p.note,
  };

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
          .map((p) => int.tryParse(p.split('.').elementAtOrNull(1) ?? ''))
          .nonNulls
          .where((i) => i < picks.length)
          .map((i) => picks[i].dish.name)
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

  @override
  Widget build(BuildContext context) {
    final meal = base;
    final duplicate = picks.any((p) => meal?.byDish(p.dish.id) != null);
    final unresolved = pending;
    final label = switch (action) {
      ActionType.create => '新建餐次',
      ActionType.submit =>
        meal == null
            ? '新建${_text(name.text) ?? mealKinds[kind]}并加入 ${picks.length} 道'
            : '加入${meal.name} · ${picks.length} 道',
      ActionType.meal => '保存餐次',
      ActionType.item => '保存这道菜',
      ActionType.abandon => '确认放弃',
    };
    return PopScope(
      canPop: !saving,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            children: [
              Text(switch (action) {
                ActionType.submit => '核对清单',
                ActionType.item => widget.item!.name,
                ActionType.abandon => '放弃餐次？',
                ActionType.create => '新建餐次',
                ActionType.meal => '编辑餐次',
              }, style: RecipeStyle.of(context).heading(24)),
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
                  Text(
                    '餐桌上的备注　${(latestItem == null ? meal.note : latestItem!.note) ?? "无"}',
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('采用最新内容，放弃本次修改'),
                  ),
                ],
                if (submitting)
                  TextButton(
                    onPressed: () => setState(() => choose = true),
                    child: const Text('更换目标或另建餐次'),
                  ),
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
                for (final p in picks)
                  ListTile(
                    title: Text(p.dish.name),
                    subtitle: Text(p.note),
                    trailing: meal?.byDish(p.dish.id) == null
                        ? null
                        : const Text('餐桌已有'),
                  ),
                if (duplicate) const Text('请先从已选清单移除重复菜，在餐桌编辑或恢复原菜品。'),
                if (!blocked)
                  FilledButton(
                    onPressed: duplicate && !recheck ? null : save,
                    child: Text(recheck ? '核对原餐次' : label),
                  ),
              ],
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: const Text('取消'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
