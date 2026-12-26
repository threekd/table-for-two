import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/account_page.dart';
import 'package:table_for_two/features/account/connect_page.dart';
import 'package:table_for_two/features/account/discovery.dart';

class Trial extends AccountApi {
  Trial() : super(Dio(), const FlutterSecureStorage());
  String? remembered;
  String? submitted;
  Json? payload;
  int calls = 0;
  @override
  Future<Json?> saved() async => {'origin': 'https://home.example'};
  @override
  Future<void> remember(String origin, {String? token}) async {
    remembered = origin;
  }

  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    calls++;
    return {'household_name': '测试家庭'};
  }

  @override
  Future<Session> authenticate(String origin, String path, Json data) async {
    submitted = path;
    payload = data;
    throw const AccountError('试用');
  }
}

Future<void> tap(WidgetTester t, String text) async {
  final f = find.text(text).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<Trial> boot(WidgetTester t, Probe probe, {double scale = 1}) async {
  final api = Trial();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        accountApiProvider.overrideWithValue(api),
        probeProvider.overrideWithValue(probe),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(350, 660),
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: const AccountPage(),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

void main() {
  test('normalize bare host, disallow paths, user information, insecure URLs and multiple links', () {
    expect(
      endpoint(normalized(' HOME.EXAMPLE:8443/ '))?.origin,
      'https://home.example:8443',
    );
    for (final raw in [
      'http://food.test',
      'foo:12@host.example',
      'home.example/abc',
      'foo:99999',
      'a b',
      'https://home.example?query',
      'host:wrong',
      'foo\\bar',
    ]) {
      expect(addressError(raw), isNotNull, reason: raw);
    }
    const sample = 'https://home.example/#invite=';
    final url = sample + 'a' * 43;
    expect(sharedLink('来自家庭\n$url。'), url);
    expect(sharedLink('$url $url'), isNull);
  });
  testWidgets('cancel ignores late result', (t) async {
    final pending = Completer<ConnectionStatus>();
    await boot(t, (_) => pending.future);
    await t.tap(find.text('连接服务器'));
    await t.pump();
    await t.pump(const Duration(seconds: 9));
    expect(find.text('取消连接'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pump();
    pending.complete(ConnectionStatus.ready);
    await t.pumpAndSettle();
    expect(find.text('连接服务器'), findsOneWidget);
  });
  testWidgets('bootstrap validates in order and preserves first step', (
    t,
  ) async {
    final api = await boot(t, (_) async => ConnectionStatus.empty);
    await tap(t, '连接服务器');
    await tap(t, '下一步');
    expect(find.text('请输入部署者提供的初始化码'), findsOneWidget);
    final fields = find.byType(TextField);
    await t.enterText(fields.first, 'trial');
    await t.enterText(fields.last, '小厨房');
    await tap(t, '下一步');
    expect(api.submitted, isNull);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('小厨房'), findsOneWidget);
    await tap(t, '下一步');
    await t.enterText(fields.first, 'demo');
    await t.enterText(fields.at(1), 'validpass1234');
    await tap(t, '创建餐桌');
    expect(find.text('两次输入的密码不一致'), findsOneWidget);
    await t.enterText(fields.last, 'validpass1234');
    await tap(t, '创建餐桌');
    expect(api.submitted, 'bootstrap');
    expect(api.payload?['household_name'], '小厨房');
  });
  testWidgets('foreign invite requires confirmation before request', (t) async {
    final api = await boot(t, (_) async => ConnectionStatus.ready);
    await tap(t, '粘贴邀请链接');
    await t.enterText(
      find.byType(TextField).last,
      '邀请 https://away.example/#invite=${'a' * 43}',
    );
    await tap(t, '检查邀请');
    expect(api.calls, 0);
    await tap(t, '继续检查');
    expect(api.calls, 1);
    expect(find.text('测试家庭'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('https://home.example'), findsOneWidget);
  });
  testWidgets('large text reset returns to login and preserves username only', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = await boot(t, (_) async => ConnectionStatus.ready, scale: 1.45);
    await tap(t, '连接服务器');
    expect(api.remembered, 'https://home.example');
    await t.enterText(find.byType(TextField).first, 'demo');
    await t.enterText(find.byType(TextField).last, 'trial');
    await tap(t, '忘记密码？');
    await tap(t, '确认重置密码');
    expect(api.calls, 0);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('demo'), findsOneWidget);
    expect(find.text('trial'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('reset link must match origin and passwords before consumption', (
    t,
  ) async {
    final api = await boot(t, (_) async => ConnectionStatus.ready);
    await tap(t, '连接服务器');
    await tap(t, '忘记密码？');
    final fields = find.byType(TextField);
    await t.enterText(fields.first, 'https://other.example/#reset=${'b' * 43}');
    await tap(t, '确认重置密码');
    expect(api.calls, 0);
    await t.enterText(fields.first, 'https://home.example/#reset=${'b' * 43}');
    await t.enterText(fields.at(1), 'trial-password');
    await t.enterText(fields.last, 'mismatched');
    await tap(t, '确认重置密码');
    expect(api.calls, 0);
    await t.enterText(fields.last, 'trial-password');
    await tap(t, '确认重置密码');
    expect(api.calls, 1);
    expect(find.text('密码已重置，请重新登录'), findsOneWidget);
  });
  testWidgets(
    'joining a verified invite uses the invited server and one-time token',
    (t) async {
      final api = await boot(t, (_) async => ConnectionStatus.ready);
      await tap(t, '粘贴邀请链接');
      await t.enterText(
        find.byType(TextField).last,
        'https://home.example/#invite=${'x' * 43}',
      );
      await tap(t, '检查邀请');
      final fields = find.byType(TextField);
      await t.enterText(fields.first, 'guest');
      await t.enterText(fields.at(1), 'trial-password');
      await t.enterText(fields.last, 'trial-password');
      await tap(t, '创建账号并加入');
      expect(api.submitted, 'invitations/redeem');
      expect(api.payload?['token'], 'x' * 43);
    },
  );
  testWidgets('address validation, restore and successful login request', (
    t,
  ) async {
    final api = await boot(t, (_) async => ConnectionStatus.ready);
    await t.enterText(find.byType(TextField), 'https://home.example/path');
    await tap(t, '连接服务器');
    expect(api.remembered, isNull);
    await tap(t, '恢复默认地址');
    await tap(t, '连接服务器');
    await t.enterText(find.byType(TextField).first, 'guest');
    await t.enterText(find.byType(TextField).last, 'trial-password');
    await tap(t, '登录');
    expect(api.submitted, 'sessions');
    expect(api.payload?['username'], 'guest');
  });
}
