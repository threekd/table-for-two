part of 'menu_page.dart';

class _GroupedMenu extends StatefulWidget {
  const _GroupedMenu(
    this.items,
    this.index,
    this.term,
    this.scope,
    this.tile,
    this.refresh,
  );
  final List<Dish> items;
  final MenuIndex index;
  final String term, scope;
  final Widget Function(Dish, RecipeStyle) tile;
  final Future<void> Function() refresh;
  @override
  State<_GroupedMenu> createState() => _GroupedMenuState();
}

class _Block {
  _Block(this.key, this.title, this.start);
  final String key, title;
  final double start;
  int size = 0;
}

typedef _Anchor = ({
  List<String> order,
  List<String> nearby,
  int at,
  double delta,
  bool bottom,
  double left,
});

class _GroupedMenuState extends State<_GroupedMenu> {
  final scroll = ScrollController(keepScrollOffset: false),
      rail = ScrollController(keepScrollOffset: false);
  final selected = ValueNotifier(0);
  final anchors = <String, _Anchor>{};
  final blocks = <_Block>[],
      lines = <Dish?>[],
      heights = <double>[],
      offsets = <double>[],
      indexes = <int>[];
  double header = 38, railHeight = 54;
  int? target;
  int epoch = 0;
  Object? layout;
  String? scope;
  bool get grouped => widget.term.isEmpty;
  @override
  void initState() {
    super.initState();
    scroll.addListener(follow);
  }

  @override
  void dispose() {
    scroll.dispose();
    rail.dispose();
    selected.dispose();
    super.dispose();
  }

  int blockAt(double y) {
    int lo = 0, hi = blocks.length;
    while (lo + 1 < hi) {
      final mid = (hi + lo) ~/ 2;
      if (blocks[mid].start <= y + .1) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  void follow() {
    if (blocks.isEmpty || !scroll.hasClients) return;
    final next =
        target ??
        (scroll.position.extentAfter < .5 && scroll.offset > 0
            ? blocks.length - 1
            : blockAt(scroll.offset));
    if (next == selected.value) return;
    selected.value = next;
    if (rail.hasClients) {
      final start = next * railHeight;
      final dest = start < rail.offset
          ? start
          : start + railHeight > rail.offset + rail.position.viewportDimension
          ? start + railHeight - rail.position.viewportDimension
          : rail.offset;
      if (dest != rail.offset) {
        rail.animateTo(
          dest.clamp(0.0, rail.position.maxScrollExtent),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    }
  }

  void jump(int i) {
    if (!scroll.hasClients) return;
    target = i;
    epoch++;
    follow();
    final end = blocks[i].start.clamp(0.0, scroll.position.maxScrollExtent);
    if ((end - scroll.offset).abs() > scroll.position.viewportDimension * 3) {
      scroll.jumpTo(end);
    } else {
      scroll.animateTo(
        end,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void remember() {
    if (!scroll.hasClients || scope == null || lines.isEmpty) return;
    final pos = scroll.offset;
    final ids = <String>[];
    int at = -1;
    double delta = 0;
    for (int i = 0; i < lines.length; i++) {
      final d = lines[i];
      if (d == null) continue;
      if (at < 0 && offsets[i] >= pos + (blocks.isEmpty ? 0 : header) - .5) {
        at = ids.length;
        delta = offsets[i] - pos;
      }
      ids.add(d.id);
    }
    if (ids.isEmpty) return;
    anchors.remove(scope);
    anchors[scope!] = (
      order: pos <= .5 ? <String>[] : ids,
      nearby: pos <= .5 || at < 0 ? [] : _neighbors(ids, at),
      at: at < 0 ? ids.length - 1 : at,
      delta: delta,
      bottom: pos > .5 && scroll.position.extentAfter < 1,
      left: rail.hasClients ? rail.offset : 0,
    );
    if (anchors.length > 16) anchors.remove(anchors.keys.first);
  }

  List<String> _neighbors(List<String> ids, int at) {
    final dishes = lines.whereType<Dish>().toList();
    final group = dishes[at].categoryId;
    return [
      for (int i = at; i < ids.length && dishes[i].categoryId == group; i++)
        ids[i],
      for (int i = at - 1; i >= 0 && dishes[i].categoryId == group; i--) ids[i],
    ];
  }

  void measure(double width, RecipeStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final key = (widget.items, width, scaler, style, widget.scope);
    if (layout == key) return;
    remember();
    layout = key;
    scope = widget.scope;
    target = null;
    blocks.clear();
    lines.clear();
    heights.clear();
    offsets.clear();
    indexes.clear();
    final w = MediaQuery.sizeOf(context).width;
    final large = scaler.scale(16) >= 21;
    final pic = _pictureWidth(w, large);
    final railWidth = grouped ? _railWidth(w, scaler) : 0.0;
    final available = (width - railWidth - pic - 74).clamp(30.0, width);
    header = math.max(38, scaler.scale(19) * 1.65 + 8);
    railHeight = math.max(54, scaler.scale(16) * 2.9 + 9);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: large ? null : 3,
    );
    double y = 0;
    void line(Dish? d, double h) {
      lines.add(d);
      indexes.add(blocks.length - 1);
      offsets.add(y);
      heights.add(h);
      y += h;
    }

    for (final dish in widget.items) {
      if (grouped) {
        final id = dish.categoryId ?? 'unassigned';
        if (blocks.isEmpty || blocks.last.key != id) {
          blocks.add(_Block(id, widget.index.categories[id] ?? '未分类', y));
          line(null, header);
        }
        blocks.last.size++;
      }
      double h = math.max(pic * .82, 48);
      if (dish.name.length * scaler.scale(22) > available || large) {
        painter.text = TextSpan(
          text: dish.name,
          style: style.heading(
            w < 350
                ? 18
                : w >= 410
                ? 21
                : 20,
          ),
        );
        painter.layout(maxWidth: available);
        h = math.max(h, painter.height + 3);
      }
      if (!grouped && !dish.name.toLowerCase().contains(widget.term)) {
        h += scaler.scale(14) * 1.65 + 4;
      }
      line(
        dish,
        math.max(h + 16, (80 + (w - 360) * .1).clamp(76.0, 88.0).toDouble()),
      );
    }
    painter.dispose();
    final anchor = anchors[scope];
    final generation = ++epoch;
    final positions = {
      for (var i = 0; i < lines.length; i++)
        if (lines[i] != null) lines[i]!.id: offsets[i],
    };
    double desired = 0;
    if (anchor != null && anchor.order.isNotEmpty) {
      for (final id in [
        ...anchor.nearby,
        ...anchor.order.skip(anchor.at),
        ...anchor.order.take(anchor.at).toList().reversed,
      ]) {
        if (positions.containsKey(id)) {
          desired = positions[id]! - anchor.delta;
          break;
        }
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != epoch || !scroll.hasClients) return;
      final max = scroll.position.maxScrollExtent;
      final offset = anchor?.bottom == true ? max : desired.clamp(0.0, max);
      if ((offset - scroll.offset).abs() > .1) scroll.jumpTo(offset);
      if (rail.hasClients) {
        rail.jumpTo(
          (anchor?.left ?? 0.0).clamp(0.0, rail.position.maxScrollExtent),
        );
      }
      follow();
    });
  }

  Widget title(int i, RecipeStyle style) {
    final group = blocks[i];
    return Container(
      height: header,
      color: style.paper,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Swash(
              color: style.marker,
              underline: true,
              horizontalPadding: 3,
              child: Text(
                group.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.heading(19),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${group.size} 道',
            style: TextStyle(fontSize: 12, color: style.muted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        measure(box.maxWidth, style);
        if (lines.isEmpty) return const SizedBox.shrink();
        return Row(
          children: [
            if (grouped) ...[
              SizedBox(
                width: _railWidth(
                  MediaQuery.sizeOf(context).width,
                  MediaQuery.textScalerOf(context),
                ),
                child: ListView.builder(
                  controller: rail,
                  padding: EdgeInsets.zero,
                  itemExtent: railHeight,
                  itemCount: blocks.length,
                  itemBuilder: (_, i) => ValueListenableBuilder(
                    valueListenable: selected,
                    builder: (_, value, _) {
                      final active = i == value;
                      return InkWell(
                        onTap: () => jump(i),
                        child: Column(
                          children: [
                            Expanded(
                              child: Center(
                                child: Semantics(
                                  selected: active,
                                  button: true,
                                  child: Tooltip(
                                    message: blocks[i].title,
                                    child: Swash(
                                      brush: style.painted ? 12 : null,
                                      color: active
                                          ? Color.lerp(
                                              style.accent,
                                              style.paper,
                                              .15,
                                            )!
                                          : Colors.transparent,
                                      horizontalPadding: 4,
                                      child: Text(
                                        blocks[i].title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: style.painted
                                              ? 'MenuKai'
                                              : null,
                                          fontSize: style.painted ? 16 : 15,
                                          height: 1.35,
                                          color: active
                                              ? style.ink
                                              : style.muted,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (i < blocks.length - 1) _Rule(style, true),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              VerticalDivider(
                width: 1,
                color: style.rule.withValues(alpha: .12),
              ),
            ],
            Expanded(
              child: NotificationListener<ScrollStartNotification>(
                onNotification: (n) {
                  if (n.dragDetails != null) {
                    epoch++;
                    target = null;
                    follow();
                  }
                  return false;
                },
                child: Stack(
                  children: [
                    RefreshIndicator(
                      onRefresh: widget.refresh,
                      child: ListView.builder(
                        controller: scroll,
                        padding: EdgeInsets.zero,
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: lines.length,
                        itemExtentBuilder: (i, _) =>
                            i < heights.length ? heights[i] : null,
                        itemBuilder: (_, i) {
                          final dish = lines[i];
                          if (dish == null) return title(indexes[i], style);
                          return Column(
                            children: [
                              Expanded(
                                child: Center(child: widget.tile(dish, style)),
                              ),
                              if (i + 1 < lines.length && lines[i + 1] != null)
                                _Rule(style, false),
                            ],
                          );
                        },
                      ),
                    ),
                    if (grouped)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: header,
                        child: IgnorePointer(
                          child: ClipRect(
                            child: AnimatedBuilder(
                              animation: scroll,
                              builder: (_, _) {
                                final y = scroll.hasClients
                                    ? scroll.offset
                                    : 0.0;
                                if (y <= 0 || blocks.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                final i = blockAt(y);
                                final dy = i + 1 < blocks.length
                                    ? math.min(
                                        0.0,
                                        blocks[i + 1].start - y - header,
                                      )
                                    : 0.0;
                                return Transform.translate(
                                  offset: Offset(0, dy),
                                  child: title(i, style),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

double _pictureWidth(double w, bool large) => large
    ? 56
    : (w < 360 ? 67 + (w - 360) * .2 : 67 + (w - 360) * .12).clamp(59.0, 76.0);
double _railWidth(double w, TextScaler scale) => math
    .max((82 + (w - 360) * .16).clamp(76.0, 94.0), scale.scale(16) * 4 + 10)
    .clamp(76.0, w < 320 ? 110.0 : w * .39);
