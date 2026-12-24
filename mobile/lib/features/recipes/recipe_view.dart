import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account/account_api.dart';
import 'recipes.dart';

class RecipeHeading extends StatelessWidget {
  final String text;
  const RecipeHeading(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Text(
      text,
      style: const TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: 29,
        decoration: TextDecoration.underline,
        decorationThickness: 5,
        decorationColor: Color(0xffffe698),
      ),
    ),
  );
}

class RecipeView extends StatefulWidget {
  final Dish dish;
  const RecipeView({super.key, required this.dish});
  @override
  State<RecipeView> createState() => _RecipeViewState();
}

class _RecipeViewState extends State<RecipeView> {
  bool expanded = true;
  final prepared = <int>{};

  Widget label(String text, {VoidCallback? toggle}) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 19, bottom: 8),
      child: InkWell(
        onTap: toggle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xffffdcd9),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (toggle != null)
                Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ],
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
            child: Text(
              group['title'],
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 17,
                backgroundColor: Color(0xffffedb0),
              ),
            ),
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
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Color(0xffdfd1c9))),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          alignment: Alignment.center,
          width: 25,
          height: 25,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xff614639)),
          ),
          child: Text('$number'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (data['title'] != null)
                Text(
                  data['title'],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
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
                            children: [
                              TextSpan(
                                text: a['amount'],
                                style: const TextStyle(
                                  backgroundColor: Color(0xffdff0cb),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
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
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(21, 12, 21, 40),
      children: [
        RecipeHeading(dish.name),
        if (!dish.hasSteps)
          const Padding(
            padding: EdgeInsets.only(top: 18),
            child: Text('待补充菜谱 · 可在电脑端继续编辑'),
          ),
        if (data == null && dish.source != null) SelectableText(dish.source!),
        if (data != null) ...[
          if (rows(data, 'ingredient_groups').isNotEmpty)
            label('食材清单', toggle: () => setState(() => expanded = !expanded)),
          if (expanded)
            for (final g in rows(data, 'ingredient_groups')) group(g),
          if (rows(data, 'preparation').isNotEmpty) label('备菜'),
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
          for (final (i, s) in rows(data, 'steps').indexed) step(s, i + 1),
          if (data['tips'].isNotEmpty) label('小贴士'),
          for (final tip in data['tips'])
            Text('· $tip', style: const TextStyle(fontSize: 16, height: 1.7)),
          if (rows(data, 'sources').isNotEmpty) label('参考资料'),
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
    );
  }
}
