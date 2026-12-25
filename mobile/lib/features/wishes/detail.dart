import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/recipe_style.dart';
import '../account/account_api.dart';
import '../journal/records.dart';
import 'form.dart';
import 'history.dart';
import 'wishes.dart';

class WishDetail extends StatefulWidget {
  const WishDetail(this.api, this.initial, {super.key});
  final Wishes api;
  final Wish initial;
  @override
  State<WishDetail> createState() => _WishDetailState();
}

class _WishDetailState extends State<WishDetail> {
  Wishes get api => widget.api;
  late Wish wish = widget.initial;
  bool busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final latest = await api.get(wish.id);
      if (mounted) wish = latest;
    } catch (e) {
      if (mounted) message = api.journal.failure(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(Json fields) => write(() => api.change(wish, fields));
  Future<void> write(Future<Wish> Function() save) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final updated = await save();
      if (mounted) wish = updated;
    } catch (e) {
      if (!mounted) return;
      if (e is AccountError &&
          e.code == 'name_taken' &&
          e.relatedIds.isNotEmpty) {
        try {
          final d = await api.repo.detail(e.relatedIds.first);
          if (mounted &&
              await ask(
                context,
                '已有同名菜品',
                '是否关联「${d.name}」？原菜谱会保留。',
                '关联已有菜品',
              ) &&
              mounted) {
            busy = false;
            await change({'dish_id': d.id});
          }
        } catch (err) {
          if (mounted) message = api.journal.failure(err);
        }
      } else if (uncertain(e) || e is AccountError && e.status == 409) {
        try {
          final latest = await api.get(wish.id);
          if (!mounted) return;
          wish = latest;
          message = uncertain(e)
              ? '提交回执丢失，已读取最新愿望，请核对结果。'
              : api.journal.failure(e);
        } catch (err) {
          if (mounted) message = api.journal.failure(err);
        }
      } else {
        message = api.journal.failure(e);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit() async {
    final result = await pushPage<Wish>(context, WishForm(api, original: wish));
    if (!mounted) return;
    if (result == null) {
      await refresh();
    } else {
      setState(() {
        wish = result;
        message = null;
      });
    }
  }

  Future<void> choose() async {
    final d = await chooseDish(context, api.journal);
    if (!mounted || d == null || d.id == wish.dish?.id) return;
    if (wish.item != null &&
        !await ask(context, '更换关联菜品？', '原食记链接将解除，实现日期会保留。', '确认更换')) {
      return;
    }
    if (mounted) {
      await change({
        'dish_id': d.id,
        if (wish.item != null) 'fulfilled_item_id': null,
      });
    }
  }

  Future<void> convert() async {
    var name = wish.name;
    bool reuse = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('创建下架菜品'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  onChanged: (v) => update(() => name = v),
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: '菜名'),
                ),
                if (wish.image != null)
                  CheckboxListTile(
                    value: reuse,
                    onChanged: (v) => update(() => reuse = v == true),
                    title: const Text('用愿望图片做封面'),
                  ),
                const Text('新菜先下架，之后可在 Web 端补齐菜谱。'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('创建并关联'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      await write(() => api.convert(wish, name.trim(), reuse));
    }
  }

  Future<void> unlink({required bool dish}) async {
    if (await ask(
          context,
          dish ? '解除菜品关联？' : '解除食记关联？',
          dish ? '也会解除已有的食记链接，保留实现日期。' : '保留关联菜品和实现日期。',
          '确认解除',
        ) &&
        mounted) {
      await change(dish ? {'dish_id': null} : {'fulfilled_item_id': null});
    }
  }

  Future<void> progress(String next) async {
    if (next == wish.state) return;
    if (next == 'fulfilled') {
      await fulfill();
      return;
    }
    if (wish.state == 'fulfilled' &&
        !await ask(context, '取消实现？', '将清除实现日期和食记链接，保留关联菜品。', '确认取消实现')) {
      return;
    }
    if (mounted) await change({'state': next});
  }

  Future<void> linkMeal() async {
    final actual = await pushPage<Actual>(context, WishHistory(api, wish));
    if (!mounted || actual == null) return;
    if (await ask(
          context,
          '确认关联食记？',
          '${actual.date} · ${actual.meal} · ${actual.name}\n保留原实现日期 ${wish.date}。${wish.dish == null ? "同时关联这道菜。" : ""}',
          '确认关联',
        ) &&
        mounted) {
      await change({'fulfilled_item_id': actual.id});
    }
  }

  Future<void> fulfill() async {
    final done = wish.state == 'fulfilled';
    String? chosen = wish.date;
    Actual? item;
    final today = api.journal.table.today;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(done ? '修改实现记录' : '标记已实现'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text(chosen ?? item?.date ?? '家庭今天'),
                  onPressed: () async {
                    final last = DateTime.parse(
                      today ??
                          DateTime.now().toIso8601String().substring(0, 10),
                    );
                    final initial = DateTime.parse(
                      chosen ?? item?.date ?? today ?? last.toIso8601String(),
                    );
                    final picked = await showDatePicker(
                      context: ctx,
                      firstDate: DateTime(1),
                      lastDate: last.isBefore(initial) ? initial : last,
                      initialDate: initial,
                    );
                    if (ctx.mounted && picked != null) {
                      update(
                        () =>
                            chosen = picked.toIso8601String().substring(0, 10),
                      );
                    }
                  },
                ),
                if (item != null)
                  Text('${item!.date} · ${item!.meal} · ${item!.name}'),
                TextButton(
                  onPressed: () async {
                    final result = await pushPage<Actual>(
                      context,
                      WishHistory(api, wish),
                    );
                    if (ctx.mounted && result != null) {
                      update(() => item = result);
                    }
                  },
                  child: Text(
                    item == null && wish.item == null ? '关联食记' : '更换食记',
                  ),
                ),
                if (item != null)
                  TextButton(
                    onPressed: () => update(() => item = null),
                    child: const Text('撤销本次选择'),
                  ),
                if (item == null && wish.item == null)
                  const Text('可以先只记日期，以后再关联食记。'),
                if (item != null && wish.dish == null) const Text('也会关联所选菜品。'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存实现记录'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || save != true) return;
    await change({
      'state': 'fulfilled',
      'fulfilled_date': ?chosen,
      'fulfilled_item_id': ?item?.id,
    });
  }

  Future<void> openLink() async {
    try {
      final url = Uri.parse(wish.url!);
      if (['http', 'https'].contains(url.scheme) &&
          url.host.isNotEmpty &&
          await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => message = '无法打开参考链接');
  }

  @override
  Widget build(BuildContext context) {
    final style = RecipeStyle.of(context);
    final d = wish.dish;
    final done = wish.state == 'fulfilled';
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const PaperTitle('愿望详情'),
        actions: [
          TextButton(onPressed: busy ? null : edit, child: const Text('编辑')),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy && ModalRoute.isCurrentOf(context) == true)
              const LinearProgressIndicator(),
            if (message != null)
              TextButton(
                onPressed: busy ? null : refresh,
                child: Text('$message · 刷新'),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(18),
                  children: [
                    AbsorbPointer(
                      absorbing: busy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const PaperRule(),
                          const SizedBox(height: 18),
                          Text(wish.name, style: style.heading(26)),
                          if (wish.archived) const Text('已归档'),
                          if (wish.image != null)
                            PhotoStrip(api.repo, [wish.image!], width: 232),
                          if (wish.note != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(wish.note!),
                            ),
                          if (wish.url != null)
                            TextButton.icon(
                              onPressed: openLink,
                              icon: const Icon(Icons.open_in_new),
                              label: Text(
                                wish.url!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          const SizedBox(height: 12),
                          Text('愿望进度', style: style.heading(19)),
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final e in states.entries)
                                ChoiceChip(
                                  label: Text(e.value),
                                  selected: wish.state == e.key,
                                  onSelected: (_) => progress(e.key),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const PaperRule(),
                          const SizedBox(height: 14),
                          Text('关联的菜品', style: style.heading(19)),
                          const SizedBox(height: 8),
                          if (d == null) ...[
                            FilledButton(
                              onPressed: choose,
                              child: const Text('关联菜品'),
                            ),
                            OutlinedButton(
                              onPressed: convert,
                              child: const Text('创建下架菜品'),
                            ),
                          ] else ...[
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(d.name, style: style.heading(20)),
                              subtitle: Text(
                                d.hasSteps ? '查看菜谱' : '待补充菜谱 · 请在 Web 端整理',
                              ),
                              onTap: d.hasSteps
                                  ? () async {
                                      await api.read(d.id);
                                      if (mounted) refresh();
                                    }
                                  : null,
                              trailing: d.hasSteps
                                  ? const Icon(Icons.menu_book_outlined)
                                  : null,
                            ),
                            Wrap(
                              children: [
                                TextButton(
                                  onPressed: choose,
                                  child: const Text('更换菜品'),
                                ),
                                TextButton(
                                  onPressed: () => unlink(dish: true),
                                  child: const Text('解除菜品关联'),
                                ),
                              ],
                            ),
                          ],
                          if (done) ...[
                            const PaperRule(),
                            Text(
                              '实现日期 · ${wish.date}',
                              style: style.heading(18),
                            ),
                            if (wish.meal != null) ...[
                              FilledButton(
                                onPressed: () async {
                                  await api.showMeal(wish.meal!);
                                  if (mounted) refresh();
                                },
                                child: const Text('查看食记'),
                              ),
                              TextButton(
                                onPressed: () => unlink(dish: false),
                                child: const Text('解除食记关联'),
                              ),
                            ],
                            if (wish.meal == null)
                              FilledButton(
                                onPressed: linkMeal,
                                child: const Text('关联食记'),
                              ),
                            OutlinedButton(
                              onPressed: fulfill,
                              child: const Text('修改实现记录'),
                            ),
                          ],
                          const SizedBox(height: 18),
                          TextButton(
                            onPressed: () async {
                              await change({'archived': !wish.archived});
                              if (context.mounted && message == null) {
                                Navigator.pop(context);
                              }
                            },
                            child: Text(wish.archived ? '恢复愿望' : '归档愿望'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
