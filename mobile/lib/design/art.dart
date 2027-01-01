import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'recipe_style.dart';

const artRoot = 'assets/themes/journal';
const inkIcons =
    'pot table book journal search star close add check remove more back right down up next heart tag filter edit calendar stats camera photo refresh warning info profile home list type timer bookmark link save trash upload download server lock exit wifi offline undo clock moon sun note copy pin eye scan send invite sort checklist bowl palette';

class PenIcon extends StatelessWidget {
  const PenIcon(this.name, this.fallback, {super.key, this.size = 24});
  final String name;
  final IconData fallback;
  final double size;
  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    if (!RecipeStyle.of(context).painted) return Icon(fallback, size: size);
    return SvgPicture.asset(
      '$artRoot/icons/$name.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(
        theme.color ?? RecipeStyle.of(context).ink,
        BlendMode.srcIn,
      ),
      excludeFromSemantics: true,
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.face = 1, this.width = 44, this.word = false});
  final int face;
  final double width;
  final bool word;
  @override
  Widget build(BuildContext context) => Semantics(
    label: word ? 'Table for Two' : null,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.asset(
          '$artRoot/brand/e$face.svg',
          width: width,
          excludeFromSemantics: true,
        ),
        if (word) ...[
          const SizedBox(width: 5),
          Flexible(
            child: SvgPicture.asset(
              '$artRoot/brand/word.svg',
              width: width * 2.8,
              excludeFromSemantics: true,
            ),
          ),
        ],
      ],
    ),
  );
}

class Scene extends StatelessWidget {
  const Scene(this.id, {super.key, this.width = 210});
  final int id;
  final double width;
  @override
  Widget build(BuildContext context) => RecipeStyle.of(context).painted
      ? Image.asset(
          '$artRoot/empty/$id.webp',
          width: width,
          height: width * .67,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        )
      : Icon(switch (id) {
          1 => Icons.restaurant_menu,
          2 => Icons.table_restaurant,
          3 => Icons.menu_book,
          4 => Icons.auto_stories,
          5 => Icons.search,
          6 => Icons.favorite_border,
          7 => Icons.star_outline,
          _ => Icons.wifi_off,
        }, size: width * .36);
}

DecorationImage paper(int i) => DecorationImage(
  image: AssetImage('$artRoot/paper/$i.webp'),
  repeat: ImageRepeat.repeat,
  scale: 2,
);

class Paper extends StatelessWidget {
  const Paper(this.child, {super.key, this.index = 0});
  final Widget child;
  final int index;
  @override
  Widget build(BuildContext context) => RecipeStyle.of(context).painted
      ? DecoratedBox(
          decoration: BoxDecoration(image: paper(index)),
          child: child,
        )
      : child;
}

class Tape extends StatelessWidget {
  const Tape({super.key, this.index = 0});
  final int index;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Transform.rotate(
      angle: -.065,
      child: Image.asset(
        '$artRoot/paper/${23 + index}.webp',
        width: 70,
        height: 18,
        fit: BoxFit.fill,
        excludeFromSemantics: true,
      ),
    ),
  );
}

// Specific combinations precede ingredients. Unrecognised dishes use the lidded pot.
int dishArt(String name, [List<String> ingredients = const []]) {
  int? match(String text) {
    bool has(String a) => text.contains(RegExp(a));
    if (has('汤面')) return 27;
    if (has('汤|羹|炖盅')) {
      return has('三鲜|虾仁|虾滑')
          ? 22
          : has('蛋花|鸡蛋|番茄蛋|紫菜蛋')
          ? 23
          : 24;
    }
    if (has('炒饭|拌饭')) return 26;
    if (has('面条|拉面|拌面|炒面|汤面|米线|米粉|意面|牛肉面|炸酱面')) return 27;
    if (has('蛋糕')) return 32;
    if (has('吐司|三明治')) return 31;
    if (has('饺子|水饺|煎饺|馄饨')) return 28;
    if (has('包子|小笼包|馒头')) return 29;
    if (has('粥')) return 30;
    if (has('饼干|曲奇')) return 33;
    if (has('饮料|饮品|果汁|奶茶|柠檬茶|咖啡|^(纯牛奶|牛奶|豆浆|酸奶)\$')) return 35;
    if (has('水果|果盘')) return 34;
    if (has('番茄|西红柿') && has('蛋')) return 15;
    if (has('鸡翅|翅中|翅根')) return 1;
    if (has('排骨|肋排')) return 3;
    if (has('红烧肉|五花肉|东坡肉')) return 4;
    if (has('猪蹄|猪脚')) return 5;
    if (has('肉丸|狮子头|丸子')) return 8;
    if (has('牛肉|牛柳|牛排|牛腩')) return 7;
    if (has('虾仁')) return 20;
    if (has('龙虾')) return 36;
    if (has('大虾|基围虾|白灼虾|油焖虾|明虾|对虾')) return 21;
    if (has('鲈鱼|鲫鱼|桂鱼|清蒸鱼|红烧鱼|鲳鱼|黄花鱼')) return 19;
    if (has('炒蛋|鸡蛋|煎蛋|蒸蛋|蛋炒')) return 14;
    if (has('鸡肉|鸡丁|鸡块|鸡腿|炒鸡|鸡胸|黄焖鸡')) return 2;
    if (has('豆腐')) return 16;
    if (has('茄子|烧茄')) return 11;
    if (has('肉片|炒肉|肉丝|猪肉|瘦肉')) return 6;
    if (has('包菜|卷心菜|圆白菜|莲花白')) return 10;
    if (has('青菜|生菜|油麦菜|小白菜|油菜|菜心|空心菜|时蔬')) return 9;
    if (has('土豆丝')) return 12;
    if (has('西兰花|花菜')) return 13;
    if (has('香菇|蘑菇|杏鲍菇|菌菇')) return 17;
    if (has('黄瓜')) return 18;
    if (has('米饭|白饭')) return 25;
    return null;
  }

  return match(name) ?? match(ingredients.join(' ')) ?? 36;
}

class FoodArt extends StatelessWidget {
  const FoodArt(this.id, {super.key, this.large = false});
  final int id;
  final bool large;
  @override
  Widget build(BuildContext context) => Image.asset(
    '$artRoot/${large ? 'detail' : 'thumb'}/$id.webp',
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}
