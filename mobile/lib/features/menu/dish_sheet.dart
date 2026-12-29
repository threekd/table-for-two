import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/feedback.dart';
import '../../design/recipe_style.dart';
import '../recipes/recipes.dart';
import 'favorites.dart';
import 'selection.dart';

class DishSheet extends StatelessWidget {
  const DishSheet(
    this.dish,
    this.favorites, {
    super.key,
    this.draft,
    this.existing,
    this.onSelection,
    this.onHistory,
    this.failure,
    this.scroll,
  });
  final Dish dish;
  final Favorites favorites;
  final MenuDraft? draft;
  final Widget? existing;
  final VoidCallback? onSelection, onHistory;
  final String? failure;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    final repo = favorites.repository;
    final width = (MediaQuery.sizeOf(context).width * .61).clamp(156.0, 260.0);
    final selected = draft?.contains(dish.id) ?? false;
    final note = draft?.note(dish.id);
    final size = MediaQuery.sizeOf(context);
    final hasPhoto = dish.cover != null && dish.cutout == null;
    final picture = DishPicture(
      name: dish.name,
      ingredients: dish.ingredients,
      width: width,
      fetch: repo.thumbnail,
      cover: dish.cover,
      cutout: dish.cutout,
    );
    return SheetFrame(
      header: SizedBox(
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: s.muted.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: '关闭',
                icon: const PenIcon('close', Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        controller: scroll,
        shrinkWrap: true,
        children: [
          Center(
            child: Semantics(
              button: true,
              label: '放大查看${dish.name}',
              child: GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => _PhotoPage(dish, repo)),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: size.height * .28),
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: hasPhoto ? 10 : 0),
                        child: picture,
                      ),
                      if (s.painted && hasPhoto) const Tape(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Stack(
                    children: [
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 160,
                            height: 9,
                            decoration: BoxDecoration(
                              color: s.marker,
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                        ),
                      ),
                      Text(dish.name, style: s.heading(26)),
                    ],
                  ),
                ),
              ),
              FavoriteButton(favorites, dish),
            ],
          ),
          if (dish.ingredients.isNotEmpty)
            _Expandable(dish.ingredients.join(' · '), 2),
          if (dish.category != null || dish.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Labels(dish),
            ),
          if (dish.summary?.trim().isNotEmpty == true)
            _Expandable(dish.summary!, 4),
          if (note != null && note.trim().isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Swash(color: s.marker, child: Text('本次备注　$note')),
            ),
          const SizedBox(height: 10),
          const PaperRule(),
          if (failure != null)
            Notice('$failure · 重试', () => Navigator.pop(context, true)),
          if (onHistory != null || !dish.simple)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: onHistory == null
                  ? const PenIcon('book', Icons.menu_book_outlined)
                  : const PenIcon('journal', Icons.history),
              title: Text(
                onHistory != null
                    ? '查看本菜食记'
                    : dish.hasSteps
                    ? '查看菜谱'
                    : '菜谱待完善',
                style: s.heading(18),
              ),
              trailing: const PenIcon('right', Icons.chevron_right, size: 19),
              onTap: onHistory ?? () => Navigator.pop(context, true),
            ),
        ],
      ),
      footer: draft == null
          ? null
          : existing ??
                FilledButton.icon(
                  style: selected
                      ? FilledButton.styleFrom(
                          backgroundColor: s.accent,
                          foregroundColor: s.ink,
                        )
                      : null,
                  icon: Icon(
                    selected ? Icons.check : Icons.add,
                    color: selected ? const Color(0xffd74231) : null,
                  ),
                  label: Text(selected ? '取消选择' : '选这道菜'),
                  onPressed: onSelection,
                ),
    );
  }
}

class _Labels extends StatefulWidget {
  const _Labels(this.dish);
  final Dish dish;
  @override
  State<_Labels> createState() => _LabelsState();
}

class _LabelsState extends State<_Labels> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context), d = widget.dish;
    final labels = <String>{?d.category, ...d.tags}.toList();
    return Wrap(
      spacing: 7,
      runSpacing: 6,
      children: [
        for (final label in labels.take(expanded ? labels.length : 6))
          DecoratedBox(
            decoration: ShapeDecoration(
              color: label == d.category
                  ? (s.painted ? const Color(0xffffdfc1) : s.accent)
                  : null,
              shape: StadiumBorder(
                side: label == d.category
                    ? BorderSide.none
                    : BorderSide(color: s.rule, width: .8),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(label, style: s.heading(15)),
            ),
          ),
        if (labels.length > 6)
          TextButton(
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(expanded ? '收起标签' : '全部标签'),
          ),
      ],
    );
  }
}

class _Expandable extends StatefulWidget {
  const _Expandable(this.text, this.lines);
  final String text;
  final int lines;
  @override
  State<_Expandable> createState() => _ExpandableState();
}

class _ExpandableState extends State<_Expandable> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: LayoutBuilder(
      builder: (context, bounds) {
        final style = DefaultTextStyle.of(context).style.copyWith(
          color: RecipeStyle.of(context).ink,
          fontSize: 15,
          height: 1.5,
        );
        final measure = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          maxLines: widget.lines,
        )..layout(maxWidth: bounds.maxWidth);
        final over = measure.didExceedMaxLines;
        measure.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: expanded ? null : widget.lines,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
            if (over)
              TextButton(
                onPressed: () => setState(() => expanded = !expanded),
                child: Text(expanded ? '收起' : '展开'),
              ),
          ],
        );
      },
    ),
  );
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage(this.dish, this.repo);
  final Dish dish;
  final RecipeRepository repo;
  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  final zoom = TransformationController();
  bool visible = true;
  String? get id => widget.dish.cover ?? widget.dish.cutout;
  late Future<Uint8List>? photo = id == null
      ? null
      : widget.repo.image(id!, original: true);
  Offset point = Offset.zero;
  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dish;
    return Scaffold(
      backgroundColor: const Color(0xff1c110d),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Dismissible(
            key: ValueKey(d.id),
            direction: DismissDirection.down,
            confirmDismiss: (_) async {
              if (zoom.value.getMaxScaleOnAxis() <= 1.01) {
                Navigator.pop(context);
              }
              return false;
            },
            child: GestureDetector(
              onTap: () => setState(() => visible = !visible),
              onDoubleTapDown: (e) => point = e.localPosition,
              onDoubleTap: () =>
                  zoom.value = zoom.value.getMaxScaleOnAxis() > 1.01
                  ? Matrix4.identity()
                  : (Matrix4.identity()
                      ..setEntry(0, 0, 2)
                      ..setEntry(1, 1, 2)
                      ..setEntry(0, 3, -point.dx)
                      ..setEntry(1, 3, -point.dy)),
              child: InteractiveViewer(
                transformationController: zoom,
                maxScale: id == null ? 2 : 5,
                child: Center(
                  child: photo == null
                      ? SizedBox(
                          width: MediaQuery.sizeOf(context).width,
                          child: FoodArt(
                            dishArt(d.name, d.ingredients),
                            large: true,
                          ),
                        )
                      : FutureBuilder<Uint8List>(
                          future: photo,
                          builder: (_, snap) {
                            Widget retry() => TextButton(
                              onPressed: () => setState(
                                () => photo = widget.repo.image(
                                  id!,
                                  original: true,
                                ),
                              ),
                              child: const Text(
                                '图片加载失败，点此重试',
                                style: TextStyle(color: Colors.white),
                              ),
                            );
                            if (snap.hasError) return retry();
                            if (!snap.hasData) {
                              return const CircularProgressIndicator(
                                color: Colors.white,
                              );
                            }
                            return Image.memory(
                              snap.data!,
                              fit: BoxFit.contain,
                              cacheWidth: 2400,
                              errorBuilder: (_, _, _) => retry(),
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
          if (visible)
            SafeArea(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton(
                      tooltip: '关闭大图',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      d.name,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: RecipeStyle.of(context)
                          .heading(22)
                          .copyWith(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
