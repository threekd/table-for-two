import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/settings_page.dart';
import 'package:table_for_two/features/account/home_drawer.dart';
import 'package:table_for_two/features/recipes/appearance.dart';

import '../tool/account_trial.dart' show Lab;

class Concurrent extends Lab {
  int writes = 0;
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (method == 'PATCH' && ++writes == 1) {
      member = {...member, 'nickname': '电脑端', 'rev': 2};
      throw const AccountError('冲突', 409, 'revision_conflict');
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

class DirectoryApi extends Lab {
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    expect(method, 'GET');
    if (path == 'me') return active.profile;
    expect(path, 'household/members');
    return {
      'items': [
        member,
        {'id': '2', 'nickname': '大厨', 'avatar_preset': 'rice-shy'},
      ],
    };
  }
}

void main() {
  testWidgets('member directory uses public profiles only', (t) async {
    final api = DirectoryApi()..member['is_admin'] = false;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MemberDirectory(api, api.active, () async {})),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('大厨'), findsOneWidget);
    expect(find.text('我'), findsOneWidget);
    expect(find.byType(AccountPortrait), findsNWidgets(2));
    expect(find.text('邀请加入餐桌'), findsNothing);
  });
  testWidgets('explicitly reconcile nickname and change only the avatar', (
    t,
  ) async {
    final api = Concurrent();
    await t.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          api: api,
          session: api.active,
          display: defaults,
          onUpdate: (_) {},
          onExpired: () async {},
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      await t.ensureVisible(find.text(label));
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    await tap('昵称');
    await t.enterText(find.byType(TextField), '手机端');
    await t.pumpAndSettle();
    await tap('保存昵称');
    expect(find.textContaining('电脑端'), findsWidgets);
    await tap('保留我的');
    expect(api.active.nickname, '手机端');
    await t.tap(find.byType(AccountPortrait).first);
    await t.pumpAndSettle();
    await tap('开心');
    await tap('保存头像');
    expect(api.member['avatar_preset'], 'rice-happy');
    expect(api.active.nickname, '手机端');
  });
  testWidgets('password validation visibility and relogin', (t) async {
    final api = Lab();
    bool done = false;
    await t.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          api: api,
          session: api.active,
          display: defaults,
          onUpdate: (_) {},
          onExpired: () async {},
          passwordFinished: (ok) async {
            done = ok;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('修改密码'));
    await t.tap(find.text('修改密码'));
    await t.pumpAndSettle();
    final fields = find.byType(TextField);
    await t.enterText(fields.first, 'old-password');
    await t.tap(find.byTooltip('显示当前密码'));
    await t.pump();
    expect(t.widget<TextField>(fields.first).obscureText, isFalse);
    await t.enterText(fields.at(1), 'new-password-123');
    await t.enterText(fields.last, 'different');
    await t.pump();
    expect(
      t.widget<FilledButton>(find.byType(FilledButton).last).onPressed,
      isNull,
    );
    await t.enterText(fields.last, 'new-password-123');
    await t.pump();
    await t.ensureVisible(find.text('修改并重新登录'));
    await t.tap(find.text('修改并重新登录'));
    await t.pumpAndSettle();
    expect(done, isTrue);
    expect(t.widget<TextField>(fields.first).controller!.text, isEmpty);
  });
}
