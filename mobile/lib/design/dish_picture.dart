import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'recipe_style.dart';

typedef ImageLoader = Future<Uint8List> Function(String);

class DishPicture extends StatelessWidget {
  final String? cover, cutout, name;
  final List<String> ingredients;
  final ImageLoader fetch;
  final double width;
  const DishPicture({
    super.key,
    this.name,
    this.ingredients = const [],
    this.cover,
    this.cutout,
    required this.fetch,
    this.width = 82,
  });
  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final ids = <String>{
      if (style.painted && cutout != null) cutout!,
      ?cover,
      ?cutout,
    }.toList();
    return SizedBox(
      width: width,
      height: width * .82,
      child: ids.isEmpty && name != null && style.painted
          ? FoodArt(dishArt(name!, ingredients), large: width > 120)
          : _Picture(
              fallback: name == null || !style.painted
                  ? null
                  : dishArt(name!, ingredients),
              width: width,
              ids: ids,
              cutout: cutout,
              fetch: fetch,
            ),
    );
  }
}

class _Picture extends StatefulWidget {
  final double width;
  final List<String> ids;
  final int? fallback;
  final String? cutout;
  final ImageLoader fetch;
  const _Picture({
    required this.width,
    required this.ids,
    required this.fallback,
    required this.cutout,
    required this.fetch,
  });
  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  int index = 0;
  Future<Uint8List?>? result;
  Future<Uint8List?> fetch(String id) async {
    try {
      return await widget.fetch(id);
    } on Exception {
      return null;
    }
  }

  double widgetWidth(BuildContext context) => widget.width;
  void start() {
    result = widget.ids.isEmpty ? null : fetch(widget.ids[index]);
  }

  @override
  void initState() {
    super.initState();
    start();
  }

  @override
  void didUpdateWidget(_Picture old) {
    super.didUpdateWidget(old);
    if (old.ids.join('/') != widget.ids.join('/') ||
        old.fetch != widget.fetch) {
      index = 0;
      start();
    }
  }

  Widget failure(Future<Uint8List?>? failed) {
    if (index + 1 < widget.ids.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && failed == result) {
          setState(() {
            index++;
            start();
          });
        }
      });
      return const SizedBox.shrink();
    }
    if (widget.fallback case final art?) {
      return GestureDetector(
        onLongPress: () => setState(() {
          index = 0;
          start();
        }),
        child: FoodArt(art, large: widget.width > 120),
      );
    }
    return IconButton(
      tooltip: '重新加载图片',
      onPressed: () => setState(() {
        index = 0;
        start();
      }),
      icon: const Icon(Icons.broken_image_outlined),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    final radius = BorderRadius.circular(s.painted ? 14 : 0);
    if (result == null) {
      return DecoratedBox(
        decoration: BoxDecoration(color: s.accent, borderRadius: radius),
        child: Icon(Icons.ramen_dining_rounded, color: s.ink, size: 30),
      );
    }
    final task = result;
    return FutureBuilder<Uint8List?>(
      key: ObjectKey(task),
      future: task,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasData) {
          return failure(task);
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return const Center(
            child: SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            ),
          );
        }
        final sticker = s.painted && widget.ids[index] == widget.cutout;
        final image = Image.memory(
          bytes,
          cacheWidth:
              (widgetWidth(context) * MediaQuery.devicePixelRatioOf(context))
                  .ceil()
                  .clamp(1, 2048),
          fit: sticker ? BoxFit.contain : BoxFit.cover,
          errorBuilder: (_, _, _) => failure(task),
        );
        if (sticker) {
          return Padding(
            padding: const EdgeInsets.all(4),
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final d in const [
                  Offset(0, 3),
                  Offset(-2, 0),
                  Offset(2, 0),
                  Offset(0, -2),
                  Offset(0, 2),
                ])
                  Transform.translate(
                    offset: d,
                    child: ColorFiltered(
                      colorFilter: ColorFilter.mode(
                        d.dy == 3 ? Colors.black26 : Colors.white,
                        BlendMode.srcIn,
                      ),
                      child: image,
                    ),
                  ),
                image,
              ],
            ),
          );
        }
        return Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: s.painted
                ? Border.all(color: Colors.white, width: 2)
                : null,
            boxShadow: s.painted
                ? const [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(borderRadius: radius, child: image),
        );
      },
    );
  }
}
