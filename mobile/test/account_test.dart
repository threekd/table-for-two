import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/settings_page.dart';
import 'package:table_for_two/features/recipes/appearance.dart';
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

class SwitchedApi extends AccountApi {
  SwitchedApi() : super(Dio(), const FlutterSecureStorage());
  int calls = 0;
  @override
  Future<Json?> saved() async => {
    'origin': 'https://home.example',
    'token': 'old',
    'instance_key': 'original',
  };
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    calls++;
    expect(path, 'instance');
    expect(session, isNull);
    return {
      'api_majors': [1],
      'instance_key': 'another',
      'initialized': true,
    };
  }
}

class Editable extends FakeApi {
  bool changed = false;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'me') {
      expect(method, 'PATCH');
      expect(data?['nickname'], '新昵称');
      return {
        'member': {'nickname': '新昵称', 'is_admin': false},
        'household': {'name': '小厨房'},
      };
    }
    if (path == 'me/password') {
      expect(data?['new_password'], 'new-password-123');
      changed = true;
      return {};
    }
    return super.call(
      origin,
      path,
      method: method,
      data: data,
      session: session,
    );
  }
}

void main() {
  testWidgets(
    'personal settings protect drafts and share reading preferences',
    (t) async {
      final api = FakeApi();
      final session = await api.restore('https://test.example', 'test');
      var options = defaults;
      var signedOut = false;
      await t.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            api: api,
            session: session,
            display: options,
            onDisplayChanged: (value) => options = value,
            onUpdate: (_) {},
            onExpired: () async {
              signedOut = true;
            },
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('昵称');
      await t.enterText(find.byType(TextField).first, '修改中');
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap('继续编辑');
      expect(find.text('修改中'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap('放弃修改');
      await tap('菜谱字号');
      await tap('大号');
      await t.pageBack();
      await t.pumpAndSettle();
      expect(options.size, PrintSize.large);
      expect(find.text('修改中'), findsNothing);
      await tap('退出登录');
      await tap('取消');
      expect(signedOut, isFalse);
      await tap('退出登录');
      await tap('确认退出');
      expect(signedOut, isTrue);
    },
  );
  test('reset links are bound to the selected server and fragment', () {
    const origin = 'https://food.example';
    final token = 'a' * 43;
    expect(resetToken('$origin/#reset=$token', origin), token);
    expect(resetToken('https://another.example/#reset=$token', origin), isNull);
    expect(resetToken('$origin/?reset=$token', origin), isNull);
    expect(resetToken('$origin/#invite=$token', origin), isNull);
  });
  test('same address replacement is detected before sending bearer', () async {
    final api = SwitchedApi();
    await expectLater(
      api.restore('https://home.example', 'old'),
      throwsA(isA<AccountError>()),
    );
    expect(api.calls, 1);
  });
  testWidgets('personal settings update and password forces sign-in', (
    tester,
  ) async {
    final api = Editable();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountApiProvider.overrideWithValue(api)],
        child: const MainApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('餐桌账号'));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('账号与设置');
    expect(find.text('家庭成员'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '新昵称');
    await tap('保存设置');
    expect(find.text('已保存设置'), findsOneWidget);
    await tap('修改密码');
    await tester.enterText(find.byType(TextField).first, 'old-password-123');
    await tester.enterText(find.byType(TextField).last, 'new-password-123');
    await tap('修改并重新登录');
    expect(api.changed, isTrue);
    expect(find.text('欢迎回来'), findsOneWidget);
  });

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
