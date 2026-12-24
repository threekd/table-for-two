import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/main.dart';

class FakeApi extends AccountApi {
  FakeApi() : super(Dio(), const FlutterSecureStorage());
  @override
  Future<Json?> saved() async => {
    'origin': 'https://test.example',
    'token': 'test',
  };
  @override
  Future<Session> restore(String origin, String token) async =>
      Session(origin, token, {
        'member': {'nickname': '桃子', 'is_admin': false},
        'household': {'name': '小厨房'},
      });
  @override
  Future<void> remember(String origin, {String? token}) async {
    expect(token, isNull);
  }

  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'dishes') return {'items': [], 'next_cursor': null};
    expect(path, 'sessions/current');
    expect(method, 'DELETE');
    expect(session?.token, 'test');
    return {};
  }
}

void main() {
  test('invitation must be a fragment on an allowed origin', () {
    final token = 'a' * 43;
    expect(parseInvitation('https://food.example/#invite=$token'), (
      origin: 'https://food.example',
      token: token,
    ));
    for (final input in [
      'http://bad.example/#invite=$token',
      'https://user@food.example/#invite=$token',
      'https://food.example/?invite=$token',
      'https://food.example/#invite=foo',
      'https://food.example/api#invite=$token',
    ]) {
      expect(parseInvitation(input), isNull);
    }
  });
  test('reject cross-instance session before any request', () async {
    final api = AccountApi(Dio(), const FlutterSecureStorage());
    await expectLater(
      api.call(
        'https://other.example',
        'me',
        session: const Session('https://home.example', 'token', {}),
      ),
      throwsA(isA<AccountError>()),
    );
  });
  testWidgets('restore member, no invite button, logout', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountApiProvider.overrideWithValue(FakeApi())],
        child: const MainApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('餐桌账号'));
    await tester.pumpAndSettle();
    expect(find.text('小厨房'), findsWidgets);
    expect(find.text('邀请加入餐桌'), findsNothing);
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
