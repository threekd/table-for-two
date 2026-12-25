// Offline visual acceptance. This entry point is never imported by lib/main.dart.
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_for_two/design/recipe_style.dart';
import 'package:table_for_two/design/feedback.dart';
import 'package:table_for_two/features/account/account_api.dart';
import 'package:table_for_two/features/recipes/library.dart';

void main() {
  if (!const bool.fromEnvironment('dart.vm.product')) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: RecipeStyle.theme(Appearance.journal),
        home: const Gallery(),
      ),
    );
  }
}

const labSession = Session(
  'https://demo.invalid',
  'demo',
  {
    'household': {'name': '两个人的餐桌'},
    'member': {'nickname': '小满', 'is_admin': false},
  },
  {'favorites', 'menu_filters', 'meal_table', 'journal', 'wishes'},
);

class LabApi extends AccountApi {
  LabApi({this.empty = false, this.stress = false})
    : super(Dio()..close(force: true), const FlutterSecureStorage());
  final bool empty, stress;
  final liked = <int>{0, 1};
  static const groups = [0, 1, 1, 2, 0, 0, 4, 2, 1, 0, 1, 5, 4, 6];
  static const labels = ['快手', '清淡', '鸡肉', '猪肉', '蔬菜', '虾', '菌菇', '下饭'];
  static const dishTags = [
    [2, 7],
    [0, 4],
    [0, 1, 4],
    [0, 4],
    [3, 4],
    [3],
    [1, 5, 6],
    [0, 4],
    [0, 1, 4],
    [3],
    [0, 1, 4],
    <int>[],
    [1],
    <int>[],
  ];
  static const dishes = [
    '可乐鸡翅',
    '小炒茄子',
    '手撕包菜',
    '洋葱炒鸡蛋',
    '竹笋炒肉',
    '糖醋排骨',
    '虾仁三鲜汤',
    '番茄炒蛋',
    '蒜蓉西兰花',
    '红烧肉',
    '凉拌黄瓜',
    '扬州炒饭',
    '紫菜蛋花汤',
    '小笼包',
  ];
  String name(int i) => stress ? '家常版少油少盐超长菜名测试 · ${dishes[i]}' : dishes[i];
  Json meal(int day) {
    final items = [
      for (int j = 0; j < (stress ? 14 : 4); j++)
        {
          'id': '$j',
          'dish_id': '${(j + day) % 14}',
          'name': name((j + day) % 14),
          'has_steps': true,
          'is_skipped': false,
          'is_listed': true,
          'note': j == 0 ? '少放一点糖' : null,
        },
    ];
    return {
      'id': '$day',
      'rev': 1,
      'meal_date': '2026-12-${25 - day}',
      'kind': 'dinner',
      'status': day == 0 ? 'active' : 'completed',
      'created_at': '2026-12-25T12:00:00Z',
      'items': items,
      'item_count': items.length,
      'dish_names': [for (final i in items) i['name']],
    };
  }

  @override
  Future<Json> call(
    String origin,
    String path, {
    String method = 'POST',
    Json? data,
    Session? session,
  }) async {
    final uri = Uri.parse(path), q = uri.queryParameters;
    final names = uri.path == 'tags'
        ? labels
        : [
            '荤菜',
            '素菜',
            '蛋类',
            '水产',
            '汤羹',
            '主食',
            '早餐',
            '零食',
            if (stress) '第一次尝试的创意料理',
          ];
    if (uri.path.endsWith('/favorite')) {
      final index = int.parse(uri.pathSegments[1]);
      if (data!['is_favorite'] == true) {
        liked.add(index);
      } else {
        liked.remove(index);
      }
      return {'dish_id': '$index', 'is_favorite': liked.contains(index)};
    }
    switch (uri.path) {
      case 'tags':
      case 'categories':
        return {
          'items': [
            for (int i = 0; i < names.length; i++)
              {'id': '$i', 'name': names[i]},
          ],
        };
      case 'meals':
        return {
          'household_today': '2026-12-25',
          'items': [if (!empty && !q.containsKey('before_date')) meal(0)],
        };
      case 'meals/0':
        if (method == 'GET') return meal(0);
      case 'journal':
        return {
          'total': empty ? 0 : 5,
          'items': [
            if (!empty)
              for (int i = 1; i <= 5; i++)
                {...meal(i), 'meal_id': '$i', 'dishes': meal(i)['items']},
          ],
        };
      case 'dishes':
        return {
          'items': [
            if (!empty)
              for (int i = 0; i < dishes.length; i++)
                if (name(i).contains(q['q'] ?? '') &&
                    (q['favorites_only'] != 'true' || liked.contains(i)) &&
                    (uri.queryParametersAll['tag_ids'] ?? <String>[]).every(
                      (id) => dishTags[i].contains(int.tryParse(id)),
                    ) &&
                    (q['category_id'] == null ||
                        q['category_id'] == '${groups[i]}'))
                  {
                    'name': name(i),
                    'id': '$i',
                    'rev': 1,
                    'has_steps': true,
                    'main_ingredients': [
                      const [
                        '鸡翅中 · 可乐',
                        '茄子',
                        '包菜',
                        '洋葱 · 鸡蛋',
                        '竹笋 · 五花肉',
                        '排骨',
                        '虾仁',
                        '番茄',
                        '西兰花',
                        '五花肉',
                        '黄瓜',
                        '米饭',
                        '紫菜',
                        '面粉',
                      ][i],
                    ],
                    'is_favorite': liked.contains(i),
                    'category': {'name': names[groups[i]]},
                    'tags': [
                      for (final tag in dishTags[i]) {'name': labels[tag]},
                    ],
                    if (i == 0) 'summary': '鸡翅煎至两面微黄，再用可乐小火慢煮，最后收汁。',
                  },
          ],
        };
    }
    throw const AccountError('离线样例仅供浏览');
  }
}

Widget sample(LabApi api) => RecipeLibrary(
  api: api,
  session: labSession,
  account: const SizedBox(),
  onExpired: () async {},
);

class Gallery extends StatelessWidget {
  const Gallery({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('手账视觉验收 · 离线')),
    body: Paper(
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Center(child: Brand(word: true, width: 60)),
          for (final mode in ['四个首页', '首次使用', '长菜名与长餐次'])
            FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => sample(
                    LabApi(empty: mode == '首次使用', stress: mode == '长菜名与长餐次'),
                  ),
                ),
              ),
              child: Text(mode),
            ),
          const PaperTitle('操作反馈'),
          Wrap(
            children: [
              for (int i = 1; i <= 6; i++)
                TextButton(
                  onPressed: () => feedbackNote(context, '操作反馈', face: i),
                  child: Brand(face: i),
                ),
            ],
          ),
          const PaperTitle('功能图标'),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final name in inkIcons.split(' '))
                Tooltip(message: name, child: PenIcon(name, Icons.info)),
            ],
          ),
          const PaperTitle('菜品插画'),
          Wrap(
            children: [
              for (int i = 1; i <= 36; i++)
                SizedBox(width: 86, height: 72, child: FoodArt(i)),
            ],
          ),
          const PaperTitle('空状态'),
          Wrap(children: [for (int i = 1; i <= 8; i++) Scene(i, width: 150)]),
          const PaperTitle('便签与胶带'),
          Wrap(children: [for (int i = 0; i < 6; i++) Tape(index: i)]),
        ],
      ),
    ),
  );
}
