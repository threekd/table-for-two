import 'dart:async';

import '../../design/recipe_style.dart';
import '../../design/feedback.dart';

import 'package:material_ui/material_ui.dart';

import '../recipes/recipes.dart';
import '../../design/dish_picture.dart';

class Pick {
  Pick(this.dish);
  final Dish dish;
  String note = '';
}

/// One draft per signed-in menu. It deliberately has no persistence or network layer.
class MenuDraft extends ChangeNotifier {
  Set<String>? _available;
  bool invalid(Pick p) => _available?.contains(p.dish.id) == false;
  bool get blocked => picks.any(invalid);
  void reconcile(List<Dish> dishes) {
    _available = dishes.map((d) => d.id).toSet();
    if (length > 0) notifyListeners();
  }

  String mealNote = '';
  final _items = <String, Pick>{};
  int get length => _items.length;
  List<Pick> get picks => List.unmodifiable(_items.values);
  void removeSubmitted(Map<String, String> submitted, String? sentNote) {
    if (mealNote.trim() == sentNote) mealNote = '';
    _items.removeWhere((id, pick) => submitted[id] == pick.note);
    notifyListeners();
  }

  bool contains(String id) => _items.containsKey(id);
  String? note(String id) => _items[id]?.note;
  void toggle(Dish dish) {
    if (_items.remove(dish.id) == null) _items[dish.id] = Pick(dish);
    if (_items.isEmpty) mealNote = '';
    notifyListeners();
  }

  void restore(Pick pick, int at, {String mealNote = ''}) {
    if (_items.isEmpty) this.mealNote = mealNote;
    if (contains(pick.dish.id)) return;
    final entries = _items.entries.toList()
      ..insert(at.clamp(0, length), MapEntry(pick.dish.id, pick));
    _items
      ..clear()
      ..addEntries(entries);
    notifyListeners();
  }

  void clear() {
    _items.clear();
    mealNote = '';
    notifyListeners();
  }
}

void togglePick(BuildContext context, MenuDraft draft, Dish dish) {
  final old = draft.picks;
  final at = old.indexWhere((p) => p.dish.id == dish.id);
  final messenger = ScaffoldMessenger.of(context);
  messenger.removeCurrentSnackBar();
  final mealNote = draft.mealNote;
  draft.toggle(dish);
  if (at < 0 || (old[at].note.isEmpty && mealNote == draft.mealNote)) return;
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 5),
      content: Text('已移除${dish.name}和备注'),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () {
          if (context.mounted) draft.restore(old[at], at, mealNote: mealNote);
        },
      ),
    ),
  );
}

class PickButton extends StatelessWidget {
  final MenuDraft draft;
  final Dish dish;
  const PickButton(this.draft, this.dish, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final picked = draft.contains(dish.id);
      return IconButton(
        isSelected: picked,
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        tooltip: picked ? '移除${dish.name}' : '选择${dish.name}',
        onPressed: () => togglePick(context, draft, dish),
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          transitionBuilder: (child, animation) =>
              ScaleTransition(scale: animation, child: child),
          child: Container(
            key: ValueKey(picked),
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: picked ? const Color(0xffdf4738) : null,
              border: picked
                  ? null
                  : Border.all(
                      color: Theme.of(context).colorScheme.onSurface,
                      width: 2,
                    ),
            ),
            child: Icon(
              picked ? Icons.check_rounded : Icons.add_rounded,
              color: picked ? Colors.white : null,
              size: 23,
            ),
          ),
        ),
      );
    },
  );
}

void showPicks(
  BuildContext context,
  MenuDraft draft,
  ImageLoader? fetch,
  VoidCallback submit,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _Picks(draft, fetch, submit),
  );
}

class DraftBar extends StatelessWidget {
  const DraftBar(this.draft, {super.key, this.submit, this.fetch});
  final VoidCallback? submit;
  final ImageLoader? fetch;
  final MenuDraft draft;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      if (draft.length == 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Material(
          color: RecipeStyle.of(context).ink,
          borderRadius: BorderRadius.circular(30),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.expand_less),
                  label: Text('已选 ${draft.length} 道菜'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,

                    builder: (sheet) => _Picks(draft, fetch, submit),
                  ),
                ),
              ),
              if (submit != null)
                const SizedBox(
                  height: 22,
                  child: VerticalDivider(color: Colors.white38, width: 1),
                ),
              if (submit != null)
                Expanded(
                  child: TextButton.icon(
                    onPressed: draft.blocked
                        ? () => showPicks(context, draft, fetch, submit!)
                        : submit,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                    ),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward),
                    label: Text(draft.blocked ? '核对清单' : '加入餐桌'),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Picks extends StatefulWidget {
  const _Picks(this.draft, this.fetch, this.submit);
  final MenuDraft draft;
  final ImageLoader? fetch;
  final VoidCallback? submit;
  @override
  State<_Picks> createState() => _PicksState();
}

class _PicksState extends State<_Picks> {
  Timer? timer;
  List<(Pick, int)> removedBatch = [];
  String removedNote = '';
  void clearInvalid() {
    removedNote = draft.mealNote;
    timer?.cancel();
    removedBatch = [
      for (final e in draft.picks.indexed)
        if (draft.invalid(e.$2)) (e.$2, e.$1),
    ];
    for (final e in removedBatch) {
      draft.toggle(e.$1.dish);
    }
    setState(() => removed = null);
    timer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => removedBatch = []);
    });
  }

  Pick? removed;
  int at = 0;
  MenuDraft get draft => widget.draft;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void undo() {
    final item = removed;
    if (item == null) return;
    timer?.cancel();
    setState(() => removed = null);
    draft.restore(item, at, mealNote: removedNote);
  }

  void remove(Pick item) {
    timer?.cancel();
    removedBatch = [];
    removedNote = draft.mealNote;
    at = draft.picks.indexOf(item);
    setState(() => removed = item);
    draft.toggle(item.dish);
    timer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      if (draft.length == 0 && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
        return;
      }
      setState(() => removed = null);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) => SheetFrame(
      header: SheetTitle(
        '已选 ${draft.length} 道菜',
        close: '收起清单',
        action: TextButton(
          onPressed: draft.length == 0
              ? null
              : () async {
                  final yes = await confirmNote(
                    context,
                    title: '清空已选菜品？',
                    explanation: '${draft.length} 道菜和备注都会被清空。',
                    keep: '保留',
                    action: '确认清空',
                  );
                  if (yes && context.mounted) {
                    draft.clear();
                    Navigator.pop(context);
                  }
                },
          style: TextButton.styleFrom(foregroundColor: const Color(0xffa43a29)),
          child: const Text('清空'),
        ),
      ),
      body: ListView(
        shrinkWrap: true,
        children: [
          for (final p in draft.picks)
            Column(
              key: ValueKey(p.dish.id),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      if (widget.fetch != null)
                        DishPicture(
                          name: p.dish.name,
                          ingredients: p.dish.ingredients,
                          width: 72,
                          fetch: widget.fetch!,
                          cover: p.dish.cover,
                          cutout: p.dish.cutout,
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.dish.name,
                              style: RecipeStyle.of(context).heading(20),
                            ),
                            if (draft.invalid(p))
                              const Text(
                                '暂不可点，请移除后再提交',
                                style: TextStyle(color: Color(0xffa43a29)),
                              ),
                            TextFormField(
                              initialValue: p.note,
                              minLines: 1,
                              maxLines: 3,
                              maxLength: 2000,
                              style: const TextStyle(fontSize: 14),
                              decoration: InputDecoration(
                                filled: p.note.trim().isNotEmpty,
                                fillColor: RecipeStyle.of(context).marker
                                    .withValues(alpha: .36),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                isDense: true,
                                hintText: '添加备注',
                                counterText: '',
                                border: InputBorder.none,
                                prefixIcon: Icon(Icons.edit_outlined, size: 16),
                                prefixIconConstraints: BoxConstraints(
                                  minWidth: 22,
                                ),
                              ),
                              onChanged: (v) => setState(() => p.note = v),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '移除${p.dish.name}',
                        onPressed: () => remove(p),
                        icon: const Icon(Icons.remove_circle_outline, size: 27),
                      ),
                    ],
                  ),
                ),
                const PaperRule(),
              ],
            ),
          if (draft.length > 0)
            TextFormField(
              key: const ValueKey('meal-note'),
              initialValue: draft.mealNote,
              minLines: 1,
              maxLines: 4,
              maxLength: 2000,
              style: const TextStyle(fontSize: 15),
              decoration: const InputDecoration(
                hintText: '添加整餐备注',
                counterText: '',
                border: InputBorder.none,
                prefixIcon: Icon(Icons.edit_outlined, size: 18),
              ),
              onChanged: (value) => draft.mealNote = value,
            ),
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (removedBatch.isNotEmpty)
            TextButton(
              onPressed: () {
                timer?.cancel();
                for (final e in removedBatch) {
                  draft.restore(e.$1, e.$2, mealNote: removedNote);
                }
                setState(() => removedBatch = []);
              },
              child: Text('已移除 ${removedBatch.length} 道 · 撤销'),
            ),
          if (removed case final item?)
            Material(
              color: RecipeStyle.of(context).accent,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已移除${item.dish.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: RecipeStyle.of(context).ink),
                      ),
                    ),
                    TextButton(onPressed: undo, child: const Text('撤销')),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          if (draft.blocked)
            OutlinedButton(
              onPressed: clearInvalid,
              child: const Text('移除暂不可点的菜品'),
            )
          else if (widget.submit != null && draft.length > 0)
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                widget.submit!();
              },
              child: Text('加入餐桌 · ${draft.length} 道菜'),
            )
          else
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('继续选菜'),
            ),
        ],
      ),
    ),
  );
}
