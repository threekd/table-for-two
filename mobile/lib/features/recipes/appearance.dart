import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/recipe_style.dart';
import 'recipe_view.dart';

enum PrintSize {
  regular('标准', 1),
  large('大号', 1.16),
  extra('特大', 1.34);

  final String label;
  final double scale;
  const PrintSize(this.label, this.scale);
}

typedef ReadingOptions = ({Appearance theme, PrintSize size});
const defaults = (theme: Appearance.journal, size: PrintSize.regular);

class LocalAppearance {
  static const key = 'recipe.display.v1';
  Future<ReadingOptions> read() async {
    final raw = await SharedPreferencesAsync().getString(key);
    for (final a in Appearance.values) {
      for (final s in PrintSize.values) {
        if (raw == '${a.name}/${s.name}') return (theme: a, size: s);
      }
    }
    return defaults;
  }

  Future<void> write(ReadingOptions value) => SharedPreferencesAsync()
      .setString(key, '${value.theme.name}/${value.size.name}');
}

class AppearanceSheet extends StatefulWidget {
  final ReadingOptions initial;
  final ValueChanged<ReadingOptions> onChanged;
  final ReadingState? reader;
  final bool showTheme, focusSize, fullPage;
  const AppearanceSheet({
    super.key,
    required this.initial,
    required this.onChanged,
    this.reader,
    this.showTheme = false,
    this.focusSize = false,
    this.fullPage = false,
  });
  @override
  State<AppearanceSheet> createState() => _SheetState();
}

class _SheetState extends State<AppearanceSheet> {
  late ReadingOptions current = widget.initial;
  final sizeKey = GlobalKey();
  bool keep = false, saving = false, loaded = !Platform.isAndroid;
  String? error;
  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) load();
    if (widget.focusSize) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = sizeKey.currentContext;
        if (target != null) Scrollable.ensureVisible(target, alignment: 0);
      });
    }
  }

  Future<void> load() async {
    try {
      keep = await SharedPreferencesAsync().getBool('reading.wake') ?? false;
    } catch (_) {
      error = '无法读取常亮设置';
    }
    if (mounted) setState(() => loaded = error == null);
  }

  Future<void> toggle(bool value) async {
    if (!loaded || saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    final wake = widget.reader?.wake;
    try {
      await wake?.call(value);
      await SharedPreferencesAsync().setBool('reading.wake', value);
      keep = value;
    } catch (_) {
      try {
        await wake?.call(keep);
      } catch (_) {}
      error = '未能更改常亮设置';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void change(ReadingOptions value) {
    if (value == current) return;
    setState(() => current = value);
    widget.onChanged(value);
  }

  Future<void> reset(BuildContext ctx, {required bool progress}) async {
    final yes = await showDialog<bool>(
      context: ctx,
      builder: (dialog) => Theme(
        data: Theme.of(ctx),
        child: AlertDialog(
          scrollable: true,
          title: Text(
            progress ? '重置本菜阅读进度？' : '恢复默认设置？',
            style: RecipeStyle.of(ctx).heading(22),
          ),
          content: Text(
            progress
                ? '将清除这道菜的备菜勾选、步骤书签和阅读位置。'
                : '视觉主题　便签手账\n菜谱字号　标准\n屏幕常亮　关闭\n\n不会清除菜谱阅读进度。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(progress ? '确认重置' : '确认恢复'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || yes != true || !ctx.mounted) return;
    if (progress) {
      widget.reader?.reset?.call();
      Navigator.pop(ctx);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已重置本菜阅读进度')));
    } else {
      if (keep) await toggle(false);
      if (!mounted || keep) return;
      change(defaults);
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('已恢复默认设置'),
              duration: Duration(seconds: 1),
            ),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: RecipeStyle.theme(current.theme),
    child: Builder(builder: page),
  );
  Widget page(BuildContext ctx) {
    final s = RecipeStyle.of(ctx);
    final full = widget.fullPage;
    Widget heading(String label) => Align(
      alignment: Alignment.centerLeft,
      child: Swash(
        color: s.accent,
        child: Text(label, style: s.heading(19)),
      ),
    );
    final reader = widget.reader;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!full) ...[
          Center(
            child: Container(
              width: 38,
              height: 4,
              color: s.rule.withValues(alpha: .45),
            ),
          ),
          Row(
            children: [
              const SizedBox(width: 48),
              const Expanded(child: Center(child: PaperTitle('阅读设置'))),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(ctx),
                icon: const PenIcon('close', Icons.close),
              ),
            ],
          ),
        ],
        if (widget.showTheme) ...[
          heading('视觉主题'),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final a in Appearance.values) ...[
                if (a != Appearance.values.first) const SizedBox(width: 14),
                Expanded(
                  child: _ThemeCard(
                    a,
                    current.theme == a,
                    () => change((theme: a, size: current.size)),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          const PaperRule(),
          const SizedBox(height: 12),
        ],
        KeyedSubtree(
          key: sizeKey,
          child: full
              ? heading('菜谱字号')
              : Row(
                  children: [
                    const Text('Aa  '),
                    Expanded(child: Text('菜谱字号', style: s.heading(17))),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: s.rule),
          ),
          child: Row(
            children: [
              for (final option in PrintSize.values)
                Expanded(
                  child: Semantics(
                    selected: current.size == option,
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => change((theme: current.theme, size: option)),
                      child: Container(
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minHeight: 48),
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: current.size == option
                              ? (s.painted ? s.marker : s.accent)
                              : null,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Text(
                          option.label,
                          textAlign: TextAlign.center,
                          style: s.heading(15.0 + option.index * 2),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (full) ...[
          const SizedBox(height: 16),
          _Sample(current.size),
          const SizedBox(height: 14),
          const PaperRule(),
        ],
        if (Platform.isAndroid) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const PenIcon('sun', Icons.wb_sunny_outlined),
            title: Text('阅读时保持常亮', style: s.heading(17)),
            subtitle: full ? const Text('仅在查看菜谱详情时生效') : null,
            activeTrackColor: s.painted ? const Color(0xff819d79) : s.ink,
            activeThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xffccc4bf),
            inactiveThumbColor: Colors.white,
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
            value: keep,
            onChanged: !loaded || saving ? null : toggle,
          ),
          if (error != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    error!,
                    style: const TextStyle(color: Color(0xff973f2f)),
                  ),
                ),
                TextButton(
                  onPressed: loaded
                      ? () => toggle(!keep)
                      : () {
                          setState(() => error = null);
                          load();
                        },
                  child: const Text('重试'),
                ),
              ],
            ),
        ],
        if (full && loaded && (current != defaults || keep)) ...[
          const PaperRule(),
          TextButton(
            onPressed: saving ? null : () => reset(ctx, progress: false),
            child: Text('恢复默认设置', style: TextStyle(color: s.muted)),
          ),
        ],
        if (!full && reader != null && reader.hasProgress) ...[
          const PaperRule(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const PenIcon('undo', Icons.undo),
            title: Text('重置本菜阅读进度', style: TextStyle(color: s.muted)),
            onTap: () => reset(ctx, progress: true),
          ),
        ],
      ],
    );
    final body = SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, full ? 16 : 10, 20, full ? 24 : 8),
        child: content,
      ),
    );
    if (full) {
      return Scaffold(
        appBar: AppBar(centerTitle: true, title: const PaperTitle('主题与阅读')),
        body: body,
      );
    }
    return Material(color: s.paper, child: body);
  }
}

class _Sample extends StatelessWidget {
  const _Sample(this.size);
  final PrintSize size;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    const lines = [
      '洋葱去皮，顺纹切成均匀细丝（这样口感更脆）',
      '葱切段，姜切丝备用',
      '鸡蛋打入碗中，加少许料酒（可选）充分打散至起泡',
    ];
    final style = TextStyle(
      fontSize: 16 * size.scale,
      height: 1.5,
      color: s.ink,
    );
    return Stack(
      children: [
        Container(
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: s.rule.withValues(alpha: .45)),
          ),
          child: DefaultTextStyle(
            style: style,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('洋葱炒鸡蛋', style: s.heading(20 * size.scale)),
                const SizedBox(height: 8),
                for (final line in [('鸡蛋', '3 个'), ('洋葱', '2 个（约500g）')])
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(line.$1)),
                      Expanded(flex: 2, child: Text(line.$2)),
                    ],
                  ),
                const SizedBox(height: 8),
                const PaperRule(),
                for (final (i, line) in lines.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${"①②③"[i]}  '),
                        Expanded(child: Text(line)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (s.painted) const Positioned(right: 10, top: 0, child: Tape()),
      ],
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard(this.theme, this.selected, this.pick);
  final Appearance theme;
  final bool selected;
  final VoidCallback pick;
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    final j = theme == Appearance.journal;
    final ink = j ? RecipeStyle.journal.ink : Colors.black;
    final highlight = j ? RecipeStyle.journal.accent : const Color(0xffeeeeee);
    const names = ['可乐鸡翅', '小炒茄子', '洋葱炒鸡蛋', '竹笋炒肉'];
    Widget text(String label, [double size = 13]) => Text(
      label,
      style: TextStyle(
        color: ink,
        fontFamily: j ? 'MaShanZheng' : null,
        fontSize: size,
        fontWeight: j ? FontWeight.normal : FontWeight.w600,
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: pick,
        child: Column(
          children: [
            Stack(
              children: [
                Container(
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: j ? RecipeStyle.journal.paper : Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: selected ? s.ink : s.rule.withValues(alpha: .48),
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: ExcludeSemantics(
                    child: MediaQuery.withNoTextScaling(
                      child: Theme(
                        data: RecipeStyle.theme(theme),
                        child: AspectRatio(
                          aspectRatio: .8,
                          child: FittedBox(
                            child: SizedBox(
                              width: 184,
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Brand(width: 29),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: text(' Table for Two', 15),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Swash(
                                      color: j
                                          ? RecipeStyle.journal.marker
                                          : Colors.transparent,
                                      child: text('今天想吃什么？', 15),
                                    ),
                                  ),
                                  for (final (i, name) in names.indexed)
                                    SizedBox(
                                      height: 37,
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 44,
                                            child: ColoredBox(
                                              color: i == 0
                                                  ? highlight
                                                  : Colors.transparent,
                                              child: Center(
                                                child: text(
                                                  [
                                                    '全部',
                                                    '想吃点肉',
                                                    '想吃点草',
                                                    '想喝点汤',
                                                  ][i],
                                                  10,
                                                ),
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 43,
                                            child: FoodArt(dishArt(name)),
                                          ),
                                          Expanded(child: text(name, 12)),
                                          Icon(
                                            Icons.add_circle_outline,
                                            size: 16,
                                            color: ink,
                                          ),
                                        ],
                                      ),
                                    ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      for (final tab in [
                                        '菜单',
                                        '餐桌',
                                        '菜谱',
                                        '食记',
                                      ])
                                        text(tab, 11),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: CircleAvatar(
                      radius: 11,
                      backgroundColor: s.painted ? s.marker : s.ink,
                      child: Icon(
                        Icons.check,
                        size: 17,
                        color: s.painted ? s.ink : Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            Swash(
              color: selected ? s.marker : Colors.transparent,
              child: Text(
                theme.label,
                textAlign: TextAlign.center,
                style: s.heading(16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
