import 'package:material_ui/material_ui.dart';

import '../account/account_api.dart';
import '../../design/bowls.dart';
import 'recipes.dart';
import 'recipe_view.dart';

class RecipeLibrary extends StatefulWidget {
  final AccountApi api;
  final Session session;
  final Widget account;
  final Future<void> Function() onExpired;
  const RecipeLibrary({
    super.key,
    required this.api,
    required this.session,
    required this.account,
    required this.onExpired,
  });
  @override
  State<RecipeLibrary> createState() => _RecipeLibraryState();
}

class _RecipeLibraryState extends State<RecipeLibrary>
    with WidgetsBindingObserver {
  late final repository = RecipeRepository(widget.api, widget.session);
  List<Dish> dishes = [];
  Dish? selected;
  String? cursor, error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) refresh();
  }

  int requestId = 0;
  Future<void> load({String? id, bool more = false}) async {
    if (busy) return;
    final current = ++requestId;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (id == null) {
        final page = await repository.list(more ? cursor : null);
        if (!mounted || current != requestId) return;
        dishes = more ? [...dishes, ...page.dishes] : page.dishes;
        cursor = page.next;
      } else {
        final data = await repository.detail(id);
        if (!mounted || current != requestId) return;
        selected = data;
        dishes = [
          for (final dish in dishes)
            if (dish.id == id) data else dish,
        ];
      }
    } on AccountError catch (e) {
      if (!mounted || current != requestId) return;
      if (e.status == 401) {
        await widget.onExpired();
        return;
      }
      error = e.message;
    } on Exception {
      error = '无法读取菜谱，请重试';
    } finally {
      if (mounted && current == requestId) setState(() => busy = false);
    }
  }

  Future<void> refresh() => load(id: selected?.id);
  void back() {
    requestId++;
    setState(() {
      busy = false;
      selected = null;
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dish = selected;
    return PopScope(
      canPop: dish == null,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && dish != null) back();
      },
      child: Scaffold(
        drawer: dish == null ? Drawer(child: widget.account) : null,
        appBar: AppBar(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          scrolledUnderElevation: 0,
          leading: dish == null
              ? Builder(
                  builder: (ctx) => IconButton(
                    tooltip: '餐桌账号',
                    icon: const Icon(Icons.account_circle_outlined),
                    onPressed: () => Scaffold.of(ctx).openDrawer(),
                  ),
                )
              : BackButton(onPressed: back),
          title: Text(
            dish == null ? widget.session.household : '我的菜谱',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          actions: [
            IconButton(
              tooltip: '刷新',
              onPressed: busy ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                TextButton(onPressed: refresh, child: Text('$error · 重试')),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: refresh,
                  child: dish == null
                      ? ListView(
                          key: const PageStorageKey('library'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(21, 12, 21, 30),
                          children: [
                            const RecipeHeading('我的菜谱'),
                            const SizedBox(height: 22),
                            if (dishes.isEmpty && !busy && error == null)
                              const Padding(
                                padding: EdgeInsets.only(top: 80),
                                child: Column(
                                  children: [
                                    CustomPaint(
                                      size: Size(165, 96),
                                      painter: Bowls(),
                                    ),
                                    SizedBox(height: 20),
                                    Text(
                                      '还没有菜谱',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SizedBox(height: 8),
                                    Text('在电脑端保存第一份菜谱，再下拉刷新。'),
                                  ],
                                ),
                              ),
                            for (final item in dishes)
                              DecoratedBox(
                                decoration: const BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: Color(0xffe5d9ce),
                                    ),
                                  ),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  leading: const CircleAvatar(
                                    backgroundColor: Color(0xffffe5cf),
                                    child: Icon(
                                      Icons.ramen_dining_rounded,
                                      color: Color(0xff77432c),
                                    ),
                                  ),
                                  title: Text(
                                    item.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 19,
                                    ),
                                  ),
                                  subtitle: !item.hasSteps
                                      ? const Text('待补充菜谱')
                                      : item.ingredients.isEmpty
                                      ? null
                                      : Text(
                                          item.ingredients.join(' · '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => load(id: item.id),
                                ),
                              ),
                            if (cursor != null)
                              TextButton(
                                onPressed: busy ? null : () => load(more: true),
                                child: const Text('加载更多'),
                              ),
                          ],
                        )
                      : RecipeView(
                          key: ValueKey('${dish.id}-${dish.rev}'),
                          dish: dish,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
