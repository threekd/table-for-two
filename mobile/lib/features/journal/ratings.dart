part of 'records.dart';

typedef Score = ({int stars, String body});
Score? scoreOf(Json? row) => row == null
    ? null
    : (stars: row['stars'] as int, body: row['body'] as String);
Json? scoreJson(Score? s) =>
    s == null ? null : {'stars': s.stars, 'body': s.body};
Score? mineFor(Memory m, String item) => scoreOf(
  m.notes('rating', item).where((r) => r['mine'] == true).firstOrNull,
);

class RatingEdit {
  RatingEdit(this.meal, this.item, this.before, this.after);
  final String meal, item;
  Score? before, after;
  Timer? delay;
  Future<void>? sending;
  String? message;
  bool conflict = false;
  Json get json => {'before': scoreJson(before), 'after': scoreJson(after)};
  String get key => '$meal/$item';
}

/// One queue per signed-in session. Different dishes never block each other.
class Ratings extends ChangeNotifier {
  Ratings(this.api);
  final Journal api;
  bool get enabled => api.table.api.session.features.contains('item_ratings');
  final _pending = <String, RatingEdit>{};
  final _latest = <String, Memory>{};
  final _reads = <String, Future<void>>{};
  final failures = <String>{};
  bool closed = false;
  ValueChanged<Meal>? changed;
  Memory? data(String id) => _latest[id];
  RatingEdit? pending(String meal, String item) => _pending['$meal/$item'];
  Score? score(Memory m, String item) {
    final edit = pending(m.meal.id, item);
    return edit == null ? mineFor(m, item) : edit.after;
  }

  void signal() {
    if (!closed) notifyListeners();
  }

  String? get _prefix {
    final a = api.table.api;
    final scope = a.api.cacheFor(a.session)?.scope;
    return scope == null ? null : 'rating.$scope.';
  }

  Future<void> _disk = Future.value();
  void persist(RatingEdit edit) {
    final prefix = _prefix;
    if (prefix == null) return;
    final key = prefix + edit.key;
    final value = _pending.containsKey(edit.key) ? jsonEncode(edit.json) : null;
    final store = api.table.api.api.storage;
    _disk = _disk
        .then(
          (_) => value == null
              ? store.delete(key: key)
              : store.write(key: key, value: value),
        )
        .catchError((Object _) {
          if (!closed && _pending[edit.key] == edit) {
            edit.message = '未能在本机暂存';
            signal();
          }
        });
  }

  Future<void> restore() async {
    final prefix = _prefix;
    if (prefix == null || !enabled) return;
    try {
      final all = await api.table.api.api.storage.readAll();
      for (final entry in all.entries) {
        if (closed || !entry.key.startsWith(prefix)) continue;
        final key = entry.key.substring(prefix.length);
        if (_pending.containsKey(key)) continue;
        final v = jsonDecode(entry.value) as Json;
        final e = RatingEdit(
          key.split('/').first,
          key.split('/').last,
          scoreOf(v['before']),
          scoreOf(v['after']),
        );
        _pending[key] = e;
        unawaited(reconcile(e));
      }
    } catch (_) {
      /* A locked keystore must not block reading the table. */
    }
  }

  void accept(Memory m, {bool written = false}) {
    if (closed) return;
    final id = m.meal.id;
    final prev = _latest[id];
    if (prev != null && prev.meal.rev > m.meal.rev) return;
    failures.remove(id);
    _latest[id] = m;
    signal();
    if (written || prev != null && prev.meal.rev != m.meal.rev) {
      changed?.call(m.meal);
    }
  }

  Future<void> read(String id) => _reads.putIfAbsent(id, () async {
    try {
      accept(await api.memory(id));
    } catch (e) {
      if (!closed) {
        api.failure(e);
        failures.add(id);
        signal();
      }
    } finally {
      _reads.remove(id);
    }
  });
  RatingEdit select(
    String meal,
    String item,
    Score? before,
    Score? after, {
    bool immediate = false,
  }) {
    final key = '$meal/$item';
    final e = _pending.putIfAbsent(
      key,
      () => RatingEdit(meal, item, before, after),
    );
    e.delay?.cancel();
    e.after = after;
    if (!e.conflict) e.message = null;
    persist(e);
    signal();
    if (!e.conflict) {
      if (immediate) {
        unawaited(send(e));
      } else {
        e.delay = Timer(const Duration(milliseconds: 400), () => send(e));
      }
    }
    return e;
  }

  void finish(RatingEdit e) {
    e.delay?.cancel();
    _pending.remove(e.key);
    persist(e);
    signal();
  }

  Future<void> send(RatingEdit e) async {
    e.delay?.cancel();
    if (e.sending != null) {
      await e.sending;
      return;
    }
    if (closed || _pending[e.key] != e || e.conflict) return;
    e.sending = _send(e);
    await e.sending;
    e.sending = null;
  }

  Future<void> _send(RatingEdit e) async {
    while (!closed && _pending[e.key] == e) {
      final submitted = e.after;
      final slow = Timer(const Duration(seconds: 2), () {
        e.message = '保存中…';
        signal();
      });
      try {
        final result = Memory(
          await api.table.api.request(
            'journal/${e.meal}/items/${e.item}/rating',
            method: 'PUT',
            data: e.json,
          ),
        );
        if (closed) return;
        final saved = mineFor(result, e.item);
        accept(result, written: true);
        if (submitted == e.after) {
          finish(e);
          return;
        }
        // Keep server-side text when a second quick tap only changed the stars.
        if (saved != null &&
            e.after != null &&
            e.after!.body == submitted?.body) {
          e.after = (stars: e.after!.stars, body: saved.body);
        }
        e.before = saved;
        persist(e);
      } catch (error) {
        slow.cancel();
        if (closed) return;
        if (error is AccountError && error.status == 401) {
          api.failure(error);
          return;
        }
        if (error is AccountError && error.status == 404) {
          finish(e);
          unawaited(api.table.refresh());
          return;
        }
        await reconcile(e);
        return;
      } finally {
        slow.cancel();
      }
    }
  }

  Future<void> reconcile(RatingEdit e) async {
    e.message = '正在核对评价…';
    signal();
    try {
      final m = await api.memory(e.meal);
      if (closed || _pending[e.key] != e) return;
      accept(m);
      if (!m.meal.items.any((i) => i.id == e.item && !i.skipped)) {
        finish(e);
        return;
      }
      final remote = mineFor(_latest[e.meal]!, e.item);
      if (remote == e.after) {
        finish(e);
        return;
      }
      e.conflict = remote != e.before;
      e.message = e.conflict ? '这条评价有新修改' : '未能保存';
    } catch (error) {
      if (!closed) api.failure(error);
      e.message = '未确认保存结果';
    }
    signal();
  }

  Future<void> resolve(RatingEdit e, Score? remote, bool local) async {
    if (!local) {
      finish(e);
      return;
    }
    e.before = remote;
    e.message = null;
    e.conflict = false;
    persist(e);
    await send(e);
  }

  void checkPending() {
    for (final e in _pending.values.toList()) {
      if (e.message == '未确认保存结果' && e.sending == null) unawaited(reconcile(e));
    }
  }

  @override
  void dispose() {
    closed = true;
    for (final e in _pending.values) {
      e.delay?.cancel();
    }
    super.dispose();
  }
}
