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
  const AppearanceSheet({
    this.reader,
    super.key,
    required this.initial,
    required this.onChanged,
  });
  @override
  State<AppearanceSheet> createState() => _SheetState();
}

class _SheetState extends State<AppearanceSheet> {
  late ReadingOptions current = widget.initial;
  bool keep = false;
  @override
  void initState() {
    super.initState();
    if (widget.reader != null && Platform.isAndroid) loadWake();
  }

  Future<void> loadWake() async {
    try {
      final v = await SharedPreferencesAsync().getBool('reading.wake');
      if (mounted) setState(() => keep = v ?? false);
    } on Exception {
      return;
    }
  }

  void change(ReadingOptions value) {
    setState(() => current = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: RecipeStyle.theme(current.theme),
      child: Builder(
        builder: (context) {
          final style = RecipeStyle.of(context);
          return Material(
            color: style.paper,
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: PaperTitle('阅读设置'),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const PaperRule(),
                    const SizedBox(height: 14),
                    if (widget.reader != null) ...[
                      if (Platform.isAndroid)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('阅读时保持屏幕常亮'),
                          value: keep,
                          onChanged: (v) async {
                            setState(() => keep = v);
                            widget.reader!.wake?.call(v);
                            try {
                              await SharedPreferencesAsync().setBool(
                                'reading.wake',
                                v,
                              );
                            } on Exception {
                              return;
                            }
                          },
                        ),
                      TextButton(
                        onPressed: () {
                          widget.reader!.reset?.call();
                          Navigator.pop(context);
                        },
                        child: const Text('重置本菜阅读进度'),
                      ),
                      const Text('轻点步骤序号可标记进度，再点取消。'),
                    ],
                    Text('视觉主题', style: style.heading(19)),
                    Wrap(
                      spacing: 10,
                      children: [
                        for (final a in Appearance.values)
                          ChoiceChip(
                            label: Text(a.label),
                            selected: current.theme == a,
                            onSelected: (_) =>
                                change((theme: a, size: current.size)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text('菜谱字号', style: style.heading(19)),
                    Wrap(
                      spacing: 10,
                      children: [
                        for (final s in PrintSize.values)
                          ChoiceChip(
                            label: Text(s.label),
                            selected: current.size == s,
                            onSelected: (_) =>
                                change((theme: current.theme, size: s)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: style.rule.withValues(alpha: .5),
                        ),
                      ),
                      child: Text(
                        '生抽 12ml，沿锅边淋入。',
                        style: TextStyle(fontSize: 16 * current.size.scale),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
