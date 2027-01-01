part of 'timeline.dart';

class _SimpleItems extends StatelessWidget {
  const _SimpleItems({
    required this.api,
    required this.data,
    required this.items,
    required this.mixed,
    required this.onOpen,
  });
  final Journal api;
  final Memory? data;
  final List<MealItem> items;
  final bool mixed;
  final ValueChanged<MealItem>? onOpen;

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (mixed) ...[
          Swash(
            color: style.accent,
            underline: true,
            child: Text('其他', style: style.heading(18)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final item in items) tile(style, item)],
          ),
          const SizedBox(height: 8),
        ] else
          for (final item in items) ...[
            if (item != items.first) const PaperRule(),
            tile(style, item),
          ],
      ],
    );
  }

  Widget tile(RecipeStyle style, MealItem item) {
    final photo = data?.photos(item.id).firstOrNull;
    return Material(
      color: mixed
          ? (style.painted
                ? const Color(0xfffff2d8)
                : style.rule.withValues(alpha: .1))
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onOpen == null ? null : () => onOpen!(item),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 8, horizontal: mixed ? 7 : 0),
          child: Row(
            mainAxisSize: mixed ? MainAxisSize.min : MainAxisSize.max,
            children: [
              DishPicture(
                name: item.name,
                cover: photo ?? item.cover,
                cutout: photo == null ? item.cutout : null,
                width: mixed ? 40 : 54,
                fetch: api.recipes.thumbnail,
              ),
              const SizedBox(width: 8),
              Flexible(
                fit: mixed ? FlexFit.loose : FlexFit.tight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name, style: style.heading(mixed ? 17 : 19)),
                    if (item.note != null)
                      Text(
                        item.note!,
                        style: TextStyle(color: style.muted, fontSize: 14),
                      ),
                  ],
                ),
              ),
              if (!mixed)
                Icon(Icons.chevron_right, color: style.muted, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
