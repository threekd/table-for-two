import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/recipe_style.dart';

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
  const AppearanceSheet({
    super.key,
    required this.initial,
    required this.onChanged,
  });
  @override
  State<AppearanceSheet> createState() => _SheetState();
}

class _SheetState extends State<AppearanceSheet> {
  late ReadingOptions current = widget.initial;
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
                        Expanded(child: Text('阅读设置', style: style.heading(24))),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text('视觉主题'),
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
                    const Text('菜谱字号'),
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
                    Text(
                      '生抽 12ml，沿锅边淋入。',
                      style: TextStyle(fontSize: 16 * current.size.scale),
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
