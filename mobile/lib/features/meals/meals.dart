import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../account/account_api.dart';
import '../menu/selection.dart';

bool _ready = false;
String suggestedKind(
  String? zone, {
  DateTime? instant,
  bool includeLateNight = true,
}) {
  if (zone == null) return 'dinner';
  if (!_ready) {
    data.initializeTimeZones();
    _ready = true;
  }
  try {
    final h = tz.TZDateTime.from(
      instant ?? DateTime.now(),
      tz.getLocation(zone),
    ).hour;
    if (h < 5 || h >= 21) return includeLateNight ? 'late_night' : 'dinner';
    if (h < 10) return 'breakfast';
    return h < 15 ? 'lunch' : 'dinner';
  } on tz.LocationNotFoundException {
    return 'dinner';
  }
}

const mealKinds = {
  'breakfast': '早餐',
  'lunch': '午餐',
  'dinner': '晚餐',
  'late_night': '夜宵',
  'other': '其他',
};

class MealItem {
  MealItem(Json data)
    : id = data['id'],
      dishId = data['dish_id'],
      name = data['name'],
      note = data['note'],
      skipped = data['is_skipped'],
      listed = data['is_listed'],
      simple = data['is_simple'] == true,
      hasSteps = data['has_steps'],
      cover = data['cover']?['id'],
      cutout = data['cutout']?['id'];
  final String id, dishId, name;
  final String? note, cover, cutout;
  final bool skipped, listed, hasSteps, simple;
}

class Meal {
  Meal(Json data)
    : id = data['id'],
      rev = data['rev'],
      date = data['meal_date'],
      kind = data['kind'],
      custom = data['name'],
      note = data['note'],
      active = data['status'] == 'active',
      created = DateTime.parse(data['created_at']).toLocal(),
      count = data['item_count'],
      recipeCount = data['recipe_count'] ?? data['item_count'],
      recipeNames = List<String>.from(
        data['recipe_names'] ?? data['dish_names'],
      ),
      names = List<String>.from(data['dish_names']),
      photos = [
        for (final photo in data['photos'] ?? []) photo['id'] as String,
      ],
      items = [for (final item in data['items'] ?? []) MealItem(item)];
  final String id, date, kind;
  final int rev, count, recipeCount;
  final List<String> recipeNames;
  bool get hasRecipeContext => count == 0 || recipeCount > 0;
  final DateTime created;
  final String? custom, note;
  final List<String> names;
  final List<String> photos;
  final bool active;
  final List<MealItem> items;
  String get name => custom ?? mealKinds[kind]!;
  String get label => '$date · $name';
  String get hint =>
      '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')} · ${names.isEmpty ? "空餐" : names.join("、")} · #$id';
  MealItem? byDish(String id) => items.where((i) => i.dishId == id).firstOrNull;
}

typedef MealList = ({String today, List<Meal> meals});

class MealApi {
  const MealApi(this.api, this.session);
  final AccountApi api;
  final Session session;
  Future<Json> request(String path, {String method = 'GET', Json? data}) => api
      .call(session.origin, path, session: session, method: method, data: data);

  Future<MealList> list({
    bool earlier = false,
    bool active = false,
    String day = 'today',
  }) async {
    final result = <String, Meal>{};
    String? cursor;
    String? today;
    do {
      final query = {
        if (earlier) 'before_date': day else 'date': day,
        if (earlier || active) 'status': 'active',
        'cursor': ?cursor,
      };
      final page = await request(
        Uri(path: 'meals', queryParameters: query).toString(),
      );
      today ??= page['household_today'] as String;
      if (day == 'today') day = today;
      for (final row in page['items']) {
        final meal = Meal(row);
        result[meal.id] = meal;
      }
      final next = page['next_cursor'] as String?;
      if (cursor != null && cursor == next) throw const AccountError('请重新加载餐次');
      cursor = next;
    } while (cursor != null);
    return (today: today, meals: result.values.toList());
  }

  Future<Meal> get(String id) async => Meal(await request('meals/$id'));
  Future<Meal> complete(
    Meal meal,
    List<Json> actual,
    List<String> photos,
  ) async => Meal(
    await request(
      'meals/${meal.id}/complete',
      method: 'POST',
      data: {'rev': meal.rev, 'actual_items': actual, 'photo_ids': photos},
    ),
  );
  Future<Meal> create(Creation intent) async =>
      Meal(await api.createMeal(session, intent.key, intent.body));
  Future<Meal> patch(Meal meal, Json change) async => Meal(
    await request(
      'meals/${meal.id}',
      method: 'PATCH',
      data: {...change, 'rev': meal.rev},
    ),
  );
  Future<void> abandon(Meal meal) async {
    await request(
      'meals/${meal.id}/abandon',
      method: 'POST',
      data: {'rev': meal.rev},
    );
  }
}

class Creation {
  Creation(this.body, this.submitted);
  final String key = const Uuid().v4();
  final Json body;
  final Map<String, String> submitted;
}

/// Per-session state. The current view, cooking selection and draft destination
/// are independent even when they happen to refer to the same meal.
class MealTable extends ChangeNotifier {
  MealTable(this.api, this.expired, {this.verify});
  final Future<bool> Function()? verify;
  final MealApi api;
  final Future<void> Function() expired;
  final draft = MenuDraft();
  Meal? preferredToday(Iterable<Meal> active, String date) {
    final choices = active
        .where((m) => m.active && m.hasRecipeContext && m.date == date)
        .toList();
    if (choices.length < 2) return choices.firstOrNull;
    final kind = suggestedKind(api.session.profile['household']?['timezone']);
    return choices.where((m) => m.kind == kind).firstOrNull ?? choices.first;
  }

  Meal? current, target;
  String? cookingId;
  Meal? cooking;
  Iterable<Meal> get activeMeals =>
      [...todayMeals, ...earlier].where((m) => m.active);
  Iterable<Meal> get recipeMeals =>
      activeMeals.where((m) => m.hasRecipeContext);
  String? finishedId;
  void endCooking(String id) {
    if (cookingId != id) return;
    cookingId = null;
    cooking = null;
  }

  Creation? pending;
  List<Meal> todayMeals = [], earlier = [];
  String? today, error;
  DateTime? lastRead;
  bool loading = false, saving = false, _disposed = false;
  int _epoch = 0;

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    compactTitle.dispose();
    draft.dispose();
    super.dispose();
  }

  void setTarget(Meal? meal) {
    target = meal;
    notifyListeners();
  }

  void _replace(Meal meal) {
    _details[meal.id] = meal;
    if (current?.id == meal.id) current = meal;
    if (target?.id == meal.id) target = meal.active ? meal : null;
    if (meal.active && meal.id == cookingId) {
      if (meal.hasRecipeContext) {
        cooking = meal;
      } else {
        endCooking(meal.id);
      }
    }
    if (!meal.active) endCooking(meal.id);
    for (final list in [todayMeals, earlier]) {
      list.removeWhere((m) => m.id == meal.id);
    }
    if (meal.date == today || meal.active) {
      final list = meal.date == today ? todayMeals : earlier;
      list.add(meal);
      list.sort((a, b) {
        final day = b.date.compareTo(a.date);
        if (day != 0) return day;
        final time = b.created.compareTo(a.created);
        return time != 0 ? time : int.parse(b.id).compareTo(int.parse(a.id));
      });
    }
  }

  void forget(String id) {
    _details.remove(id);
    if (target?.id == id) target = null;
    if (current?.id == id) current = null;
    endCooking(id);
    todayMeals.removeWhere((m) => m.id == id);
    earlier.removeWhere((m) => m.id == id);
  }

  Future<void> manualRefresh({String? select}) async {
    if (_disposed || saving) return;
    if (verify != null && !await verify!()) return;
    await refresh(select: select);
  }

  final compactTitle = ValueNotifier(false);
  final Map<String, Meal> _details = {};
  Meal? cachedDetail(Meal summary) {
    final value = _details[summary.id];
    return value?.rev == summary.rev ? value : null;
  }

  void selectToday() {
    final next =
        todayMeals.where((m) => m.active).firstOrNull ?? todayMeals.firstOrNull;
    if (next != null) {
      switchMeal(next);
      return;
    }
    if (saving) return;
    _epoch++;
    loading = false;
    current = null;
    target = null;
    _appliedRevision = null;
    notifyListeners();
    refresh();
  }

  Future<void> switchMeal(Meal meal) async {
    if (saving || current?.id == meal.id) return;
    target = null;
    final detail = cachedDetail(meal);
    if (detail != null) {
      current = detail;
      if (detail.active && detail.hasRecipeContext) {
        cooking = detail;
        cookingId = detail.id;
      }
      notifyListeners();
    }
    await refresh(select: meal.id);
  }

  String? _appliedRevision;
  Future<void> refreshIfStale() async {
    if (lastRead != null &&
        error == null &&
        DateTime.now().difference(lastRead!) < const Duration(seconds: 10)) {
      return;
    }
    await refresh();
  }

  MealList decodePage(Json raw) => (
    today: raw['household_today'] as String,
    meals: [for (final item in raw['items']) Meal(item)],
  );

  // Rehydrate only the first view. Explicit selection and every write still
  // resolve against the live server and the server-owned revision.
  void restoreSnapshot(Json raw, DateTime stamp) {
    final page = decodePage(raw['current']);
    final prior = decodePage(raw['earlier']);
    final details = raw['details'] as Json;
    Meal? full(Meal? m) =>
        m != null && details[m.id] != null ? Meal(details[m.id]) : null;
    today = page.today;
    todayMeals = page.meals;
    earlier = prior.meals;
    cooking = full(preferredToday(todayMeals, page.today));
    cookingId = cooking?.id;
    current = full(
      todayMeals.where((m) => m.active).firstOrNull ?? todayMeals.firstOrNull,
    );
    lastRead = stamp;
    notifyListeners();
  }

  Future<void> refresh({String? select}) async {
    if (_disposed || saving || (loading && select == null)) return;
    final epoch = ++_epoch;
    loading = true;
    final visibleLoad = lastRead == null || select != null;
    if (visibleLoad) notifyListeners();
    bool unchanged = false;
    try {
      Json? snapshot;
      final cache = api.api.cacheFor(api.session);
      if (api.session.features.contains('meal_overview')) {
        final generation = cache?.generation;
        final saved = await cache?.peek('overview');
        if (epoch != _epoch) return;
        if (saved != null && lastRead == null && select == null) {
          try {
            restoreSnapshot(saved.value, saved.time);
          } catch (_) {}
        }
        final path = Uri(
          path: 'meals/overview',
          queryParameters: {
            'selected': ?(select ?? current?.id),
            'cooking': ?cookingId,
            'revision': ?saved?.value['revision'] as String?,
          },
        ).toString();
        final response = await api.request(path);
        if (epoch != _epoch) return;
        if (!visibleLoad &&
            error == null &&
            saved != null &&
            response['revision'] == saved.value['revision'] &&
            response['current'] == null &&
            _appliedRevision == response['revision']) {
          lastRead = DateTime.now();
          unchanged = true;
          return;
        }
        if (response['revision'] != null) {
          snapshot = response['current'] == null ? saved?.value : response;
          if (snapshot?['current']?['next_cursor'] != null ||
              snapshot?['earlier']?['next_cursor'] != null) {
            snapshot = null;
          } else if (snapshot != null &&
              cache != null &&
              response['current'] != null) {
            cache.put('overview', snapshot, generation!);
          }
        }
      }
      final page = snapshot == null
          ? await api.list()
          : decodePage(snapshot['current']);
      if (epoch != _epoch) return;
      final old = snapshot == null
          ? await api.list(earlier: true, day: page.today)
          : decodePage(snapshot['earlier']);
      Future<Meal> read(String key) async {
        final row = snapshot?['details']?[key];
        if (row != null) return Meal(row);
        return api.get(key);
      }

      if (epoch != _epoch) return;
      var id =
          select ??
          current?.id ??
          page.meals.where((m) => m.active).firstOrNull?.id ??
          page.meals.firstOrNull?.id;
      Meal? detail;
      String? notice;
      if (id != null) {
        try {
          detail = await read(id);
        } on AccountError catch (e) {
          if (e.status != 410) rethrow;
          notice = '原餐次已放弃，请重新选择';
          if (epoch != _epoch) return;
          if (page.meals.isNotEmpty && !page.meals.any((m) => m.id == id)) {
            final fallback =
                page.meals.where((m) => m.active).firstOrNull ??
                page.meals.first;
            detail = await read(fallback.id);
            id = fallback.id;
            notice = '原餐次已放弃，已切换至${detail.name}';
          }
        }
      }
      if (epoch != _epoch) return;
      // A completed table selection must not replace the active recipe context.
      final candidates = [...page.meals, ...old.meals].where(
        (m) =>
            m.active &&
            m.hasRecipeContext &&
            (m.id != id || detail?.active == true),
      );
      final preferred = select != null && detail?.active == true
          ? select
          : cookingId;
      final next =
          candidates.where((m) => m.id == preferred).firstOrNull ??
          preferredToday(candidates, page.today);
      Meal? kitchen;
      if (next != null) {
        try {
          kitchen = next.id == id ? detail : await read(next.id);
          if (kitchen?.active == false) kitchen = null;
        } on AccountError catch (e) {
          if (e.status != 410) rethrow;
        }
      }
      if (epoch != _epoch) return;
      final prior = cookingId;
      if (prior != null &&
          cookingId != null &&
          prior != id &&
          prior != kitchen?.id &&
          !page.meals.any((m) => m.id == prior) &&
          select == null) {
        // Yesterday's completed meals disappear from both lists.
        try {
          if (!(await read(prior)).active && epoch == _epoch) {
            finishedId = prior;
          }
        } on AccountError catch (e) {
          if (e.status != 410) rethrow;
        }
        if (epoch != _epoch) return;
      }
      _details.removeWhere(
        (id, _) => ![...page.meals, ...old.meals].any((m) => m.id == id),
      );
      if (kitchen != null) _details[kitchen.id] = kitchen;
      _appliedRevision = snapshot?['revision'];
      today = page.today;
      todayMeals = page.meals;
      earlier = old.meals;
      current = detail;
      if (detail != null && !detail.active) finishedId = detail.id;
      if (id != null && detail == null) forget(id);
      if (detail != null) _replace(detail);
      final active = [...todayMeals, ...earlier].where((m) => m.active);
      lastRead = DateTime.now();
      cooking = kitchen;
      cookingId = kitchen?.id;
      if (target != null && !active.any((m) => m.id == target!.id)) {
        target = null;
        if (draft.length > 0) notice = '原餐次已结束，已保留选菜清单';
      }
      error = notice;
    } catch (e) {
      if (epoch != _epoch) return;
      if (e is AccountError && e.status == 401) {
        await expired();
        return;
      }
      error = '未能刷新餐桌，请重试';
    } finally {
      if (epoch == _epoch) {
        loading = false;
        if (!unchanged || current == null) notifyListeners();
      }
    }
  }

  /// Invalidate older reads before writing. Never retry a stale version implicitly.
  Future<Meal?> write(
    Future<Meal?> Function() send, {
    bool show = false,
    String? remove,
    Map<String, String>? submitted,
    String? submittedNote,
  }) async {
    if (saving || _disposed) throw const AccountError('请稍候');
    _epoch++;
    loading = false;
    _appliedRevision = null;
    saving = true;
    notifyListeners();
    try {
      final result = await send();
      if (_disposed) return null;
      if (remove != null) forget(remove);
      if (result != null) {
        _replace(result);
        if (show) {
          current = result;
          if (result.active && result.hasRecipeContext) {
            cookingId = result.id;
            cooking = result;
          }
        }
        if (submitted != null) {
          draft.removeSubmitted(submitted, submittedNote);
          target = null;
        }
      }
      error = null;
      return result;
    } on AccountError catch (e) {
      if (!_disposed) {
        if (e.status == 401) await expired();
        if (!_disposed && e.status == 410 && remove != null) forget(remove);
      }
      rethrow;
    } finally {
      if (!_disposed) {
        saving = false;
        notifyListeners();
      }
    }
  }
}
