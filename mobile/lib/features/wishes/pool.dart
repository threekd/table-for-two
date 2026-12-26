import 'package:material_ui/material_ui.dart';

import '../../design/dish_picture.dart';
import '../../design/feedback.dart';
import '../../design/recipe_style.dart';
import 'detail.dart';
import 'form.dart';
import 'wishes.dart';

class WishPool extends StatefulWidget {
  const WishPool(this.api, {super.key, this.initial = ''}) : archived = false;
  const WishPool._archive(this.api) : archived = true, initial = '';
  final String initial;
  final bool archived;
  final Wishes api;
  @override
  State<WishPool> createState() => _WishPoolState();
}

class _WishPoolState extends State<WishPool> with WidgetsBindingObserver {
  final records = <String, Wish>{};
  String? state, cursor, error;
  bool get archived => widget.archived;
  bool loading = false;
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

  void created(Wish wish) {
    final previous = state == null ? Map.of(records) : <String, Wish>{};
    state = null;
    if (scroll.hasClients) scroll.jumpTo(0);
    previous.remove(wish.id);
    records
      ..clear()
      ..[wish.id] = wish
      ..addAll(previous);
    cursor = null;
    feedbackNote(context, '已放入许愿池', face: 2);
    load();
  }

  Future<void> archive() async {
    FocusScope.of(context).unfocus();
    await pushPage<void>(context, WishPool._archive(widget.api));
    if (mounted) await load();
  }

  Future<void> open(Wish wish) async {
    FocusScope.of(context).unfocus();
    await pushPage<void>(context, WishDetail(widget.api, wish));
    if (mounted) await load();
  }

  Future<void> shortcut(Wish wish) async {
    if (wish.meal != null) {
      await widget.api.showMeal(wish.meal!);
    } else if (wish.dish?.hasSteps == true) {
      await widget.api.read(wish.dish!.id);
    }
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: PaperTitle(archived ? '已归档' : '许愿'),
        leading: archived
            ? IconButton(
                tooltip: '返回当前愿望',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        actions: [
          if (!archived)
            PopupMenuButton<bool>(
              tooltip: '愿望更多',
              onSelected: (_) => archive(),
              itemBuilder: (_) => [
                const PopupMenuItem(value: true, child: Text('查看归档')),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: Paper(
          RefreshIndicator(
            onRefresh: load,
            child: SingleChildScrollView(
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!archived) ...[
                    WishForm.inline(
                      widget.api,
                      initial: widget.initial,
                      onCreated: created,
                    ),
                    const SizedBox(height: 16),
                    const PaperRule(),
                    const SizedBox(height: 16),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: PaperTitle('许愿池'),
                    ),
                  ],
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      spacing: 6,
                      children: [
                        for (final e in <String?, String>{
                          null: '全部',
                          ...states,
                        }.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            shape: const StadiumBorder(),
                            selectedColor: style.accent,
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
                  const PaperRule(),

                  if (loading) const DelayedBar(),
                  if (error != null)
                    TextButton(onPressed: load, child: Text('$error · 重试')),
                  if (!loading && error == null && records.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Column(
                        children: [
                          const Scene(7, width: 155),
                          const SizedBox(height: 12),
                          Text(
                            archived
                                ? '还没有归档愿望'
                                : state == null
                                ? '想吃的下一道菜，先记在这里'
                                : '没有这类愿望',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  for (final w in records.values)
                    _WishNote(
                      key: ValueKey(w.id),
                      wish: w,
                      api: widget.api,
                      onOpen: () => open(w),
                      onShortcut: () => shortcut(w),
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
        ),
      ),
    );
  }
}

class _WishNote extends StatelessWidget {
  const _WishNote({
    super.key,
    required this.wish,
    required this.api,
    required this.onOpen,
    required this.onShortcut,
  });
  final Wish wish;
  final Wishes api;
  final VoidCallback onOpen, onShortcut;

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final shade = switch (wish.state) {
      'learning' => style.accent,
      'fulfilled' => style.portion,
      _ => style.marker,
    };
    final meal = wish.meal != null;
    final action = meal || wish.dish?.hasSteps == true;
    final tint = style.painted && !wish.archived ? shade : style.accent;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 14),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: Color.alphaBlend(tint.withValues(alpha: .42), style.paper),
            borderRadius: BorderRadius.circular(14),
            elevation: style.painted ? 1 : 0,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (wish.image != null) ...[
                          DishPicture(
                            cover: wish.image,
                            fetch: api.repo.thumbnail,
                            width: 70,
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                wish.name,
                                style: style.heading(22),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                wish.label,
                                style: TextStyle(color: style.muted),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    if (wish.note != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          wish.note!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (wish.url != null || wish.dish != null || action) ...[
                      const SizedBox(height: 10),
                      const PaperRule(),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          if (wish.url != null)
                            const Icon(Icons.link, semanticLabel: '有参考链接'),
                          if (wish.dish != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                '已关联 · ${wish.dish!.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          if (action)
                            TextButton.icon(
                              onPressed: onShortcut,
                              icon: Icon(
                                meal
                                    ? Icons.calendar_today_outlined
                                    : Icons.menu_book_outlined,
                                size: 18,
                              ),
                              label: Text(meal ? '查看食记' : '查看菜谱'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (style.painted)
            Positioned(
              top: -6,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Transform.rotate(
                    angle: -.055,
                    child: Container(
                      width: 72,
                      height: 15,
                      color: style.accent.withValues(alpha: .85),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
