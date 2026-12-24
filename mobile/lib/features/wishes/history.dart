import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import '../journal/records.dart';
import 'wishes.dart';

typedef Actual = ({String id, String date, String name, String meal});

class WishHistory extends StatefulWidget {
  const WishHistory(this.api, this.wish, {super.key});
  final Wishes api;
  final Wish wish;
  @override
  State<WishHistory> createState() => _WishHistoryState();
}

class _WishHistoryState extends State<WishHistory> {
  final cards = <JournalCard>[];
  bool loading = false;
  String? cursor, error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final batch = await widget.api.journal.page(
        dish: widget.wish.dish?.id,
        cursor: more ? cursor : null,
      );
      if (!mounted) return;
      if (!more) cards.clear();
      cards.addAll(batch.items);
      cursor = batch.cursor;
    } catch (e) {
      if (mounted) error = widget.api.journal.failure(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('选择做过的菜')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.wish.dish != null)
              Text('只显示做过「${widget.wish.dish!.name}」的餐次'),
            if (error != null)
              TextButton(onPressed: load, child: Text('$error · 重试')),
            if (!loading && cards.isEmpty && error == null)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Text('没有匹配的食记，可以先只记实现日期。'),
              ),
            for (final card in cards)
              ExpansionTile(
                title: Text('${card.date} · ${card.name}'),
                subtitle: Text(
                  '${card.dishes.map((d) => d["name"]).join("、")} · #${card.id}',
                ),
                children: [
                  for (final item in card.dishes)
                    if (widget.wish.dish == null ||
                        item['dish_id'] == widget.wish.dish!.id)
                      ListTile(
                        title: Text(
                          item['name'],
                          style: RecipeStyle.of(context).heading(18),
                        ),
                        trailing: const Icon(Icons.add_link),
                        onTap: () => Navigator.pop<Actual>(context, (
                          id: item['item_id'] as String,
                          date: card.date,
                          name: item['name'] as String,
                          meal: card.name,
                        )),
                      ),
                ],
              ),
            if (loading)
              const LinearProgressIndicator()
            else if (cursor != null)
              TextButton(
                onPressed: () => load(more: true),
                child: const Text('加载更多'),
              ),
          ],
        ),
      ),
    ),
  );
}
