import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../account/account_api.dart';
import '../meals/meals.dart';
import '../recipes/recipes.dart';

part 'ratings.dart';

class JournalCard {
  JournalCard(Json data)
    : id = data['meal_id'],
      date = data['meal_date'],
      name = data['name'] ?? mealKinds[data['kind']]!,
      cover = data['cover']?['id'],
      kind = data['kind'] ?? 'other',
      count = data['photo_count'] ?? 0,
      diaries = List<Json>.from(data['diaries'] ?? []),
      dishes = rows(data, 'dishes');
  final String id, date, name, kind;
  final int count;
  final List<Json> diaries;
  final String? cover;
  final List<Json> dishes;
}

class Journal {
  Journal(this.table, this.recipes);
  late final ratings = Ratings(this);
  final MealTable table;
  final RecipeRepository recipes;
  Future<Meal> detail(String id) async =>
      Meal((await table.api.request('journal/$id'))['meal']);
  Future<({List<JournalCard> items, String? cursor, int? total})> page({
    String? start,
    String? end,
    String? dish,
    String? cursor,
    Map<String, dynamic> filters = const {},
    void Function(Json)? onPage,
  }) async {
    final path = Uri(
      path: 'journal',
      queryParameters: {
        ...filters,
        'from': ?start,
        'to': ?end,
        'dish_id': ?dish,
        'cursor': ?cursor,
      },
    ).toString();
    final result = await table.api.request(path);
    onPage?.call(result);
    return (
      items: rows(result, 'items').map(JournalCard.new).toList(),
      total: (result['matched'] ?? result['total']) as int?,
      cursor: result['next_cursor'] as String?,
    );
  }

  Future<Memory> memory(String id) async =>
      Memory(await table.api.request('journal/$id'));
  Future<Json> stats(String period, [String? dish]) => table.api.request(
    Uri(
      path: 'journal/stats/summary',
      queryParameters: {'period': period, 'dish_id': ?dish},
    ).toString(),
  );
  Future<Memory> saveMemory(Meal meal, String path, Json data) async => Memory(
    await table.api.request(
      'journal/${meal.id}/$path',
      method: 'PUT',
      data: {'rev': meal.rev, ...data},
    ),
  );
  Future<Meal> backfill(Json data) async => Meal(
    await table.api.request('journal/backfill', method: 'POST', data: data),
  );

  Future<Json> preview(Meal m, Json data) => table.api.request(
    'meals/${m.id}/corrections/preview',
    method: 'POST',
    data: data,
  );
  Future<Meal> save(Meal m, Json data, {required bool photos}) async {
    final path = photos ? 'photos' : 'corrections/commit';
    final saved = await table.write(
      () async => Meal(
        await table.api.request(
          'meals/${m.id}/$path',
          method: photos ? 'PUT' : 'POST',
          data: data,
        ),
      ),
    );
    if (saved == null) throw const AccountError('请重新查看食记');
    return saved;
  }

  String failure(Object e) {
    if (e is AccountError) {
      if (e.status == 401) table.expired();
      return e.message;
    }
    return '连接失败，请重试';
  }
}

Widget photoBadge(String label) => Container(
  decoration: BoxDecoration(
    color: Colors.black54,
    borderRadius: BorderRadius.circular(12),
  ),
  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
  child: Text(label, style: const TextStyle(color: Colors.white)),
);

class Snapshot extends StatefulWidget {
  const Snapshot(this.repo, this.id, {super.key, this.full = false});
  final RecipeRepository repo;
  final String id;
  final bool full;
  @override
  State<Snapshot> createState() => _SnapshotState();
}

class _SnapshotState extends State<Snapshot> {
  late var data = widget.repo.image(widget.id, original: widget.full);
  @override
  void didUpdateWidget(Snapshot old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id ||
        old.repo != widget.repo ||
        old.full != widget.full) {
      data = widget.repo.image(widget.id, original: widget.full);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (ctx, snap) {
      Widget retry() => Center(
        child: IconButton.filledTonal(
          tooltip: widget.full ? '重试原图' : '重试缩略图',
          onPressed: () => setState(
            () => data = widget.repo.image(widget.id, original: widget.full),
          ),
          icon: const Icon(Icons.refresh),
        ),
      );
      if (snap.hasError) return retry();
      if (widget.full && snap.connectionState != ConnectionState.done) {
        return Center(
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Snapshot(widget.repo, widget.id),
          ),
        );
      }
      if (snap.connectionState != ConnectionState.done) {
        return widget.full
            ? const SizedBox.expand()
            : const ColoredBox(color: Color(0xfff3e6df));
      }
      return Image.memory(
        snap.data!,
        fit: widget.full ? BoxFit.contain : BoxFit.cover,
        cacheWidth: widget.full ? 2400 : null,
        errorBuilder: (_, _, _) => retry(),
      );
    },
  );
}

Future<void> showOriginal(
  BuildContext context,
  RecipeRepository repo,
  String id, {
  List<String>? gallery,
  VoidCallback? manage,
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      _Gallery(repo, gallery ?? [id], id, full: true, manage: manage),
);

class Album extends StatelessWidget {
  const Album(
    this.repo,
    this.ids, {
    super.key,
    this.ratio = 4 / 3,
    this.manage,
  });
  final double ratio;
  final VoidCallback? manage;
  final RecipeRepository repo;
  final List<String> ids;
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: ratio,
    child: _Gallery(
      repo,
      ids,
      ids.first,
      manage: manage,
      key: ValueKey(ids.join(',')),
    ),
  );
}

class _Gallery extends StatefulWidget {
  const _Gallery(
    this.repo,
    this.ids,
    this.initial, {
    super.key,
    this.full = false,
    this.manage,
  });
  final RecipeRepository repo;
  final List<String> ids;
  final VoidCallback? manage;
  final String initial;
  final bool full;
  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  late int index = widget.ids.indexOf(widget.initial);
  late final controller = PageController(initialPage: index);
  bool zoomed = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final full = widget.full;
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: controller,
          physics: zoomed ? const NeverScrollableScrollPhysics() : null,
          itemCount: widget.ids.length,
          onPageChanged: (i) => setState(() => index = i),
          itemBuilder: (_, i) {
            final id = widget.ids[i];
            if (!full) {
              return InkWell(
                onTap: () => showOriginal(
                  context,
                  widget.repo,
                  id,
                  gallery: widget.ids,
                  manage: widget.manage,
                ),
                child: Snapshot(widget.repo, id),
              );
            }
            return _Zoom(widget.repo, id, (v) {
              if (i == index && mounted) setState(() => zoomed = v);
            });
          },
        ),
        if (full) ...[
          Align(
            alignment: Alignment.topCenter,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: '关闭原图',
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                if (widget.ids.length > 1)
                  photoBadge('${index + 1} / ${widget.ids.length}'),
                if (widget.manage != null)
                  PopupMenuButton<int>(
                    icon: const Icon(Icons.more_horiz, color: Colors.white),
                    onSelected: (_) {
                      Navigator.pop(context);
                      widget.manage!();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 1, child: Text('管理合照')),
                    ],
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
          ),
          if (widget.ids.length > 1 && widget.ids.length <= 5)
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.ids.length; i++)
                      Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(
                          Icons.circle,
                          size: 8,
                          color: i == index ? Colors.white : Colors.white38,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (!full && widget.ids.length > 1)
          Positioned(
            right: 8,
            bottom: 8,
            child: IgnorePointer(
              child: photoBadge('${index + 1} / ${widget.ids.length}'),
            ),
          ),
      ],
    );
    return full
        ? Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: SafeArea(child: stack),
          )
        : stack;
  }
}

class _Zoom extends StatefulWidget {
  const _Zoom(this.repo, this.id, this.changed);
  final RecipeRepository repo;
  final String id;
  final ValueChanged<bool> changed;
  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> {
  final transform = TransformationController();
  bool get enlarged => transform.value.getMaxScaleOnAxis() > 1.01;
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onVerticalDragEnd: enlarged
        ? null
        : (d) {
            if ((d.primaryVelocity ?? 0) > 300) Navigator.maybePop(context);
          },
    onDoubleTapDown: (d) {
      final p = d.localPosition;
      transform.value = enlarged
          ? Matrix4.identity()
          : (Matrix4.identity()
              ..translateByDouble(-p.dx, -p.dy, 0, 1)
              ..scaleByDouble(2, 2, 1, 1));
      widget.changed(enlarged);
    },
    onDoubleTap: () {},
    child: InteractiveViewer(
      transformationController: transform,
      panEnabled: enlarged,
      maxScale: 5,
      onInteractionEnd: (_) => widget.changed(enlarged),
      child: Stack(
        fit: StackFit.expand,
        children: [Snapshot(widget.repo, widget.id, full: true)],
      ),
    ),
  );
}

class PhotoStrip extends StatelessWidget {
  const PhotoStrip(this.repo, this.ids, {super.key, this.width = 148});
  final RecipeRepository repo;
  final List<String> ids;
  final double width;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 8,
      children: [
        for (final id in ids)
          InkWell(
            onTap: () => showOriginal(context, repo, id),
            child: DishPicture(
              key: ValueKey(id),
              cover: id,
              fetch: repo.thumbnail,
              width: width,
            ),
          ),
      ],
    ),
  );
}

Future<Dish?> chooseDish(
  BuildContext context,
  Journal journal, {
  Set<String> exclude = const {},
}) => Navigator.push<Dish>(
  context,
  MaterialPageRoute(
    builder: (_) =>
        Theme(data: Theme.of(context), child: _DishChoice(journal, exclude)),
  ),
);

Future<List<Dish>?> chooseDishes(
  BuildContext context,
  Journal api,
  Set<String> exclude,
) => Navigator.push<List<Dish>>(
  context,
  MaterialPageRoute(
    builder: (_) => Theme(
      data: Theme.of(context),
      child: _DishChoice(api, exclude, multi: true),
    ),
  ),
);

class _DishChoice extends StatefulWidget {
  final bool multi;
  const _DishChoice(this.journal, this.exclude, {this.multi = false});
  final Journal journal;
  final Set<String> exclude;
  @override
  State<_DishChoice> createState() => _DishChoiceState();
}

class _DishChoiceState extends State<_DishChoice> {
  final chosen = <String, Dish>{};
  List<Dish> dishes = [];
  String query = '';
  String? cursor, error;
  int request = 0;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    final version = ++request;
    setState(() {
      busy = true;
      error = null;
      if (!more) {
        cursor = null;
        dishes = [];
      }
    });
    try {
      final page = await widget.journal.recipes.list(
        search: query,
        cursor: cursor,
      );
      if (!mounted || version != request) return;
      dishes.addAll(page.dishes.where((d) => !widget.exclude.contains(d.id)));
      cursor = page.next;
    } catch (e) {
      if (mounted && version == request) error = widget.journal.failure(e);
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('选择菜品')),
    bottomNavigationBar: widget.multi
        ? SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: chosen.isEmpty
                    ? null
                    : () => Navigator.pop(context, chosen.values.toList()),
                child: Text('添加所选（${chosen.length}）'),
              ),
            ),
          )
        : null,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              decoration: const InputDecoration(
                hintText: '搜索全部菜品，含已下架',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (s) {
                query = s;
                load();
              },
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              children: [
                for (final d in dishes)
                  ListTile(
                    leading: DishPicture(
                      name: d.name,
                      cover: d.cover,
                      cutout: d.cutout,
                      fetch: widget.journal.recipes.thumbnail,
                      width: 54,
                    ),
                    title: Text(d.name),
                    trailing: widget.multi
                        ? Icon(
                            chosen.containsKey(d.id)
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                          )
                        : null,
                    onTap: () {
                      if (!widget.multi) {
                        Navigator.pop(context, d);
                        return;
                      }
                      setState(() {
                        if (chosen.remove(d.id) == null) chosen[d.id] = d;
                      });
                    },
                  ),
                if (error != null || cursor != null)
                  TextButton(
                    onPressed: busy ? null : () => load(more: cursor != null),
                    child: Text(error == null ? '加载更多' : '$error · 重试'),
                  )
                else if (!busy && dishes.isEmpty)
                  const Center(child: Text('没有可选菜品')),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class Memory {
  Memory(Json data)
    : meal = Meal(data['meal']),
      enabled = data.containsKey('writing'),
      writing = List<Json>.from(data['writing'] ?? []),
      pictures = data['pictures'] ?? {};
  final Meal meal;
  final bool enabled;
  final List<Json> writing;
  final Json pictures;
  List<String> photos(String id) => List<String>.from(pictures[id] ?? []);
  Iterable<Json> notes(String topic, [String? id]) =>
      writing.where((e) => e['topic'] == topic && e['item_id'] == id);
}
