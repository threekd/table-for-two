import '../account/account_api.dart';
import '../recipes/recipes.dart';
import 'meals.dart';

class ActualDish {
  ActualDish(this.id, this.name, this.note, this.selected);
  final String id;
  String name;
  String? note;
  bool selected;
  String? change;
}

/// Local checklist, never shared with the menu draft. Keep choices by dish ID.
class Checklist {
  Checklist(this.meal)
    : rows = [
        for (final item in meal.items)
          ActualDish(item.dishId, item.name, item.note, !item.skipped),
      ];
  Meal meal;
  final List<ActualDish> rows;
  bool dirty = false;
  bool needsReview = false;
  int get count => rows.where((r) => r.selected).length;

  List<Json> get actual => [
    for (final r in rows)
      if (r.selected) {'dish_id': r.id, 'note': r.note},
  ];

  ActualDish add(Dish dish) {
    final row = rows.where((r) => r.id == dish.id).firstOrNull;
    dirty = true;
    if (row != null) {
      row.selected = true;
      return row;
    }
    final added = ActualDish(dish.id, dish.name, null, true);
    rows.add(added);
    return added;
  }

  void merge(Meal latest) {
    if (latest.id != meal.id || latest.rev <= meal.rev || !latest.active) {
      return;
    }
    for (final item in latest.items) {
      final previous = meal.byDish(item.dishId);
      var row = rows.where((r) => r.id == item.dishId).firstOrNull;
      if (row == null) {
        row = ActualDish(item.dishId, item.name, item.note, false);
        rows.add(row);
      }
      row.name = item.name;
      final differences = [
        if (previous == null) '新增，待核对',
        if (previous?.skipped != item.skipped &&
            (previous != null || item.skipped))
          item.skipped ? '改为本次不做' : '已恢复',
        if (item.note != previous?.note) '餐桌备注：${item.note ?? "已清空"}',
      ];
      if (row.note == previous?.note) row.note = item.note;
      if (differences.isNotEmpty) row.change = differences.join(' · ');
    }
    meal = latest;
    needsReview = true;
  }

  void acknowledge() {
    needsReview = false;
    for (final row in rows) {
      row.change = null;
    }
  }
}
