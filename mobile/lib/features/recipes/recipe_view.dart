import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account/account_api.dart';
import 'recipes.dart';
import '../../design/recipe_style.dart';
import '../../design/dish_picture.dart';

List<Json> supplementalAmounts(Json step) {
  final body = (step['text'] as String? ?? '').replaceAll(RegExp(r'\s+'), '');
  return rows(step, 'amounts').where((a) {
    final pair = '${a["name"]}${a["amount"]}'.replaceAll(RegExp(r'\s+'), '');
    return pair.isEmpty ||
        !RegExp(RegExp.escape(pair) + r'(?=[，,、。；;：:）)！!?]|$)').hasMatch(body);
  }).toList();
}

int ingredientCount(Json data) => rows(
  data,
  'ingredient_groups',
).fold<int>(0, (n, g) => n + rows(g, 'items').length);

final readingRoutes = RouteObserver<PageRoute<dynamic>>();

class ReadingState {
  final compactTitle = ValueNotifier(false);
  bool get hasProgress =>
      offset > 0 ||
      bookmark != null ||
      checked.isNotEmpty ||
      !ingredients ||
      !preparation;
  (int, double)? ingredient;
  bool ingredients = true, preparation = true;
  final checked = <int>{};
  double offset = 0;
  int? bookmark;
  int prepCount = 0;
  VoidCallback? reset;
  Future<void> Function(bool)? wake;
  (int, double)? step;
}

class RecipeView extends StatefulWidget {
  final Dish dish;
  final ImageLoader? loadPhoto;
  final ReadingState? reading;
  final String? note;
  const RecipeView({
    super.key,
    required this.dish,
    this.loadPhoto,
    this.reading,
    this.note,
  });
  @override
  State<RecipeView> createState() => _RecipeViewState();
}

class _RecipeViewState extends State<RecipeView>
    with RouteAware, WidgetsBindingObserver {
  late final progress = widget.reading ?? ReadingState();
  Set<int> get prepared => progress.checked;
  late final scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset: progress.offset,
  )..addListener(remember);
  void remember() {
    progress.offset = scroll.offset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      progress.compactTitle.value = progress.offset >= 80;
      saveStep();
    });
  }

  @override
  void initState() {
    super.initState();
    progress.prepCount = widget.dish.content == null
        ? 0
        : rows(widget.dish.content!, 'preparation').length;
    progress.reset = reset;
    progress.wake = wake;
    restoreStep();
    WidgetsBinding.instance.addObserver(this);
  }

  static const screen = MethodChannel('table_for_two/reading');
  PageRoute<dynamic>? page;
  static _RecipeViewState? holder;
  bool visible = true, foreground = true;
  int sequence = 0;
  Future<void> restoreWake() async {
    if (!Platform.isAndroid || !visible || !foreground) return;
    final token = ++sequence;
    try {
      final enabled =
          await SharedPreferencesAsync().getBool('reading.wake') ?? false;
      if (mounted && token == sequence) await wake(enabled);
    } on Exception {
      return;
    }
  }

  Future<void> wake(bool enabled) async {
    sequence++;
    if (!Platform.isAndroid) return;
    if (enabled) {
      if (!visible || !foreground || !mounted) return;
      holder = this;
    } else {
      if (holder != this) return;
      holder = null;
    }
    await screen.invokeMethod('keepOn', enabled);
  }

  void release() {
    wake(false).catchError((Object _) {});
  }

  @override
  void didPushNext() {
    visible = false;
    release();
  }

  @override
  void didPopNext() {
    visible = true;
    restoreWake();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) {
      restoreWake();
    } else {
      release();
    }
  }

  void reset() {
    setState(() {
      progress.checked.clear();
      progress.bookmark = null;
      progress.step = null;
      progress.ingredient = null;
      progress.offset = 0;
      progress.ingredients = progress.preparation = true;
    });
    scroll.jumpTo(0);
  }

  @override
  void didUpdateWidget(RecipeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dish.content != null) {
      progress.prepCount = rows(widget.dish.content!, 'preparation').length;
    }
    if (widget.note != oldWidget.note || widget.dish != oldWidget.dish) {
      saveStep();
      restoreStep();
    }
  }

  void saveStep() {
    if (!scroll.hasClients) return;
    final viewport = context.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.hasSize || !viewport.attached) return;
    progress.step = null;
    progress.ingredient = null;
    if (scroll.offset <= 0) return;
    for (final entry in [...ingredientKeys.entries, ...anchors.entries]) {
      final box = entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y >= viewport.size.height || y + box.size.height <= 0) continue;
      if (entry.key < 0) {
        progress.ingredient = (entry.key, y);
      } else {
        progress.step = (entry.key, y);
      }
      break;
    }
  }

  void restoreStep() {
    final anchor = progress.step ?? progress.ingredient;
    if (anchor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final viewport = context.findRenderObject() as RenderBox?;
      final box =
          (anchor.$1 < 0 ? ingredientKeys : anchors)[anchor.$1]?.currentContext
                  ?.findRenderObject()
              as RenderBox?;
      if (box == null ||
          !box.attached ||
          viewport == null ||
          !viewport.attached) {
        return;
      }
      final delta =
          box.localToGlobal(Offset.zero, ancestor: viewport).dy - anchor.$2;
      if (delta.isFinite && delta.abs() > .5) {
        scroll.jumpTo(
          (scroll.offset + delta).clamp(0.0, scroll.position.maxScrollExtent),
        );
      }
    });
  }

  final ingredientKeys = <int, GlobalKey>{};
  final anchors = <int, GlobalKey>{};
  late RecipeStyle style;
  (RecipeStyle, double)? layout;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != page) {
      readingRoutes.unsubscribe(this);
      page = route;
      readingRoutes.subscribe(this, route);
      restoreWake();
    }
    style = RecipeStyle.of(context);
    final next = (style, MediaQuery.textScalerOf(context).scale(16));
    if (layout != null && layout != next && scroll.hasClients) {
      saveStep();
      restoreStep();
    }
    layout = next;
  }

  @override
  void dispose() {
    progress.reset = null;
    progress.wake = null;
    readingRoutes.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    release();
    scroll.dispose();
    super.dispose();
  }

  Widget chapter(String text) {
    final (asset, icon, tint) = switch (text) {
      '食材清单' ||
      '食材用量' => ('basket', Icons.shopping_basket_outlined, style.portion),
      '准备工作' => ('board', Icons.checklist, style.marker),
      '制作步骤' => ('pan', Icons.soup_kitchen_outlined, style.accent),
      '参考资料' => ('link', Icons.link, const Color(0xffe5d6f7)),
      '专业贴士' => ('bulb', Icons.lightbulb_outline, style.marker),
      _ => ('note', Icons.notes, style.marker),
    };
    return Row(
      children: [
        PenIcon(asset, icon, size: 28),
        const SizedBox(width: 5),
        Flexible(
          child: Swash(
            color: style.painted ? tint : Colors.transparent,
            underline: true,
            child: Text(text, style: style.heading(24)),
          ),
        ),
      ],
    );
  }

  Widget label(
    String text, {
    int? section,
    String? count,
    VoidCallback? toggle,
    bool expanded = true,
  }) => InkWell(
    key: section == null ? null : sections.putIfAbsent(section, GlobalKey.new),
    onTap: toggle,
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(child: chapter(text)),
            if (count != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 90),
                child: Text(
                  count,
                  style: TextStyle(fontSize: 14, color: style.muted),
                ),
              ),
            if (toggle != null)
              Icon(expanded ? Icons.expand_less : Icons.expand_more),
          ],
        ),
      ),
    ),
  );
  Widget group(Json group, [int? groupIndex]) => LayoutBuilder(
    builder: (ctx, box) {
      final scale = MediaQuery.textScalerOf(ctx).scale(16);
      final items = rows(group, 'items');
      final dual =
          box.maxWidth >= scale * 19 &&
          !const {'主料', '主材料', '主要食材', '主食材'}.contains(group['title']);
      final notePattern = RegExp(r'^(.+?)\s*[（(]([^()（）]+)[）)]\s*$');
      bool short(Json row) {
        final name = row['name'] as String?;
        final amount = row['amount'] as String?;
        return dual &&
            name != null &&
            amount != null &&
            amount.isNotEmpty &&
            name.characters.length <= 3 &&
            amount.characters.length <= 7 &&
            !notePattern.hasMatch(amount) &&
            (row['raw'] as String).length <= 10;
      }

      Widget cell(Json row, {bool paired = false}) {
        final String raw = row['raw'];
        final String? name = row['name'], amount = row['amount'];
        String norm(String s) => s.replaceAll(RegExp(r'[\s\-：:]'), '');
        if (name == null ||
            amount == null ||
            amount.isEmpty ||
            norm(raw) != norm('$name$amount')) {
          return Text(raw, style: const TextStyle(fontSize: 16, height: 1.45));
        }
        final match = notePattern.firstMatch(amount);
        final note = match?.group(2);
        final separate =
            note != null &&
            (note.characters.length > 6 || !RegExp(r'\d').hasMatch(note));
        const textStyle = TextStyle(fontSize: 16, height: 1.45);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: paired ? (box.maxWidth - 12) * .21 : box.maxWidth * .46,
              child: Text(name, style: textStyle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(separate ? match!.group(1)! : amount, style: textStyle),
                  if (separate)
                    Text(
                      note,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: style.muted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      }

      final lines = <Widget>[];
      for (int i = 0; i < items.length; i++) {
        final entry = items[i];
        final pair =
            short(entry) && i + 1 < items.length && short(items[i + 1]);
        lines.add(
          Container(
            key: groupIndex == null
                ? null
                : ingredientKeys.putIfAbsent(
                    -1 - groupIndex * 100000 - i,
                    GlobalKey.new,
                  ),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: style.rule.withValues(alpha: .16),
                  width: .7,
                ),
              ),
            ),
            child: pair
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cell(entry, paired: true)),
                      const SizedBox(width: 12),
                      Expanded(child: cell(items[++i], paired: true)),
                    ],
                  )
                : cell(entry),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: scale * 1.12,
                  decoration: BoxDecoration(
                    color: style.painted
                        ? const Color(0xffa6b780)
                        : style.muted,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    group['title'],
                    style: TextStyle(
                      color: style.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ...lines,
        ],
      );
    },
  );

  Widget step(Json data, int number) {
    final extra = supplementalAmounts(data);
    return Container(
      key: anchors.putIfAbsent(number, GlobalKey.new),
      padding: const EdgeInsets.symmetric(vertical: 9),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: '标记第$number步',
            child: InkWell(
              onTap: () => setState(
                () => progress.bookmark = progress.bookmark == number
                    ? null
                    : number,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 10, 12),
                child: Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(
                    minWidth: 29,
                    minHeight: 29,
                  ),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: style.ink),
                  ),
                  child: Text('$number'),
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (data['title'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      data['title'],
                      style: TextStyle(
                        fontSize: 18,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                        color: style.ink,
                      ),
                    ),
                  ),
                if (extra.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 5,
                      children: [
                        for (final a in extra)
                          Text.rich(
                            TextSpan(
                              text: '${a["name"]} ',
                              children: [TextSpan(text: a['amount'])],
                            ),
                            style: const TextStyle(fontSize: 16),
                          ),
                      ],
                    ),
                  ),
                if (data['text'] != '')
                  Text(
                    data['text'],
                    style: const TextStyle(fontSize: 16, height: 1.6),
                  ),
              ],
            ),
          ),
          if (progress.bookmark == number)
            IconTheme(
              data: IconThemeData(
                color: style.painted ? const Color(0xffd96021) : style.ink,
              ),
              child: const PenIcon("bookmark", Icons.bookmark_border, size: 20),
            ),
        ],
      ),
    );
  }

  String sourceName(Json source, int i) {
    final label = switch (source['provider']) {
      'bilibili' => 'B 站视频',
      'xiaohongshu' => '小红书',
      'xiachufang' => '下厨房',
      _ => source['title'] ?? '查看原文',
    };
    return i == 0 ? label : '${i + 1} · $label';
  }

  Future<void> open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      return;
    }
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      /* Show the same fallback when no application can handle the link. */
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开来源链接')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dish = widget.dish;
    final data = dish.content;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RecipeHeading(dish.name),
                          if (widget.note?.isNotEmpty == true)
                            Text(
                              '本餐备注 · ${widget.note}',
                              style: style.heading(17),
                            ),
                        ],
                      ),
                    ),
                    if (widget.loadPhoto != null)
                      DishPicture(
                        name: dish.name,
                        ingredients: dish.ingredients,
                        cover: dish.cover,
                        cutout: dish.cutout,
                        fetch: widget.loadPhoto!,
                        width: 96,
                      ),
                  ],
                ),
                if (dish.summary != null)
                  Text(
                    dish.summary!,
                    style: TextStyle(color: style.muted, height: 1.55),
                  ),

                if (!dish.hasSteps)
                  const Padding(
                    padding: EdgeInsets.only(top: 18),
                    child: Text('待补充菜谱 · 可在电脑端继续编辑'),
                  ),
                if (data == null && dish.source != null)
                  SelectableText(dish.source!),
                if (data != null) ...[
                  if (rows(data, 'ingredient_groups').isNotEmpty)
                    label(
                      '食材清单',
                      section: -1,
                      count: '${ingredientCount(data)} 项',
                      expanded: progress.ingredients,
                      toggle: () => setState(
                        () => progress.ingredients = !progress.ingredients,
                      ),
                    ),
                  if (progress.ingredients)
                    for (final (index, g) in rows(
                      data,
                      'ingredient_groups',
                    ).indexed)
                      group(g, index),
                  if (rows(data, 'preparation').isNotEmpty)
                    label(
                      '准备工作',
                      section: -2,
                      count:
                          '${prepared.length}/${rows(data, "preparation").length}',
                      expanded: progress.preparation,
                      toggle: () => setState(
                        () => progress.preparation = !progress.preparation,
                      ),
                    ),
                  if (progress.preparation)
                    for (final (i, s) in rows(data, 'preparation').indexed)
                      CheckboxListTile(
                        key: ingredientKeys.putIfAbsent(
                          -100000000 - i,
                          GlobalKey.new,
                        ),
                        value: prepared.contains(i),
                        activeColor: style.painted
                            ? const Color(0xff798c57)
                            : style.ink,
                        checkColor: Colors.white,
                        shape: Border(
                          bottom: BorderSide(
                            width: .6,
                            color: style.rule.withValues(alpha: .18),
                          ),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        titleAlignment: ListTileTitleAlignment.top,
                        onChanged: (checked) => setState(() {
                          if (checked == true) {
                            prepared.add(i);
                          } else {
                            prepared.remove(i);
                          }
                        }),
                        title: Text(
                          [s['title'], s['text']].whereType<String>().join(' '),
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.5,
                            color: prepared.contains(i)
                                ? style.muted
                                : style.ink,
                          ),
                        ),
                      ),
                  if (dish.hasSteps)
                    label('制作步骤', count: '${rows(data, "steps").length} 步'),
                  for (final (i, s) in rows(data, 'steps').indexed) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: .7,
                        color: style.rule.withValues(
                          alpha: style.painted ? .22 : .65,
                        ),
                      ),
                    step(s, i + 1),
                  ],
                  if (data['tips'].isNotEmpty) label('专业贴士', section: -3),
                  for (final tip in data['tips'])
                    Text(
                      '· $tip',
                      style: const TextStyle(fontSize: 16, height: 1.7),
                    ),

                  for (final section in rows(data, 'extra_sections')) ...[
                    if (section['title'] != null) label(section['title']),
                    Text(section['markdown']),
                  ],
                  if (rows(data, 'sources').isNotEmpty)
                    label('参考资料', section: -4),
                  for (final (i, source) in rows(data, 'sources').indexed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        source['provider'] == 'bilibili'
                            ? Icons.play_circle_outline
                            : Icons.link,
                        size: 19,
                        color: style.muted,
                      ),
                      title: Text(source['title'] ?? sourceName(source, i)),
                      subtitle:
                          source['title'] != null &&
                              source['provider'] != 'other'
                          ? Text(sourceName(source, i))
                          : null,
                      trailing: Icon(
                        Icons.open_in_new,
                        size: 16,
                        color: style.muted,
                      ),
                      onTap: () => open(source['url']),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (data != null && dish.hasSteps)
          SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: style.rule.withValues(alpha: .5)),
                ),
              ),
              child: Row(
                children: [
                  action(Icons.rice_bowl_outlined, '食材用量', () => lookup(data)),
                  action(
                    Icons.soup_kitchen_outlined,
                    progress.bookmark == null
                        ? '制作步骤'
                        : '第${progress.bookmark}步',
                    () => jump(progress.bookmark ?? 1),
                  ),
                  action(
                    Icons.format_list_bulleted,
                    '目录',
                    () => contents(data),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget action(IconData icon, String title, VoidCallback tap) => Expanded(
    child: TextButton(
      onPressed: tap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22),
          Text(title, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
  final sections = <int, GlobalKey>{};
  void jump(int id) {
    final ctx = (id > 0 ? anchors[id] : sections[id])?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 240),
      );
    }
  }

  void lookup(Json data) {
    final scaler = MediaQuery.textScalerOf(context);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      constraints: BoxConstraints(
        maxHeight:
            (MediaQuery.sizeOf(context).height -
                MediaQuery.paddingOf(context).vertical) *
            .8,
      ),
      builder: (ctx) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: scaler),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    height: 4,
                    width: 38,
                    color: style.rule.withValues(alpha: .55),
                  ),
                ),
                Row(
                  children: [
                    Expanded(child: chapter('食材用量')),
                    const CloseButton(),
                  ],
                ),
                Text(
                  widget.dish.name,
                  style: TextStyle(fontSize: 15, color: style.muted),
                ),
                for (final g in rows(data, 'ingredient_groups')) group(g),
                for (final (index, s) in rows(data, 'steps').indexed)
                  if (rows(s, 'amounts').isNotEmpty)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('第${index + 1}步 · ${s["title"] ?? ""}'),
                      subtitle: Text(
                        rows(
                          s,
                          'amounts',
                        ).map((e) => '${e["name"]} ${e["amount"]}').join('、'),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        jump(index + 1);
                      },
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> contents(Json data) async {
    final entries = <int, String>{
      0: '菜谱顶部',
      if (rows(data, 'ingredient_groups').isNotEmpty)
        -1: '食材清单 · ${ingredientCount(data)} 项',
      if (rows(data, 'preparation').isNotEmpty)
        -2: '准备工作 · ${prepared.length}/${rows(data, 'preparation').length}',
      for (final (i, s) in rows(data, 'steps').indexed)
        i + 1: '${i + 1}  ${s["title"] ?? s["text"]}',
      if (data['tips'].isNotEmpty) -3: '专业贴士',
      if (rows(data, 'sources').isNotEmpty) -4: '参考资料',
    };
    final id = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .78,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Align(
                  alignment: Alignment.centerLeft,
                  child: PaperTitle('菜谱目录'),
                ),
                subtitle: Text(widget.dish.name),
                trailing: const CloseButton(),
              ),
              for (final e in entries.entries) ...[
                if (e.key == 1)
                  ListTile(
                    title: Text('制作步骤', style: style.heading(18)),
                    trailing: Text('${rows(data, 'steps').length} 步'),
                  ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.only(
                    left: e.key > 0 ? 32 : 16,
                    right: 16,
                  ),
                  title: Text(
                    e.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: e.key == progress.bookmark
                      ? const Icon(Icons.bookmark)
                      : const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || id == null) return;
    if (id == 0) {
      scroll.jumpTo(0);
      return;
    }
    if (id < 0) {
      setState(() {
        if (id == -1) progress.ingredients = true;
        if (id == -2) progress.preparation = true;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) jump(id);
    });
  }
}
