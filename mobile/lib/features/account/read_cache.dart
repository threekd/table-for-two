import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

typedef Snapshot = ({Map<String, dynamic> value, DateTime time});

/// A session owns its database and all in-flight work. Only disposable read
/// models go here. Never store tokens, pending writes, or authentication data.
class ReadCache {
  ReadCache(this.scope, {this.disk = true});
  static String namespace(
    String origin,
    String household,
    String member,
    String token,
  ) => sha256
      .convert(utf8.encode(jsonEncode([origin, household, member, token])))
      .toString();
  final String scope;
  final bool disk;
  final _memory = <String, Snapshot>{};
  final _pending = <String, Future<dynamic>>{};
  final _images = <String, Uint8List>{};
  int _generation = 0;
  bool closed = false;
  Future<Database>? _opening;
  String get file => 'tft-cache-v1-$scope.db';
  Future<Database> get db => _opening ??= openDatabase(
    file,
    version: 1,
    onCreate: (db, _) async {
      await db.execute(
        'CREATE TABLE entries(k TEXT PRIMARY KEY,stamp INTEGER NOT NULL,body BLOB NOT NULL, image INTEGER NOT NULL)',
      );
    },
  );
  bool fresh(DateTime? time, Duration ttl) {
    if (time == null) return false;
    final age = DateTime.now().difference(time);
    return !age.isNegative && age < ttl;
  }

  Future<T> once<T>(String key, Future<T> Function() task) {
    final tag = '$_generation:$key';
    final old = _pending[tag];
    if (old != null) return old as Future<T>;
    final future = Future<T>.sync(task).whenComplete(() {
      _pending.remove(tag);
    });
    _pending[tag] = future;
    return future;
  }

  void _remember(String key, Snapshot item) {
    _memory.remove(key);
    _memory[key] = item;
    if (_memory.length > 256) _memory.remove(_memory.keys.first);
  }

  Future<Snapshot?> peek(String key) async {
    if (closed) return null;
    final hit = _memory[key];
    if (hit != null || !disk) return hit;
    final generation = _generation;
    try {
      final rows = await (await db).query(
        'entries',
        where: 'k=?',
        whereArgs: [key],
      );
      if (rows.isEmpty || closed || generation != _generation) return null;
      if (_memory.containsKey(key)) return _memory[key];
      final item = (
        time: DateTime.fromMillisecondsSinceEpoch(rows.first['stamp'] as int),
        value: jsonDecode(rows.first['body'] as String) as Map<String, dynamic>,
      );
      _remember(key, item);
      return item;
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(
    String key,
    Object body,
    bool image,
    int generation,
  ) async {
    if (!disk || closed) return;
    try {
      final store = await db;
      if (closed || generation != _generation) return;
      await store.transaction((txn) async {
        await txn.insert('entries', {
          'k': key,
          'stamp': DateTime.now().millisecondsSinceEpoch,
          'image': image ? 1 : 0,
          'body': body,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        if (image) {
          var total =
              Sqflite.firstIntValue(
                await txn.rawQuery(
                  'SELECT SUM(length(body)) FROM entries WHERE image=1',
                ),
              ) ??
              0;
          if (total > 300 * 1024 * 1024) {
            for (final row in await txn.rawQuery(
              'SELECT k,length(body) AS size FROM entries WHERE image=1 ORDER BY stamp',
            )) {
              await txn.delete('entries', where: 'k=?', whereArgs: [row['k']]);
              total -= row['size'] as int;
              if (total <= 270 * 1024 * 1024) break;
            }
          }
        }
      });
    } catch (_) {
      /* Storage failure must not turn a successful API read into an error. */
    }
  }

  int get generation => _generation;
  void put(String key, Map<String, dynamic> value, int generation) {
    if (closed || generation != _generation) return;
    _remember(key, (time: DateTime.now(), value: value));
    if (disk) unawaited(_save(key, jsonEncode(value), false, generation));
  }

  Future<Uint8List> image(String key, Future<Uint8List> Function() fetch) =>
      once('img:$key', () async {
        final generation = _generation;
        final hit = _images.remove(key);
        if (hit != null) return _images[key] = hit;
        Uint8List? data;
        if (disk && !closed) {
          try {
            final store = await db;
            // Read large photos in chunks below Android's cursor window limit.
            data = await store.transaction((txn) async {
              const block = 512 * 1024;
              final bytes = BytesBuilder(copy: false);
              while (true) {
                final rows = await txn.rawQuery(
                  'SELECT substr(body,?,?) AS part, length(body) AS size FROM entries WHERE k=?',
                  [bytes.length + 1, block, key],
                );
                if (rows.isEmpty) return null;
                final part = rows.first['part'] as Uint8List;
                if (part.isEmpty) return null;
                bytes.add(part);
                if (bytes.length >= (rows.first['size'] as int)) break;
              }
              await txn.update(
                'entries',
                {'stamp': DateTime.now().millisecondsSinceEpoch},
                where: 'k=?',
                whereArgs: [key],
              );
              return bytes.takeBytes();
            });
          } catch (_) {}
        }
        if (data == null) {
          data = await fetch();
          unawaited(_save(key, data, true, generation));
        }
        if (!closed && generation == _generation && data.length < 1024 * 1024) {
          _images[key] = data;
          if (_images.length > 40) _images.remove(_images.keys.first);
        }
        return data;
      });
  Future<void> updateFavorite(String id, bool selected) async {
    const menu = 'dishes?is_listed=true';
    final first = await peek(menu);
    await invalidate('dishes?');
    final stamp = generation;
    for (final path in [
      'snapshot:1:menu',
      'snapshot:1:menu?include_unlisted=true',
      menu,
      'dishes',
      'dishes/$id',
    ]) {
      final raw = (path == menu ? first : await peek(path))?.value;
      if (raw == null || generation != stamp) continue;
      if (path == 'dishes/$id') {
        put(path, {...raw, 'is_favorite': selected}, stamp);
      } else if (raw['items'] is List) {
        put(path, {
          ...raw,
          if (path.startsWith('snapshot:')) ...{
            'menu_version': null,
            'has_favorites': selected || raw['has_favorites'] == true,
            'favorite_count': (raw['items'] as List)
                .where(
                  (i) => i['id'] == id ? selected : i['is_favorite'] == true,
                )
                .length,
          },
          'items': [
            for (final item in raw['items'])
              if (item['id'] == id)
                {...item as Map<String, dynamic>, 'is_favorite': selected}
              else
                item,
          ],
        }, stamp);
      }
    }
  }

  Future<int?> sizeBytes() async {
    if (closed || !disk) return null;
    try {
      final result = await (await db).rawQuery(
        'SELECT coalesce(sum(length(cast(body as blob))),0) AS bytes FROM entries',
      );
      return result.first['bytes'] as int;
    } catch (_) {
      return null;
    }
  }

  Future<void> invalidate(String prefix) async {
    _generation++;
    _memory.removeWhere((k, _) => k.startsWith(prefix));
    if (prefix.isEmpty) _images.clear();
    if (!disk || closed) return;
    try {
      await (await db).delete(
        'entries',
        where: 'k LIKE ?',
        whereArgs: ['$prefix%'],
      );
    } catch (_) {}
  }

  Future<void> retire() async {
    closed = true;
    _generation++;
    _memory.clear();
    _images.clear();
    if (!disk) return;
    try {
      await (await _opening)?.close();
      await deleteDatabase(file);
    } catch (_) {}
  }
}
