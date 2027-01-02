import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'meal_fields.dart';
import 'table_controls.dart';

import 'package:material_ui/material_ui.dart';

import '../../design/feedback.dart';
import '../../design/recipe_style.dart';
import '../../design/dish_picture.dart';
import '../recipes/recipes.dart';
import '../account/account_api.dart';
import 'meals.dart';
import 'draft_changes.dart';
import '../menu/selection.dart';

enum ActionType { submit, meal, item, abandon }

Future<Meal?> editPlan(
  BuildContext context,
  MealTable table,
  ActionType action, {
  Meal? meal,
  MealItem? item,
  bool focusNote = false,
}) => action == ActionType.abandon
    ? showDialog<Meal>(
        context: context,
        builder: (_) => PlanEditor(table: table, action: action, meal: meal),
      )
    : showModalBottomSheet<Meal>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        showDragHandle: false,
        useSafeArea: true,
        builder: (_) => PlanEditor(
          table: table,
          action: action,
          meal: meal,
          item: item,
          focusNote: focusNote,
        ),
      );

String? _text(String s) => s.trim().isEmpty ? null : s.trim();

class PlanEditor extends StatefulWidget {
  const PlanEditor({
    super.key,
    required this.table,
    required this.action,
    this.meal,
    this.item,
    this.focusNote = false,
  });
  final MealTable table;
  final bool focusNote;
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
  late Meal? base = widget.meal;
  late final initialKind =
      widget.meal?.kind ??
      suggestedKind(
        table.api.session.profile['household']?['timezone'],
        includeLateNight: !submitting,
      );
  late String kind = initialKind;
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
  late final String? draftNote = submitting
      ? _text(table.draft.mealNote)
      : null;
  DraftChanges get plan =>
      DraftChanges(picks, base, restore, replace, mealNote: draftNote);
  bool preview = true;

  bool loading = false,
      comparing = false,
      saving = false,
      blocked = false,
      recheck = false;
  String? error;
  Creation? get pending => submitting ? table.pending : null;
  MealItem? get latestItem => base?.byDish(widget.item?.dishId ?? '');

  bool get dirty =>
      pending == null &&
      (comparing ||
          (widget.action == ActionType.meal &&
              (kind != initialKind ||
                  (day != null &&
                      day != (widget.meal?.date ?? table.today)))) ||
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
    expandedName = widget.meal?.custom != null;
    if (submitting && pending == null) load();
  }

  @override
  void dispose() {
    name.dispose();
    note.dispose();
    super.dispose();
  }

  // A date and kind identify the destination. Keep the active table when
  // legacy data contains multiple meals of the same kind on the same day.
  Future<void> load({String? date, String? type, bool refresh = false}) async {
    if (loading) return;
    final target = table.target ?? table.current;
    final initial = date == null && type == null && !refresh;
    final requested = initial
        ? (target?.active == true ? target?.date : null)
        : date ?? day;
    setState(() {
      loading = true;
      error = null;
      blocked = false;
      restore.clear();
      replace.clear();
      sent = null;
      base = null;
      preview = true;
      if (type != null) kind = type;
    });
    try {
      if (initial || refresh || requested != day) {
        final page = await table.api.list(
          active: true,
          day: requested ?? 'today',
        );
        if (!mounted) return;
        table.today = page.today;
        day = requested ?? page.today;
        choices = inMealOrder(
          page.meals.where((m) => m.active && m.date == day),
        );
      }
      final preferred = choices.where((m) => m.id == target?.id).firstOrNull;
      if (initial) {
        kind =
            preferred?.kind ??
            (choices.any((m) => m.kind == initialKind) || choices.isEmpty
                ? initialKind
                : choices.last.kind);
      }
      final match = preferred?.kind == kind
          ? preferred
          : choices.where((m) => m.kind == kind).lastOrNull;
      if (match == null) return;
      final result = await table.api.get(match.id);
      if (!mounted) return;
      if (!result.active || result.date != day || result.kind != kind) {
        throw const AccountError('餐次已变化，请重新核对', 409);
      }
      base = result;
    } catch (e) {
      if (!mounted) return;
      if (e is AccountError && e.status == 401) {
        await table.expired();
        return;
      }
      error = '无法确认当前餐次，请重新加载';
      blocked = true;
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
      if (submitting || kind != widget.meal!.kind) 'kind': kind,
      if (day != null && (submitting || day != widget.meal!.date))
        'meal_date': day,
      if (submitting || _text(name.text) != widget.meal!.custom)
        'name': _text(name.text),
      if (submitting || _text(note.text) != widget.meal!.note)
        'note': submitting ? draftNote : _text(note.text),
      if (submitting) 'items': add,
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
          submittedNote: draftNote,
        );
        if (mounted) Navigator.pop(context, fresh);
        return;
      }
      if (submitting) {
        restore.clear();
        replace.clear();
        sent = null;
        if (fresh.date != day || fresh.kind != kind) {
          blocked = true;
          error = '餐次日期或类型已变更，请重新核对';
          return;
        }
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
        error = action == ActionType.item
            ? '餐次已更新，请核对后再确认。'
            : '餐次已更新，请核对后再确认。\n当前内容　$latest';
        if (action == ActionType.abandon) {
          reviewRemoval = true;
          final added = fresh.items
              .where((i) => original.byDish(i.dishId) == null)
              .map((i) => i.name);
          removalDelta =
              '计划 ${original.count} 道 → ${fresh.count} 道\n${added.isEmpty ? "请重新核对最新菜品及备注" : "新增了${added.join("、")}"}';
          error = null;
        }
        if (action == ActionType.item && i == null) {
          blocked = true;
          error = '该菜已移除，请保留备注后返回餐桌';
        }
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
          error = submitting ? '该餐次已放弃，已保留未提交的菜' : '这顿饭已放弃，可复制备注后返回';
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
    final attemptedDay = pending?.body['meal_date'] as String? ?? day;
    final attemptedKind = pending?.body['kind'] as String? ?? kind;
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
          submittedNote: intent.body['note'] as String?,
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
          if (!sent!.hasChanges || sent!.tooLong) return;
        }
        final data = changes();
        final result = await table.write(
          () => table.api.patch(original, data),
          show: submitting,
          submitted: submitting ? submitted : null,
          submittedNote: draftNote,
        );
        if (mounted) Navigator.pop(context, result);
      }
    } catch (e) {
      if (!mounted) return;
      final problem = e is AccountError ? e : null;
      final uncertain = problem?.status == null || problem!.status! >= 500;
      if (original == null) {
        if (!uncertain) table.pending = null;
        if (problem?.code == 'meal_exists') {
          day = attemptedDay;
          kind = attemptedKind;
          await load(refresh: true);
          if (mounted && !blocked) error = '这顿饭已有人点菜，请核对后确认';
          return;
        }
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
    final picked = await pickMealDate(
      context,
      last,
      day == null ? last : DateTime.parse(day!),
    );
    if (picked != null && mounted) {
      final date = picked.toIso8601String().substring(0, 10);
      if (submitting) {
        if (date != day) await load(date: date);
      } else {
        setState(() => day = date);
      }
    }
  }

  bool expandedName = false;
  bool reviewRemoval = false;
  String? removalDelta;
  void redraw() => setState(() {});
  Widget previewRows(Meal m) {
    final hidden = m.items.where((i) => i.skipped).map((i) => i.name);
    return Padding(
      padding: const EdgeInsets.only(left: 24, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (m.items.isEmpty) const Text('还没有菜'),
          for (final i in m.items.where((i) => !i.skipped))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  DishPicture(
                    name: i.name,
                    width: 37,
                    cover: i.cover,
                    cutout: i.cutout,
                    fetch: photos.thumbnail,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      i.name,
                      style: RecipeStyle.of(context).heading(16),
                    ),
                  ),
                  if (i.note != null)
                    Flexible(
                      child: Text(
                        i.note!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: RecipeStyle.of(context).muted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (hidden.isNotEmpty)
            Text(
              '本次不做（${hidden.length}） · ${hidden.join("、")}',
              style: TextStyle(
                color: RecipeStyle.of(context).muted,
                fontSize: 13,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> fields() {
    final selected = base;
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const PenIcon('calendar', Icons.calendar_month_outlined),
        title: Text(mealDay(day ?? table.today!, table.today)),
        trailing: const Icon(Icons.expand_more),
        onTap: datePicker,
      ),
      const PaperRule(),
      KindPicker(kind, (k) {
        if (k == kind) return;
        if (submitting) {
          load(type: k);
        } else {
          setState(() => kind = k);
        }
      }, compact: submitting),
      if (submitting && selected != null) ...[
        const PaperRule(),
        InkWell(
          onTap: () => setState(() => preview = !preview),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selected.name,
                    style: RecipeStyle.of(context).heading(17),
                  ),
                ),
                Text('已有 ${selected.count} 道'),
                Icon(preview ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          ),
        ),
        if (preview) previewRows(selected),
      ],
      if (!submitting) ...[
        const PaperRule(),
        const Padding(
          padding: EdgeInsets.only(top: 9),
          child: Row(
            children: [
              PenIcon('edit', Icons.edit_outlined, size: 18),
              SizedBox(width: 8),
              Text('整餐备注'),
            ],
          ),
        ),
        MealInput(note, redraw, focus: widget.focusNote),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('自定义餐次名称'),
          trailing: Icon(expandedName ? Icons.expand_less : Icons.expand_more),
          onTap: () => setState(() => expandedName = !expandedName),
        ),
        if (expandedName)
          MealInput(name, redraw, short: true, hint: mealKinds[kind]),
      ],
    ];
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
    final noChange = selected != null && !diff.hasChanges;

    final label = recheck
        ? '核对原餐次'
        : noChange
        ? '查看餐桌'
        : '确认';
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
        body: AbsorbPointer(
          absorbing: saving,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (loading)
                  const DelayedBar()
                else if (blocked)
                  TextButton(
                    onPressed: () {
                      blocked = false;
                      base = null;
                      load(refresh: day != null);
                    },
                    child: const Text('重新加载'),
                  )
                else if (!recheck) ...[
                  ...fields(),
                  const PaperRule(),
                  const SizedBox(height: 10),
                  Text(
                    '本次已选 ${picks.length} 道菜',
                    style: RecipeStyle.of(context).heading(19),
                  ),
                  for (final p in picks) draftRow(p),
                  if (diff.tooLong) const Text('合并后的整餐备注超过 2000 字，请返回已选清单精简。'),
                  if (diff.submitted.length < picks.length)
                    Text(
                      '未提交的 ${picks.length - diff.submitted.length} 道会留在已选清单，已有菜品默认跳过。',
                    ),
                ],
              ],
            ),
          ),
        ),
        footer: loading || blocked || diff.tooLong && !recheck
            ? null
            : FilledButton(
                onPressed: saving
                    ? null
                    : () async {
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
                child: saving
                    ? PendingAction(
                        label,
                        operation: recheck ? "正在核对…" : "正在加入餐桌…",
                      )
                    : Text(label),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meal = base;
    if (submitting && pending == null) return submission(context);

    final unresolved = pending;
    final item = widget.item;
    final style = RecipeStyle.of(context);
    final editing = action == ActionType.meal;
    final busy = saving || loading;
    if (action == ActionType.abandon) {
      final m = meal!;
      return PopScope(
        canPop: !saving,
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: SingleChildScrollView(
            child: NotePaper(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    reviewRemoval ? '餐桌刚刚有更新' : '放弃这顿饭？',
                    style: style.heading(23),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${m.date == table.today ? "今天" : m.date} · ${m.name}',
                    style: style.heading(18),
                  ),
                  if (reviewRemoval)
                    Text(removalDelta!, textAlign: TextAlign.center)
                  else ...[
                    if (m.items.isNotEmpty)
                      Text(
                        '计划 ${m.count} 道 · 本次不做 ${m.items.length - m.count} 道',
                      ),
                    Text(
                      m.items.isEmpty
                          ? '这顿饭还没有选菜，放弃后将从双方餐桌中移除。'
                          : '双方餐桌都会移除这顿饭，不会生成食记。',
                      textAlign: TextAlign.center,
                    ),
                  ],
                  if (error != null) Text(error!),
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        autofocus: true,
                        onPressed: busy ? null : leave,
                        child: Text(reviewRemoval ? '返回餐桌' : '保留餐次'),
                      ),
                      if (!blocked)
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: reviewRemoval || recheck
                                ? style.ink
                                : const Color(0xffae3e2c),
                          ),
                          onPressed: busy
                              ? null
                              : reviewRemoval
                              ? () => setState(() => reviewRemoval = false)
                              : save,
                          child: Text(
                            reviewRemoval || recheck ? '重新核对' : '确认放弃',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final title = item != null
        ? (comparing ? '口味备注有更新' : '口味备注')
        : editing
        ? '编辑餐次'
        : '加入餐桌';
    final label = recheck
        ? '核对原餐次'
        : item != null
        ? (comparing
              ? '使用我的备注'
              : item.skipped
              ? '恢复这道菜'
              : '保存备注')
        : editing
        ? '保存修改'
        : '确认';
    return PopScope(
      canPop: !saving && !dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leave();
      },
      child: SheetFrame(
        header: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              color: style.rule,
              margin: const EdgeInsets.only(top: 9),
            ),
            Row(
              children: [
                const SizedBox(width: 48),
                Expanded(child: PaperTitle(title)),
                IconButton(
                  tooltip: '关闭',
                  onPressed: saving ? null : leave,
                  icon: const PenIcon('close', Icons.close),
                ),
              ],
            ),
          ],
        ),
        body: SingleChildScrollView(
          child: AbsorbPointer(
            absorbing: busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (loading) const DelayedBar(),
                if (unresolved != null) ...[
                  const Center(child: Brand(face: 6, width: 80)),
                  const Center(child: PaperTitle('正在等待确认')),
                  Text(
                    '上次创建结果未知，按原清单核对。\n${unresolved.body["meal_date"] ?? "提交当天"} · ${unresolved.body["name"] ?? mealKinds[unresolved.body["kind"]]} · ${unresolved.submitted.length} 道',
                  ),
                  FilledButton(onPressed: save, child: const Text('用原请求核对')),
                ] else if (blocked && meal == null)
                  TextButton(
                    onPressed: () {
                      blocked = false;
                      load(refresh: day != null);
                    },
                    child: const Text('重新加载'),
                  )
                else if (!loading) ...[
                  if (item != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: DishPicture(
                        name: item.name,
                        width: 62,
                        cover: item.cover,
                        cutout: item.cutout,
                        fetch: photos.thumbnail,
                      ),
                      title: Text(item.name, style: style.heading(19)),
                      subtitle: meal?.date == table.today
                          ? null
                          : Text(meal!.label),
                    ),
                  if (comparing) ...[
                    Text('餐桌上的最新备注', style: style.heading(17)),
                    Text(
                      (item == null ? meal?.note : latestItem?.note) ?? '无备注',
                    ),
                    const PaperRule(),
                    const Text('我刚写的'),
                  ],
                  if (item != null) ...[
                    if (item.skipped) const Text('保存后将同步恢复到双方餐桌。'),
                    MealInput(
                      note,
                      redraw,
                      focus: !item.skipped,
                      hint: '比如少放糖、微辣、不放香菜……',
                    ),
                  ] else if (table.today != null)
                    ...fields(),
                  if (blocked && note.text.isNotEmpty)
                    TextButton(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: note.text)),
                      child: const Text('复制备注'),
                    ),
                  if (comparing)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(item == null ? '采用最新内容，放弃本次修改' : '保留餐桌上的备注'),
                    ),
                ],
              ],
            ),
          ),
        ),
        footer: unresolved != null || blocked || loading
            ? null
            : FilledButton(
                onPressed:
                    saving ||
                        (!recheck && (editing || item != null) && changesEmpty)
                    ? null
                    : save,
                child: saving
                    ? PendingAction(label, operation: "正在保存…")
                    : Text(label),
              ),
      ),
    );
  }

  bool get changesEmpty => widget.item != null
      ? !widget.item!.skipped && _text(note.text) == widget.item!.note
      : changes().isEmpty;
}
