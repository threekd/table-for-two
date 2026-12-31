import 'package:material_ui/material_ui.dart';

import '../../design/feedback.dart';
import '../../design/recipe_style.dart';
import 'recipes.dart';

class RecipeTags extends StatefulWidget {
  const RecipeTags({
    super.key,
    required this.recipes,
    required this.selected,
    required this.onChanged,
  });

  final List<Dish> recipes;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  State<RecipeTags> createState() => _RecipeTagsState();
}

class _RecipeTagsState extends State<RecipeTags> {
  final active = GlobalKey();
  late Map<String, String> tags;

  void collect() {
    final counts = <String, int>{};
    final positions = <String, int>{};
    final labels = <String, String>{};
    for (final dish in widget.recipes) {
      labels.addAll(dish.tagNames);
      positions.addAll(dish.tagPositions);
      for (final id in dish.tagIds) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    final keys = labels.keys.toList()
      ..sort((a, b) {
        final saved = (positions[a] ?? 0x7fffffff).compareTo(
          positions[b] ?? 0x7fffffff,
        );
        if (saved != 0) return saved;
        final order = counts[b]!.compareTo(counts[a]!);
        return order == 0 ? a.compareTo(b) : order;
      });
    tags = {for (final id in keys) id: labels[id]!};
  }

  void reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final ctx = active.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5);
  });

  @override
  void initState() {
    super.initState();
    collect();
    reveal();
  }

  @override
  void didUpdateWidget(RecipeTags old) {
    super.didUpdateWidget(old);
    if (old.recipes != widget.recipes) collect();
    if (old.selected != widget.selected) reveal();
  }

  Future<void> expand() async {
    FocusScope.of(context).unfocus();
    final pending = {...widget.selected};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final style = RecipeStyle.of(ctx);
          final matches = widget.recipes
              .where((d) => d.tagIds.containsAll(pending))
              .toList();
          final possible = matches.expand((d) => d.tagIds).toSet();
          return SheetFrame(
            header: const SheetTitle('按标签筛选'),
            body: SingleChildScrollView(
              child: LayoutBuilder(
                builder: (ctx, box) {
                  final columns =
                      (box.maxWidth /
                              (MediaQuery.textScalerOf(ctx).scale(16) * 3 + 46))
                          .floor()
                          .clamp(1, 5);
                  final width = (box.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final entry in tags.entries)
                        SizedBox(
                          width: width,
                          child: FilterChip(
                            label: Text(
                              entry.value,
                              style: style.heading(16),
                              textAlign: TextAlign.center,
                            ),
                            selected: pending.contains(entry.key),
                            selectedColor: style.accent,
                            onSelected:
                                !pending.contains(entry.key) &&
                                    !possible.contains(entry.key)
                                ? null
                                : (on) => update(() {
                                    if (on) {
                                      pending.add(entry.key);
                                    } else {
                                      pending.remove(entry.key);
                                    }
                                  }),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            footer: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PaperRule(),
                const SizedBox(height: 8),
                const Text('多选时，菜谱需同时符合所选标签'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => update(pending.clear),
                      child: const Text('重置'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, pending),
                        child: Text('查看 ${matches.length} 道菜谱'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted && result != null) {
      widget.onChanged(result.intersection(tags.keys.toSet()));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty && widget.selected.isEmpty) return const SizedBox.shrink();
    final style = RecipeStyle.of(context);
    Widget tab(String? id, String label) {
      final selected = id == null
          ? widget.selected.isEmpty
          : widget.selected.contains(id);
      return Semantics(
        key: id == widget.selected.firstOrNull ? active : ValueKey(id),
        selected: selected,
        button: true,
        child: InkWell(
          onTap: () => widget.onChanged(id == null ? {} : {id}),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(
              child: Swash(
                horizontalPadding: 8,
                color: !selected
                    ? Colors.transparent
                    : style.painted
                    ? const Color(0x999fbc72)
                    : style.marker,
                underline: true,
                child: Text(label, style: style.heading(17)),
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: style.rule.withValues(alpha: .35),
            width: .7,
          ),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 10),
          Expanded(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0, .035, .955, 1],
              ).createShader(rect),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    tab(null, '全部'),
                    for (final entry in tags.entries)
                      tab(entry.key, entry.value),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '展开菜谱标签',
            onPressed: expand,
            icon: Badge(
              isLabelVisible: widget.selected.length > 1,
              label: Text('${widget.selected.length}'),
              child: const Icon(Icons.expand_more),
            ),
          ),
        ],
      ),
    );
  }
}
