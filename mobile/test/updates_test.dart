import 'package:flutter_test/flutter_test.dart';
import 'package:table_for_two/features/updates/channel.dart';

void main() {
  test('stable Android update is restricted to same-origin paths', () {
    final body = <String, dynamic>{
      'platform': 'android',
      'channel': 'stable',
      'version_code': 20,
      'version_name': '0.2.2',
      'file_size': 128,
      'sha256': 'a' * 64,
      'published_at': '2026-12-25T00:00:00Z',
      'release_notes': ['更新'],
      'download_path': '/api/v1/app-updates/android/20/download',
    };
    expect(BuildInfo(body).code, 20);
    expect(
      BuildInfo({
        ...body,
        'abi': 'arm64-v8a',
        'download_path': '${body['download_path']}?abi=arm64-v8a',
      }).abi,
      'arm64-v8a',
    );
    for (final bad in <Map<String, dynamic>>[
      {'download_path': 'https://example.com/20/download'},
      {'channel': 'debug'},
      {'abi': 'arm64-v8a'},
      {
        'abi': 'invalid',
        'download_path': '${body['download_path']}?abi=invalid',
      },
      {'platform': 'ios'},
      {'file_size': 0},
      {'sha256': 'invalid'},
      {'version_code': 21},
    ]) {
      expect(() => BuildInfo({...body, ...bad}), throwsFormatException);
    }
  });
  test('daily limit tolerates a clock adjustment', () {
    const day = 86400000;
    expect(shouldCheck(100, null), isTrue);
    expect(shouldCheck(day, 1), isFalse);
    expect(shouldCheck(day + 1, 1), isTrue);
    expect(shouldCheck(1, 50), isTrue);
  });
}
