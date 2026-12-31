import 'package:material_ui/material_ui.dart';

import '../../design/tag_filter.dart';
import '../../design/recipe_style.dart';
import 'recipes.dart';

class RecipeTags extends StatefulWidget {
  const RecipeTags({
    super.key,
    required this.recipes,
    this.searchResults,
    required this.selected,
    required this.onChanged,
  });

  final List<Dish> recipes;
  final List<Dish>? searchResults;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  State<RecipeTags> createState() => _RecipeTagsState();
}

class _RecipeTagsState extends State<RecipeTags> {
  final tabKeys = <String?, GlobalKey>{};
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
    tabKeys.removeWhere((id, _) => id != null && !labels.containsKey(id));
    tags = {for (final id in keys) id: labels[id]!};
  }

  void reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final ctx = tabKeys[widget.selected.firstOrNull]?.currentContext;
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
    final candidates = widget.searchResults ?? widget.recipes;
    final result = await showTagFilter(
      context: context,
      tags: tags,
      selected: widget.selected,
      match: (pending) {
        final matches = candidates
            .where((d) => d.tagIds.containsAll(pending))
            .toList();
        return (
          action: '查看 ${matches.length} 道菜谱',
          available: matches.expand((d) => d.tagIds).toSet(),
        );
      },
    );
    if (mounted && result != null) {
      widget.onChanged(result.intersection(tags.keys.toSet()));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty && widget.selected.isEmpty) return const SizedBox.shrink();
    Widget tab(String? id, String label) {
      final selected = id == null
          ? widget.selected.isEmpty
          : widget.selected.contains(id);
      return FilterTag(
        key: tabKeys.putIfAbsent(id, GlobalKey.new),
        name: label,
        selected: selected,
        underline: true,
        onTap: () => widget.onChanged(id == null ? {} : {id}),
      );
    }

    return Row(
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
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                spacing: 12,
                children: [
                  tab(null, '全部'),
                  for (final entry in tags.entries) tab(entry.key, entry.value),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '展开菜谱标签',
          style: IconButton.styleFrom(
            overlayColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
          ),
          onPressed: expand,
          icon: const PenIcon('down', Icons.expand_more, size: 20),
        ),
      ],
    );
  }
}
