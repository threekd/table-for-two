import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../account/account_api.dart';
import '../meals/meals.dart';
import '../recipes/recipes.dart';

class JournalCard {
  JournalCard(Json data)
    : id = data['meal_id'],
      date = data['meal_date'],
      name = data['name'] ?? mealKinds[data['kind']]!,
      cover = data['cover']?['id'],
      dishes = rows(data, 'dishes');
  final String id, date, name;
  final String? cover;
  final List<Json> dishes;
}

class Journal {
  const Journal(this.table, this.recipes);
  final MealTable table;
  final RecipeRepository recipes;
  Future<Meal> detail(String id) async =>
      Meal((await table.api.request('journal/$id'))['meal']);
  Future<({List<JournalCard> items, String? cursor})> page({
    String? start,
    String? end,
    String? dish,
    String? cursor,
  }) async {
    final path = Uri(
      path: 'journal',
      queryParameters: {
        'from': ?start,
        'to': ?end,
        'dish_id': ?dish,
        'cursor': ?cursor,
      },
    ).toString();
    final result = await table.api.request(path);
    return (
      items: rows(result, 'items').map(JournalCard.new).toList(),
      cursor: result['next_cursor'] as String?,
    );
  }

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

Future<void> showOriginal(
  BuildContext context,
  RecipeRepository repo,
  String id,
) {
  final data = repo.image(id, original: true);
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: FutureBuilder(
                future: data,
                builder: (_, snap) {
                  if (snap.hasError) {
                    return const Center(
                      child: Text(
                        '无法加载原图，请关闭后重试',
                        style: TextStyle(color: Colors.white),
                      ),
                    );
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return InteractiveViewer(
                    maxScale: 5,
                    child: Image.memory(snap.data!, fit: BoxFit.contain),
                  );
                },
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                tooltip: '关闭原图',
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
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

class _DishChoice extends StatefulWidget {
  const _DishChoice(this.journal, this.exclude);
  final Journal journal;
  final Set<String> exclude;
  @override
  State<_DishChoice> createState() => _DishChoiceState();
}

class _DishChoiceState extends State<_DishChoice> {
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
                      cover: d.cover,
                      cutout: d.cutout,
                      fetch: widget.journal.recipes.thumbnail,
                      width: 54,
                    ),
                    title: Text(d.name),
                    onTap: () => Navigator.pop(context, d),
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
