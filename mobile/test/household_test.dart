import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/account/home_drawer.dart';
import 'package:table_for_two/features/recipes/appearance.dart';
import 'package:table_for_two/features/recipes/recipe_view.dart';

import '../tool/account_trial.dart' show Lab;

class TableApi extends Lab {
  bool revoked = false, conflict = false;
  AccountError? invitationFailure;
  final requests = <Json>[];
  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    if (path == 'instance') {
      return {
        'api_majors': [1],
        'initialized': true,
        'instance_key': 'other',
      };
    }
    if (path.startsWith('admin/invitations') && method == 'GET') {
      return {
        'items': [
          {
            'id': '7',
            'created_at': '2026-12-10T00:00:00Z',
            'expires_at': '2026-12-11T00:00:00Z',
            'status': revoked ? 'revoked' : 'active',
          },
        ],
      };
    }
    if (method == 'DELETE') {
      expect(path, 'admin/invitations/7');
      revoked = true;
      return {};
    }
    if (method == 'PATCH' && conflict) {
      conflict = false;
      household = {...household, 'rev': 2, 'timezone': 'UTC'};
      throw const AccountError('冲突', 409, 'revision_conflict');
    }
    if (method == 'POST') {
      requests.add({'path': path, ...?data});
      if (path == 'admin/invitations' && invitationFailure != null) {
        throw invitationFailure!;
      }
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

Future<void> tap(WidgetTester t, String text) async {
  final f = find.text(text).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> setup(WidgetTester t, TableApi api) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: MemberDirectory(api, api.active, () async {})),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  for (final failure in [
    const AccountError('有效邀请已变化，请核对后重新邀请', 409, 'invites_changed'),
    const AccountError('超时'),
  ]) {
    testWidgets(
      'never replay replace invitation on ${failure.code ?? "timeout"}',
      (t) async {
        final api = TableApi()..invitationFailure = failure;
        await setup(t, api);
        await tap(t, '邀请加入餐桌');
        await tap(t, '替换全部邀请');
        expect(api.requests.single, {
          'path': 'admin/invitations',
          'expected_active': ['7'],
          'replace_active': true,
        });
        expect(find.text('复制邀请链接'), findsNothing);
        expect(
          find.textContaining(failure.status == 409 ? '有效邀请已变化' : '未能确认操作结果'),
          findsOneWidget,
        );
      },
    );
  }
  testWidgets('server address change is not treated as a healthy connection', (
    t,
  ) async {
    final api = TableApi();
    await t.pumpWidget(MaterialApp(home: ServerPage(api, api.active)));
    await t.pumpAndSettle();
    expect(find.text('餐桌已更换，请重新登录'), findsOneWidget);
    expect(find.text('已连接'), findsNothing);
  });
  testWidgets('invite protects active grants, history revokes once', (t) async {
    final api = TableApi();
    await setup(t, api);
    await tap(t, '邀请加入餐桌');
    await tap(t, '取消');
    expect(api.requests, isEmpty);
    await tap(t, '邀请加入餐桌');
    await tap(t, '保留并新增');
    expect(api.requests.single, {
      'path': 'admin/invitations',
      'expected_active': ['7'],
      'replace_active': false,
    });
    expect(find.text('复制邀请链接'), findsOneWidget);
    await tap(t, '完成');
    await tap(t, '邀请记录');
    await tap(t, '撤销');
    await tap(t, '撤销邀请');
    expect(find.text('已撤销'), findsOneWidget);
    expect(find.text('撤销'), findsNothing);
  });
  testWidgets('conflict keeps local name and merges updated timezone', (
    t,
  ) async {
    final api = TableApi()..conflict = true;
    await setup(t, api);
    await tap(t, '编辑餐桌');
    await t.enterText(find.byType(TextField).first, '两碗饭');
    await t.pump();
    await tap(t, '保存修改');
    await tap(t, '保留我的修改');
    await tap(t, '保存修改');
    expect(api.household['timezone'], 'UTC');
    expect(find.text('两碗饭'), findsOneWidget);
  });
  testWidgets('password reset is scoped to non-admin member', (t) async {
    final api = TableApi();
    await setup(t, api);
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await tap(t, '帮助重置密码');
    expect(api.requests, isEmpty);
    await tap(t, '生成链接');
    expect(api.requests.single['path'], 'admin/members/2/password-resets');
    expect(find.text('复制重置链接'), findsOneWidget);
  });
  testWidgets('quick reading sheet hides reset until progress exists', (
    t,
  ) async {
    final state = ReadingState();
    bool reset = false;
    state.reset = () => reset = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: ctx,
                isScrollControlled: true,
                builder: (_) => AppearanceSheet(
                  reader: state,
                  initial: defaults,
                  onChanged: (_) {},
                ),
              ),
              child: const Text('Aa'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Aa');
    expect(find.text('重置本菜阅读进度'), findsNothing);
    await t.tap(find.byTooltip('关闭'));
    await t.pumpAndSettle();
    state.bookmark = 4;
    await tap(t, 'Aa');
    await tap(t, '重置本菜阅读进度');
    await tap(t, '取消');
    expect(reset, isFalse);
    await tap(t, '重置本菜阅读进度');
    await tap(t, '确认重置');
    expect(reset, isTrue);
  });
  testWidgets('accessible preview and preference reset on small screen', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 580);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    var value = defaults;
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 580),
            textScaler: TextScaler.linear(1.7),
          ),
          child: AppearanceSheet(
            initial: value,
            fullPage: true,
            showTheme: true,
            onChanged: (v) => value = v,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, '现代极简');
    await tap(t, '特大');
    expect(value.size, PrintSize.extra);
    await tap(t, '恢复默认设置');
    await tap(t, '确认恢复');
    expect(value, defaults);
  });
}
