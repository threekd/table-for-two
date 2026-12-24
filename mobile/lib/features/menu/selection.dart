import 'package:material_ui/material_ui.dart';

import '../recipes/recipes.dart';

class Pick {
  Pick(this.dish);
  final Dish dish;
  String note = '';
}

/// One draft per signed-in menu. It deliberately has no persistence or network layer.
class MenuDraft extends ChangeNotifier {
  final _items = <String, Pick>{};
  int get length => _items.length;
  List<Pick> get picks => List.unmodifiable(_items.values);
  void removeSubmitted(Map<String, String> submitted) {
    _items.removeWhere((id, pick) => submitted[id] == pick.note);
    notifyListeners();
  }

  bool contains(String id) => _items.containsKey(id);
  String? note(String id) => _items[id]?.note;
  void toggle(Dish dish) {
    if (_items.remove(dish.id) == null) _items[dish.id] = Pick(dish);
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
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
        onPressed: () => draft.toggle(dish),
        icon: Container(
          width: 35,
          height: 35,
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
            size: 27,
          ),
        ),
      );
    },
  );
}

class DraftBar extends StatelessWidget {
  const DraftBar(this.draft, {super.key});
  final MenuDraft draft;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      if (draft.length == 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: const Icon(Icons.list_alt),
            label: Text('已选 ${draft.length} 道菜'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (sheet) => Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(sheet).bottom,
                ),
                child: ListenableBuilder(
                  listenable: draft,
                  builder: (context, _) => ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('已选 ${draft.length} 道菜')),
                          TextButton(
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('清空已选菜品和备注？'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('保留'),
                                    ),
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('确认清空'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true && sheet.mounted) {
                                draft.clear();
                                Navigator.pop(sheet);
                              }
                            },
                            child: const Text('清空'),
                          ),
                          IconButton(
                            tooltip: '收起清单',
                            onPressed: () => Navigator.pop(sheet),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      for (final p in draft._items.values)
                        Padding(
                          key: ValueKey(p.dish.id),
                          padding: const EdgeInsets.only(top: 16),
                          child: TextFormField(
                            initialValue: p.note,
                            maxLength: 2000,
                            maxLines: 3,
                            minLines: 1,
                            decoration: InputDecoration(
                              labelText: p.dish.name,
                              hintText: '逐菜备注',
                              counterText: '',
                              suffixIcon: IconButton(
                                tooltip: '移除${p.dish.name}',
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: () {
                                  draft.toggle(p.dish);
                                  if (draft.length == 0) Navigator.pop(sheet);
                                },
                              ),
                            ),
                            onChanged: (value) => p.note = value,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
