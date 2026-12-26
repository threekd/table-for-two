import 'package:material_ui/material_ui.dart';

import '../account/account_api.dart';
import '../../design/recipe_style.dart';
import '../recipes/recipes.dart';

/// Lives for one signed-in session. Older page reads cannot undo a later write.
class Favorites extends ChangeNotifier {
  Favorites(this.repository, this.expired);
  final RecipeRepository repository;
  final Future<void> Function() expired;
  final _values = <String, bool>{};
  final _versions = <String, int>{};
  final _saving = <String>{};
  int _clock = 0;
  int changes = 0;
  bool _closed = false;
  int beginRead() => ++_clock;

  void accept(Iterable<Dish> dishes, int request) {
    if (_closed) return;
    var changed = false;
    for (final dish in dishes) {
      final id = dish.id;
      if (_saving.contains(id) || request < (_versions[id] ?? 0)) continue;
      _versions[id] = request;
      if (dish.favorite == null) {
        changed = _values.remove(id) != null || changed;
      } else if (_values[id] != dish.favorite) {
        _values[id] = dish.favorite!;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  bool? value(Dish dish) =>
      dish.favorite == null ? null : _values[dish.id] ?? dish.favorite;

  Future<void> change(BuildContext context, Dish dish) async {
    final id = dish.id;
    final current = value(dish);
    if (_closed || current == null || !_saving.add(id)) return;
    _values[id] = !current;
    notifyListeners();
    try {
      bool? result;
      try {
        result = await repository.favorite(id, !current);
      } on AccountError catch (e) {
        if (e.status != null && e.status! < 500) rethrow;
        if (_closed) return;
        result = (await repository.detail(id,force:true)).favorite;
      }
      if (_closed) return;
      if (result == null) throw const AccountError('请刷新后核对收藏');
      _values[id] = result;
      changes++;
      if (result == current && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已核对，收藏状态未改变')));
      }
    } catch (e) {
      if (_closed) return;
      _values[id] = current;
      if (e is AccountError && e.status == 401) {
        await expired();
      } else if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('未能确认收藏，请下拉刷新')));
      }
    } finally {
      _saving.remove(id);
      _versions[id] = ++_clock;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

class FavoriteButton extends StatelessWidget {
  final Favorites store;
  final Dish dish;
  const FavoriteButton(this.store, this.dish, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final saved = store.value(dish);
      if (saved == null ||
          !store.repository.session.features.contains('favorites')) {
        return const SizedBox.shrink();
      }
      return IconButton(
        isSelected: saved,
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        tooltip: saved ? '取消收藏${dish.name}' : '收藏${dish.name}',
        onPressed: store._saving.contains(dish.id)
            ? null
            : () => store.change(context, dish),
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: Tween<double>(begin: .85, end: 1).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
            ),
            child: child,
          ),
          child: saved
              ? const Icon(
                  Icons.favorite_rounded,
                  key: ValueKey(true),
                  size: 28,
                  color: Color(0xffdf4738),
                )
              : const PenIcon(
                  'heart',
                  Icons.favorite_border,
                  key: ValueKey(false),
                  size: 27,
                ),
        ),
      );
    },
  );
}
