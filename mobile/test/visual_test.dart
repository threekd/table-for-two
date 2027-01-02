import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/feedback.dart';
import 'package:table_for_two/design/recipe_style.dart';

import '../tool/visual_lab.dart' as lab;

void main() {
  testWidgets('pending action does not flash or imply failure', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PendingAction('确认', operation: '正在加入餐桌…')),
      ),
    );
    await t.pump(const Duration(milliseconds: 299));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.pump(const Duration(milliseconds: 700));
    expect(find.text('正在加入餐桌…'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.text('仍在等待结果…'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('confirmation wraps and sheet scrolls above a high keyboard', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 684);
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      MaterialApp(
        theme: RecipeStyle.theme(Appearance.journal),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => confirmNote(
                ctx,
                title: '放弃这次修改？',
                explanation: '放弃后无法找回这次修改的内容。',
                action: '确认放弃',
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('打开'));
    await t.pumpAndSettle();
    await t.tap(find.text('继续编辑'));
    await t.pumpAndSettle();
    expect(find.text('确认放弃'), findsNothing);
    t.view.physicalSize = const Size(684, 320);
    t.view.viewInsets = const FakeViewPadding(bottom: 200);
    await t.pumpWidget(
      const MaterialApp(
        home: Material(
          child: SheetFrame(
            header: SheetTitle('口味备注'),
            body: SingleChildScrollView(child: TextField(maxLines: 5)),
            footer: Text('保存备注'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('保存备注'));
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text('保存备注')).dy, lessThanOrEqualTo(120));
    expect(t.takeException(), isNull);
  });
  test('art prefers the dish name and handles unknown food', () {
    expect(dishArt('洋葱炒鸡蛋', ['牛肉']), 14);
    expect(dishArt('番茄炒蛋'), 15);
    expect(dishArt('今日特供', ['排骨']), 3);
    expect(dishArt('今日特供'), 36);
    expect(inkIcons.split(' ').toSet(), hasLength(58));
  });
  for (final (mode, width, height, scale) in [
    ('normal', 390, 844, 1.0),
    ('large', 320, 640, 1.6),
    ('empty', 320, 640, 1.0),
    ('small', 320, 684, 1.0),
    ('regular', 360, 800, 1.0),
    ('wide', 412, 915, 1.0),
    ('tall', 432, 960, 1.0),
    ('minimal', 360, 800, 1.0),
    for (final ratio in [1.15, 1.3, 1.5]) ('scaled', 360, 800, ratio),
  ]) {
    testWidgets('four home pages $mode ${width}x$height @$scale', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), height.toDouble());
      addTearDown(t.view.reset);
      final api = lab.LabApi(empty: mode == 'empty', stress: mode == 'large');
      await t.pumpWidget(
        MaterialApp(
          theme: RecipeStyle.theme(
            mode == "minimal" ? Appearance.minimal : Appearance.journal,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: lab.sample(api),
        ),
      );
      await t.pumpAndSettle();
      if (mode == 'normal') {
        expect(find.text('可乐鸡翅'), findsOneWidget);
        final favorites = find.text('只看收藏');
        final tags = find.text('标签');
        final chevron = find.byWidgetPredicate(
          (w) => w is PenIcon && w.name == 'down',
        );
        expect(t.getCenter(tags).dy, closeTo(t.getCenter(favorites).dy, 1));
        expect(t.getRect(tags).right, lessThan(t.getCenter(chevron.first).dx));
        for (final label in [favorites, tags]) {
          final target = find
              .ancestor(of: label, matching: find.byType(InkWell))
              .first;
          expect(t.getSize(target).height, greaterThanOrEqualTo(48));
        }
        await t.tap(favorites);
        await t.pumpAndSettle();
        expect(find.text('手撕包菜'), findsNothing);
        await t.tap(favorites);
        await t.pumpAndSettle();
        expect(find.text('手撕包菜'), findsOneWidget);
        await t.tap(find.byTooltip('选择可乐鸡翅'));
        await t.pumpAndSettle();
        expect(find.text('已选 1 道菜'), findsOneWidget);
      }
      for (final label in ['餐桌', '菜谱', '食记', '菜单']) {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        if (mode != 'empty' && label == '菜谱') {
          expect(find.text('本餐菜谱'), findsNothing);
          expect(find.byTooltip('搜索菜谱'), findsOneWidget);
        }
        if (mode != 'empty' && label == '食记') {
          expect(find.text('食记日历'), findsNothing);
          expect(find.byTooltip('补记'), findsOneWidget);
        }
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
