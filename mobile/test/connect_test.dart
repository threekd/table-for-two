import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:table_for_two/features/account/connect_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/discovery.dart';

void main() {
  final sample = jsonDecode(
    File('../contracts/instance.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  test('validate server origin', () {
    expect(endpoint('https://food.example.com/')?.path, '/api/v1/instance');
    for (final invalid in [
      'http://example.com',
      'https://a:b@example.com',
      'https://example.com/api',
      'https://example.com/?q=1',
      'http://127.0.0.1:8000',
    ]) {
      expect(endpoint(invalid, debug: false), isNull);
    }
  });
  test('requires compatible discovery and explicit state', () {
    expect(classify(sample), ConnectionStatus.empty);
    expect(
      classify({...sample, 'initialized': true, 'instance_key': 'abc'}),
      ConnectionStatus.ready,
    );
    expect(classify({...sample, 'initialized': true}), ConnectionStatus.failed);
    expect(
      classify({
        ...sample,
        'api_majors': [2],
      }),
      ConnectionStatus.incompatible,
    );
    expect(classify({}), ConnectionStatus.failed);
  });
  testWidgets('can retry timeout, incompatible and empty', (tester) async {
    final results = [
      ConnectionStatus.timeout,
      ConnectionStatus.incompatible,
      ConnectionStatus.empty,
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          probeProvider.overrideWithValue((uri) async => results.removeAt(0)),
        ],
        child: const MaterialApp(home: ConnectPage()),
      ),
    );
    for (final status in List.of(results)) {
      await tester.tap(
        find.text(status == ConnectionStatus.timeout ? '连接服务器' : '重试连接'),
      );
      await tester.pumpAndSettle();
      expect(find.text(status.message), findsOneWidget);
    }
  });
}
