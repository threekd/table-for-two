import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../account/account_api.dart';

const channelPath = 'app-updates/android';
const rehearsal = kDebugMode && bool.fromEnvironment('TFT_UPDATE_TEST');

class BuildInfo {
  final int code, size;
  final String name, digest, path;
  final String? abi;
  final DateTime published;
  final List<String> notes;
  BuildInfo(Json data)
    : path = data['download_path'] as String,
      abi = data['abi'] as String?,
      code = data['version_code'] as int,
      name = data['version_name'] as String,
      size = data['file_size'] as int,
      digest = data['sha256'] as String,
      published = DateTime.parse(data['published_at']).toLocal(),
      notes = List<String>.from(data['release_notes']) {
    if (data['platform'] != 'android' ||
        data['channel'] != 'stable' ||
        code <= 0 ||
        code > 2100000000 ||
        size <= 0 ||
        size > 512 * 1024 * 1024 ||
        !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(name) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
        (abi != null &&
            !const ['arm64-v8a', 'armeabi-v7a', 'x86_64'].contains(abi)) ||
        path !=
            '/api/v1/$channelPath/$code/download${abi == null ? '' : '?abi=$abi'}') {
      throw const FormatException('更新信息不正确');
    }
  }
  String get label => 'v$name · ${(size / 1048576).toStringAsFixed(1)} MB';
}

bool shouldCheck(int now, int? last) =>
    last == null ||
    now < last ||
    now - last >= const Duration(days: 1).inMilliseconds;

class Updates extends ChangeNotifier {
  Updates(this.api, this.session);
  final AccountApi api;
  final Session session;
  static const native = MethodChannel('table_for_two/updates');
  bool get enabled =>
      Platform.isAndroid &&
      ((kReleaseMode && session.origin.startsWith('https://')) ||
          (rehearsal && session.origin == 'http://127.0.0.1:18182'));
  String get key => 'updates.${sha256.convert(utf8.encode(session.origin))}';
  String name = const String.fromEnvironment(
    'TFT_APP_VERSION',
    defaultValue: '开发版',
  );
  String query = '';
  int code = 0, bytes = 0;
  double speed = 0;
  bool automatic = true,
      checking = false,
      busy = false,
      ready = false,
      closed = false;
  String message = '', progress = '';
  BuildInfo? next;
  CancelToken? token;
  late SharedPreferences prefs;
  late Directory folder;
  late final Future<void> initialized = initialize();

  Future<void> initialize() async {
    if (!enabled) return;
    prefs = await SharedPreferences.getInstance();
    automatic = prefs.getBool('$key.auto') ?? true;
    final info = await native.invokeMapMethod<String, dynamic>('version');
    name = info!['name'];
    code = info['code'];
    final abi = info['abi'];
    if (const ['arm64-v8a', 'armeabi-v7a', 'x86_64'].contains(abi)) {
      query = '?abi=$abi';
    }
    folder = Directory('${(await getTemporaryDirectory()).path}/updates');
    await folder.create(recursive: true);
    await for (final file in folder.list(followLinks: false)) {
      final n = int.tryParse(file.uri.pathSegments.last.split('.').first);
      if (n != null && n <= code && file is File) await file.delete();
    }
    changed();
  }

  void changed() {
    if (!closed) notifyListeners();
  }

  void toggle(bool value) {
    automatic = value;
    prefs.setBool('$key.auto', value);
    changed();
  }

  @override
  void dispose() {
    closed = true;
    if (busy) unawaited(pause());
    super.dispose();
  }

  Future<Json> read(String path) =>
      api.call(session.origin, path, method: 'GET', session: session);
  Future<List<BuildInfo>> history() async => [
    for (final r in (await read('$channelPath/releases'))['items'])
      BuildInfo(r),
  ];
  Future<BuildInfo> latest() async =>
      BuildInfo(await read('$channelPath/latest$query'));
  File get apk => File('${folder.path}/${next!.code}.apk');
  File get partial => File('${folder.path}/${next!.code}.${next!.digest}.part');
  Future<void> check({
    bool manual = false,
    Future<void> Function()? prompt,
  }) async {
    if (!enabled || busy || checking || closed) return;
    checking = true;
    changed();
    var show = false;
    try {
      await initialized;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (closed || (!manual && !automatic)) return;
      final cached =
          prefs.containsKey('$key.cached') &&
          !manual &&
          !shouldCheck(now, prefs.getInt('$key.last'));
      final data = cached
          ? BuildInfo(jsonDecode(prefs.getString('$key.cached')!))
          : await latest();
      if (closed) return;
      next = data.code > code ? data : null;
      ready = false;
      bytes = 0;
      message = next == null ? '已是最新版' : '';
      if (next != null) {
        if (await apk.exists()) {
          await verify();
        } else {
          bytes = await savedBytes();
          if ((await status())['state'] == 'running') {
            checking = false;
            unawaited(transfer(attachOnly: true));
          }
        }
        show = prefs.getInt('$key.shown') != data.code;
      }
      if (!cached) {
        await prefs.setString(
          '$key.cached',
          jsonEncode({
            'platform': 'android',
            'channel': 'stable',
            'version_name': data.name,
            'version_code': data.code,
            'file_size': data.size,
            'published_at': data.published.toUtc().toIso8601String(),
            'sha256': data.digest,
            'download_path': data.path,
            'abi': data.abi,
            'release_notes': data.notes,
          }),
        );
        await prefs.setInt('$key.last', now);
      }
    } catch (e) {
      if (e is AccountError && e.status == 404) {
        await prefs.remove('$key.cached');
        await prefs.remove('$key.last');
        next = null;
        ready = false;
        message = '暂未发布更新';
      } else if (manual) {
        next = null;
        ready = false;
        message = '检查失败，请稍后重试';
      }
    } finally {
      checking = false;
      changed();
    }
    if (!closed && next != null && (manual || show)) await prompt?.call();
  }

  void seen() {
    if (next != null) prefs.setInt('$key.shown', next!.code);
  }

  Future<bool> metered() async {
    try {
      return await native.invokeMethod<bool>('metered') ?? true;
    } catch (_) {
      return true;
    }
  }

  Map<String, dynamic> get identity => {'code': next!.code, 'name': next!.name};
  Future<void> verify() async {
    final file = apk;
    try {
      if (await file.length() != next!.size ||
          (await sha256.bind(file.openRead()).first).toString() !=
              next!.digest) {
        throw const FormatException();
      }
      await native.invokeMethod('verify', identity);
      ready = true;
      bytes = next!.size;
    } catch (_) {
      ready = false;
      bytes = 0;
      if (await file.exists()) await file.delete();
      throw const FormatException('签名或文件校验失败，请重新下载');
    }
  }

  Future<void> transfer({
    bool allowMetered = false,
    bool attachOnly = false,
  }) async {
    if (next == null || busy || checking || closed) return;
    busy = true;
    progress = ready ? '正在核对安装包' : '正在连接';
    message = '';
    speed = 0;
    changed();
    final release = next!;
    final cancel = token = CancelToken();
    try {
      final live = await latest();
      if (live.digest != release.digest || live.code != release.code) {
        next = null;
        ready = false;
        throw const FormatException('版本已变化，请重新检查');
      }
      if (closed || cancel.isCancelled) return;
      if (ready) {
        await verify();
        if (closed || cancel.isCancelled) return;
        final status = await native.invokeMethod<String>('install', identity);
        message = status == 'settings'
            ? '允许此来源后，请返回再次点「立即安装」'
            : '已打开安装程序，取消后可以重新安装';
      } else {
        await download(release, cancel, allowMetered, attachOnly);
        if (closed || cancel.isCancelled) return;
        progress = '正在校验安装包';
        changed();
        speed = 0;
        await verify();
      }
    } catch (e) {
      if (cancel.isCancelled) {
        message = '已暂停，可继续下载';
      } else if (e is FormatException) {
        message = e.message;
      } else if (e is AccountError && e.status == 404) {
        message = '该版本已撤回，请重新检查';
        next = null;
        ready = false;
      } else if (e is PlatformException) {
        message = ready ? '无法打开安装程序，请通过网页下载' : '无法启动后台下载，请回到应用重试';
      } else {
        message = '更新中断，请检查网络和可用空间后重试';
      }
    } finally {
      busy = false;
      token = null;
      progress = '';
      changed();
    }
  }

  List<File> fragments() => [
    partial,
    for (int i = 0; i < 4; ++i)
      File('${folder.path}/${next!.code}.${next!.digest}.$i.chunk'),
  ];

  Future<int> savedBytes() async {
    var n = 0;
    for (final file in fragments()) {
      if (await file.exists()) n += await file.length();
    }
    return n;
  }

  Future<void> pause() async {
    token?.cancel();
    await native.invokeMethod('pause');
  }

  Future<Map<String, dynamic>> status() async => (await native
      .invokeMapMethod<String, dynamic>('status', {'digest': next!.digest}))!;

  Future<void> download(
    BuildInfo r,
    CancelToken cancel,
    bool allowMetered,
    bool attachOnly,
  ) async {
    if (!attachOnly && (await status())['state'] != 'running') {
      if (closed || cancel.isCancelled) return;
      if (await apk.exists()) return;
      await native.invokeMethod('download', {
        'code': r.code,
        'digest': r.digest,
        'size': r.size,
        'url': '${session.origin}${r.path}',
        'token': session.token,
        'metered': allowMetered,
      });
      if (cancel.isCancelled) {
        await pause();
      } else {
        await native.invokeMethod('notifications');
      }
    }
    final clock = Stopwatch()..start();
    var tick = 0;
    var previous = bytes;
    while (!closed) {
      final info = await status();
      bytes = info['bytes'] as int? ?? 0;
      final ms = clock.elapsedMilliseconds;
      if (ms - tick >= 1500) {
        speed = (bytes - previous) * 1000 / (ms - tick) / 1048576;
        previous = bytes;
        tick = ms;
      }
      progress = info['verifying'] == true ? '正在校验安装包' : '正在下载';
      changed();
      switch (info['state']) {
        case 'done':
          return;
        case 'paused':
          throw const FormatException('下载已暂停，可继续下载');
        case 'running':
          break;
        default:
          throw const FormatException('下载中断，请检查网络和可用空间后重试');
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  Future<void> discard() async {
    if (busy || checking || next == null) return;
    busy = true;
    changed();
    try {
      for (final file in fragments()) {
        if (await file.exists()) await file.delete();
      }
      bytes = 0;
      message = '已取消下载';
    } catch (_) {
      message = '无法清除下载文件';
    } finally {
      busy = false;
      changed();
    }
  }
}
