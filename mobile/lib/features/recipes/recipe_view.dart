import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account/account_api.dart';
import 'recipes.dart';
import '../../design/recipe_style.dart';
import '../../design/dish_picture.dart';

class ReadingState {
  bool ingredients = true, preparation = true;
  final checked = <int>{};
  double offset = 0;
  int? bookmark;
  VoidCallback? reset;
  ValueChanged<bool>? wake;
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

class _RecipeViewState extends State<RecipeView> {
  late final progress = widget.reading ?? ReadingState();
  Set<int> get prepared => progress.checked;
  late final scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset: progress.offset,
  )..addListener(remember);
  void remember() {
    progress.offset = scroll.offset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) saveStep();
    });
  }

  @override
  void initState() {
    super.initState();
    progress.reset = reset;
    progress.wake = wake;
    restoreStep();
    if (Platform.isAndroid) restoreWake();
  }

  static const screen = MethodChannel('table_for_two/reading');
  Future<void> restoreWake() async {
    try {
      final enabled =
          await SharedPreferencesAsync().getBool('reading.wake') ?? false;
      if (mounted && enabled) wake(true);
    } on Exception {
      return;
    }
  }

  Future<void> wake(bool enabled) async {
    try {
      await screen.invokeMethod('keepOn', enabled);
    } on Exception {
      return;
    }
  }

  void reset() {
    setState(() {
      progress.checked.clear();
      progress.bookmark = null;
      progress.step = null;
      progress.ingredients = progress.preparation = true;
    });
    scroll.jumpTo(0);
  }

  @override
  void didUpdateWidget(RecipeView oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    if (scroll.offset <= 0) return;
    for (final entry in anchors.entries) {
      final box = entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y >= viewport.size.height || y + box.size.height <= 0) continue;
      progress.step = (entry.key, y);
      break;
    }
  }

  void restoreStep() {
    final anchor = progress.step;
    if (anchor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final viewport = context.findRenderObject() as RenderBox?;
      final box =
          anchors[anchor.$1]?.currentContext?.findRenderObject() as RenderBox?;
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

  final anchors = <int, GlobalKey>{};
  late RecipeStyle style;
  (RecipeStyle, double)? layout;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
    wake(false);
    scroll.dispose();
    super.dispose();
  }

  Widget label(
    String text, {
    int? section,
    VoidCallback? toggle,
    bool expanded = true,
  }) => Align(
    key: section == null ? null : sections.putIfAbsent(section, GlobalKey.new),
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: InkWell(
        onTap: toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Swash(
              color: style.accent,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(text, style: style.heading(21))),
                  if (toggle != null)
                    Icon(expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget group(Json group) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final two =
          width >= 320 && MediaQuery.textScalerOf(context).scale(16) < 21;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(group['title'], style: style.heading(18)),
          ),
          Wrap(
            runSpacing: 6,
            children: [
              for (final item in rows(group, 'items'))
                SizedBox(
                  width: two && (item['raw'] as String).length <= 13
                      ? width / 2
                      : width,
                  child: Text(
                    item['raw'],
                    style: const TextStyle(fontSize: 16, height: 1.5),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );

  Widget step(Json data, int number) => Container(
    key: anchors.putIfAbsent(number, GlobalKey.new),
    padding: const EdgeInsets.symmetric(vertical: 9),

    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minWidth: 27, minHeight: 27),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: style.ink),
          ),
          child: InkWell(
            onTap: () => setState(
              () => progress.bookmark = progress.bookmark == number
                  ? null
                  : number,
            ),
            child: Tooltip(
              message: '标记第$number步',
              child: progress.bookmark == number
                  ? Swash(color: style.accent, child: Text('$number'))
                  : Text('$number'),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (data['title'] != null)
                Text(data['title'], style: style.heading(19)),
              if (rows(data, 'amounts').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 5,
                    children: [
                      for (final a in rows(data, 'amounts'))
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
      ],
    ),
  );

  String sourceName(Json source, int i) {
    final label = switch (source['provider']) {
      'bilibili' => 'B 站视频',
      'xiaohongshu' => '小红书',
      'xiachufang' => '下厨房',
      _ => source['title'] ?? '查看原文',
    };
    return '${i + 1} · $label';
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
                    Expanded(child: RecipeHeading(dish.name)),
                    if (widget.loadPhoto != null &&
                        (dish.cover != null || dish.cutout != null))
                      DishPicture(
                        name: dish.name,
                        cover: dish.cover,
                        cutout: dish.cutout,
                        fetch: widget.loadPhoto!,
                      ),
                  ],
                ),
                if (widget.note?.isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '本餐备注 · ${widget.note}',
                      style: style
                          .heading(17)
                          .copyWith(backgroundColor: style.marker),
                    ),
                  ),
                if (dish.tags.isNotEmpty)
                  Text(
                    dish.tags.join(' · '),
                    style: TextStyle(color: style.muted),
                  ),
                if (dish.summary != null)
                  Text(
                    dish.summary!,
                    style: TextStyle(color: style.muted, height: 1.55),
                  ),
                if (data != null && rows(data, 'sources').isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final (i, s) in rows(data, 'sources').indexed)
                        TextButton.icon(
                          onPressed: () => open(s['url']),
                          icon: const Icon(Icons.open_in_new, size: 17),
                          label: Text(sourceName(s, i)),
                        ),
                    ],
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
                      expanded: progress.ingredients,
                      toggle: () => setState(
                        () => progress.ingredients = !progress.ingredients,
                      ),
                    ),
                  if (progress.ingredients)
                    for (final g in rows(data, 'ingredient_groups')) group(g),
                  if (rows(data, 'preparation').isNotEmpty)
                    label(
                      '备菜',
                      section: -2,
                      expanded: progress.preparation,
                      toggle: () => setState(
                        () => progress.preparation = !progress.preparation,
                      ),
                    ),
                  if (progress.preparation)
                    for (final (i, s) in rows(data, 'preparation').indexed)
                      CheckboxListTile(
                        value: prepared.contains(i),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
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
                            decoration: prepared.contains(i)
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                  if (dish.hasSteps) label('做法'),
                  for (final (i, s) in rows(data, 'steps').indexed) ...[
                    if (i > 0) const PaperRule(),
                    step(s, i + 1),
                  ],
                  if (data['tips'].isNotEmpty) label('小贴士', section: -3),
                  for (final tip in data['tips'])
                    Text(
                      '· $tip',
                      style: const TextStyle(fontSize: 16, height: 1.7),
                    ),
                  if (rows(data, 'sources').isNotEmpty)
                    label('参考资料', section: -4),
                  for (final source in rows(data, 'sources'))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(source['title'] ?? source['url']),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () => open(source['url']),
                    ),
                  for (final section in rows(data, 'extra_sections')) ...[
                    if (section['title'] != null) label(section['title']),
                    Text(section['markdown']),
                  ],
                ],
              ],
            ),
          ),
        ),
        if (data != null && dish.hasSteps)
          SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => lookup(data),
                    child: const Text('食材用量'),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: () => jump(progress.bookmark ?? 1),
                    child: Text(
                      progress.bookmark == null
                          ? '制作步骤'
                          : '第${progress.bookmark}步',
                    ),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: () => contents(data),
                    child: const Text('目录'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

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
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .65,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              PaperTitle('食材用量 · ${widget.dish.name}'),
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
    );
  }

  Future<void> contents(Json data) async {
    final entries = <int, String>{
      0: '菜谱顶部',
      if (rows(data, 'ingredient_groups').isNotEmpty) -1: '食材清单',
      if (rows(data, 'preparation').isNotEmpty)
        -2: '准备工作 · ${prepared.length}/${rows(data, 'preparation').length}',
      for (final (i, s) in rows(data, 'steps').indexed)
        i + 1: '${i + 1}  ${s["title"] ?? s["text"]}',
      if (data['tips'].isNotEmpty) -3: '小贴士',
      if (rows(data, 'sources').isNotEmpty) -4: '参考资料',
    };
    final id = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: PaperTitle('菜谱目录')),
            for (final e in entries.entries)
              ListTile(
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
