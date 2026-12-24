import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/recipe_style.dart';
import 'detail.dart';
import 'form.dart';
import 'wishes.dart';

class WishPool extends StatefulWidget {
  const WishPool(this.api, {super.key});
  final Wishes api;
  @override
  State<WishPool> createState() => _WishPoolState();
}

class _WishPoolState extends State<WishPool> with WidgetsBindingObserver {
  final records = <String, Wish>{};
  String? state, cursor, error;
  bool archived = false, loading = false;
  int version = 0;
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      load();
    }
  }

  Future<void> load({bool more = false, bool reset = false}) async {
    final current = ++version;
    if (reset && scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      loading = true;
      error = null;
      if (reset) {
        records.clear();
        cursor = null;
      }
    });
    try {
      final batch = await widget.api.page(
        archived: archived,
        state: state,
        cursor: more ? cursor : null,
      );
      if (!mounted || current != version) return;
      if (!more) records.clear();
      for (final w in batch.items) {
        records[w.id] = w;
      }
      cursor = batch.next;
    } catch (e) {
      if (mounted && version == current) error = widget.api.journal.failure(e);
    } finally {
      if (mounted && version == current) setState(() => loading = false);
    }
  }

  Future<void> open(Wish? wish) async {
    if (wish == null) {
      final created = await pushPage<Wish>(context, WishForm(widget.api));
      if (!mounted) return;
      if (created != null) {
        archived = false;
        state = null;
        await load(reset: true);
        return;
      }
    } else {
      await pushPage<void>(context, WishDetail(widget.api, wish));
    }
    if (mounted) load();
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(archived ? '已归档' : '许愿池'),
        actions: [
          if (!archived)
            TextButton(onPressed: () => open(null), child: const Text('许个愿')),
          PopupMenuButton<bool>(
            tooltip: '愿望更多',
            onSelected: (v) {
              archived = v;
              state = null;
              load(reset: true);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: !archived,
                child: Text(archived ? '返回许愿池' : '查看归档'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                spacing: 6,
                children: [
                  for (final e in <String?, String>{
                    null: '全部',
                    ...states,
                  }.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      showCheckmark: false,
                      selected: state == e.key,
                      onSelected: (_) {
                        state = e.key;
                        load(reset: true);
                      },
                    ),
                ],
              ),
            ),
            if (loading) const LinearProgressIndicator(),
            if (error != null)
              TextButton(onPressed: load, child: Text('$error · 重试')),
            Expanded(
              child: RefreshIndicator(
                onRefresh: load,
                child: ListView(
                  controller: scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (!loading && error == null && records.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 64),
                        child: Center(
                          child: Text(
                            archived
                                ? '还没有归档愿望'
                                : state == null
                                ? '想吃的下一道菜，先记在这里'
                                : '没有这类愿望',
                          ),
                        ),
                      ),
                    for (final w in records.values)
                      Card(
                        key: ValueKey(w.id),
                        elevation: 0,
                        color: style.accent.withValues(alpha: .28),
                        margin: const EdgeInsets.only(bottom: 14),
                        child: InkWell(
                          onTap: () => open(w),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                if (w.image != null) ...[
                                  DishPicture(
                                    cover: w.image,
                                    fetch: widget.api.repo.thumbnail,
                                    width: 76,
                                  ),
                                  const SizedBox(width: 12),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(w.name, style: style.heading(21)),
                                      Text(
                                        w.label,
                                        style: TextStyle(color: style.muted),
                                      ),
                                      if (w.note != null)
                                        Text(
                                          w.note!,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      if (w.dish != null)
                                        Text(
                                          '已关联 · ${w.dish!.name}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (cursor != null)
                      TextButton(
                        onPressed: loading ? null : () => load(more: true),
                        child: const Text('加载更多'),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
