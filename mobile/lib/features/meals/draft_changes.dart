import '../account/account_api.dart';
import '../menu/selection.dart';
import 'meals.dart';

/// Snapshot the exact actions confirmed against a single revision.
/// A later read must be compared with this snapshot, never a recomputed diff.
class DraftChanges {
  final add = <Json>[];
  final edit = <Json>[];
  final submitted = <String, String>{};
  final expected = <String, ({String? item, String? note})>{};
  String? mergedNote;
  bool get tooLong => (mergedNote?.runes.length ?? 0) > 2000;
  bool get hasChanges => expected.isNotEmpty || mergedNote != null;

  DraftChanges(
    List<Pick> picks,
    Meal? meal,
    Set<String> restore,
    Set<String> replace, {
    String? mealNote,
  }) {
    final previous = meal?.note;
    if (meal != null &&
        mealNote != null &&
        (previous == null || !'\n$previous\n'.contains('\n$mealNote\n'))) {
      mergedNote = previous == null ? mealNote : '$previous\n$mealNote';
    }
    for (final p in picks) {
      final id = p.dish.id;
      final row = meal?.byDish(id);
      final note = p.note.trim().isEmpty ? null : p.note.trim();
      final changeNote =
          note != null && note != row?.note && replace.contains(id);
      if (row == null) {
        add.add({'dish_id': id, 'note': note});
      } else {
        if (row.skipped ? !restore.contains(id) : !changeNote) continue;
        edit.add({
          'item_id': row.id,
          if (row.skipped) 'is_skipped': false,
          if (changeNote) 'note': note,
        });
      }
      expected[id] = (
        item: row?.id,
        note: row == null || changeNote ? note : row.note,
      );
      // Never discard a differing, unsubmitted personal note.
      if (row == null || note == null || changeNote || note == row.note) {
        submitted[id] = p.note;
      }
    }
  }
  int get count => expected.length;
  Json get patch => {
    if (mergedNote != null) 'note': mergedNote,
    if (add.isNotEmpty) 'add': add,
    if (edit.isNotEmpty) 'edit': edit,
  };
  bool matches(Meal meal) =>
      meal.active &&
      hasChanges &&
      (mergedNote == null || meal.note == mergedNote) &&
      expected.entries.every((e) {
        final i = meal.byDish(e.key);
        return i != null &&
            !i.skipped &&
            (e.value.item == null || i.id == e.value.item) &&
            i.note == e.value.note;
      });
}
