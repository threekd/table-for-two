import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/recipe_style.dart';
import '../account/account_api.dart';
import '../journal/records.dart';
import '../meals/photos.dart';
import 'wishes.dart';

class WishForm extends StatefulWidget {
  const WishForm(this.api, {super.key, required Wish this.original})
    : initial = '',
      onCreated = null;
  const WishForm.inline(
    this.api, {
    super.key,
    required this.initial,
    required ValueChanged<Wish> this.onCreated,
  }) : original = null;
  final ValueChanged<Wish>? onCreated;
  final Wishes api;
  final String initial;
  final Wish? original;
  @override
  State<WishForm> createState() => _WishFormState();
}

class _WishFormState extends State<WishForm> {
  late Wish? base = widget.original;
  late final title = TextEditingController(text: base?.name ?? widget.initial);
  late final note = TextEditingController(text: base?.note);
  late final link = TextEditingController(text: base?.url);
  late String? image = base?.image;
  Uint8List? bytes;
  String? warning;
  bool busy = false, dirty = false, unknown = false;
  Wish? newer;
  bool expanded = false;
  @override
  void dispose() {
    title.dispose();
    note.dispose();
    link.dispose();
    super.dispose();
  }

  void edit(String _) {
    if (!dirty) setState(() => dirty = true);
  }

  String? text(String s) => s.trim().isEmpty ? null : s.trim();
  Future<void> pick(ImageSource src) async {
    setState(() {
      busy = true;
      warning = null;
    });
    try {
      final value = await pickPhoto(src);
      if (mounted && value != null) {
        bytes = value;
        image = null;
        dirty = true;
      }
    } catch (_) {
      warning = '未能读取图片，请检查权限或不带图保存';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verify() async {
    final api = widget.api;
    if (base == null) {
      final matches = await api.similar(title.text);
      if (!mounted) return;
      final again = await ask(
        context,
        '提交结果待核对',
        matches.isEmpty
            ? '未查到同名愿望。请核对后再决定是否重新提交。'
            : '同名愿望不能确定就是本次提交，请核对许愿池。\n\n${matches.map((w) => w.overview).join("\n\n")}',
        '返回修改',
      );
      if (!mounted) return;
      if (again) {
        unknown = false;
      } else {
        warning = '保存结果待确认，请先核对许愿池';
      }
    } else {
      final latest = await api.get(base!.id);
      if (!mounted) return;
      if (latest.name == text(title.text) &&
          latest.note == text(note.text) &&
          latest.url == text(link.text) &&
          latest.image == image) {
        Navigator.pop(context, latest);
        return;
      }
      unknown = false;
      if (latest.rev != base!.rev) {
        newer = latest;
        warning = '对方已修改，草稿已保留';
      } else {
        warning = '还未保存，请核对后再试';
      }
    }
  }

  Future<void> save() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    final name = title.text.trim();
    final url = text(link.text);
    final uri = url == null ? null : Uri.tryParse(url);
    if (name.isEmpty || name.runes.length > 100) {
      setState(() => warning = '请填写 1～100 字的菜名');
      return;
    }
    if (url != null &&
        (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty ||
            url.contains(RegExp(r'\s')))) {
      setState(() => warning = '请填写完整的 HTTP 或 HTTPS 链接');
      return;
    }
    setState(() {
      busy = true;
      warning = null;
    });
    bool sending = false;
    final api = widget.api;
    try {
      if (unknown) {
        await verify();
        return;
      }
      if (base?.name != name) {
        final matches = await api.similar(name, exclude: base?.id);
        if (!mounted) return;
        if (matches.isNotEmpty &&
            !await ask(
              context,
              '已有同名愿望',
              '已经有 ${matches.length} 条「$name」，仍可单独保存。',
              '继续保存',
            )) {
          return;
        }
      }
      if (!mounted) return;
      if (bytes != null && image == null) {
        image = await api.repo.api.uploadImage(api.repo.session, bytes!);
      }
      if (!mounted) return;
      final data = <String, dynamic>{
        'name': name,
        'note': text(note.text),
        'source_url': url,
        'image_id': image,
      };
      sending = true;
      final result = base == null
          ? await api.create(data)
          : await api.change(base!, data);
      if (!mounted) return;
      if (widget.onCreated == null) {
        Navigator.pop(context, result);
      } else {
        title.clear();
        note.clear();
        link.clear();
        bytes = null;
        image = null;
        dirty = false;
        expanded = false;
        widget.onCreated!(result);
      }
    } catch (e) {
      if (!mounted) return;
      if (sending &&
          (uncertain(e) ||
              e is AccountError && e.code == 'revision_conflict')) {
        unknown = true;
        try {
          await verify();
        } catch (err) {
          warning = api.journal.failure(err);
        }
      } else {
        warning = api.journal.failure(e);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inline = widget.onCreated != null;
    final submit = FilledButton(
      onPressed: busy || newer != null ? null : save,
      child: Text(unknown ? '核对保存结果' : '保存愿望'),
    );
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy && ModalRoute.isCurrentOf(context) == true)
          const LinearProgressIndicator(),
        if (newer != null) ...[
          Text('最新版本\n${newer!.overview}'),
          if (newer!.image != null)
            PhotoStrip(widget.api.repo, [newer!.image!], width: 90),
          Wrap(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context, newer),
                child: const Text('采用最新版本'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  base = newer;
                  newer = null;
                  warning = '请核对后再保存';
                }),
                child: const Text('保留我的草稿'),
              ),
            ],
          ),
          const Divider(),
        ],
        AbsorbPointer(
          absorbing: busy || unknown || newer != null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!inline) ...[const PaperRule(), const SizedBox(height: 18)],
              TextField(
                controller: title,
                onChanged: edit,
                maxLength: 100,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                  ),
                  labelText: '想吃什么？',
                  hintText: '菜名（必填）',
                ),
              ),
              if (!inline || expanded) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  onChanged: edit,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                    ),
                    labelText: '备注（可选）',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: link,
                  onChanged: edit,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                    ),
                    labelText: '视频或原文链接（可选）',
                  ),
                ),
                const SizedBox(height: 16),
                if (bytes != null)
                  Image.memory(
                    bytes!,
                    height: 160,
                    cacheWidth: 600,
                    errorBuilder: (_, _, _) => const Text('无法预览图片'),
                  )
                else if (image != null)
                  PhotoStrip(widget.api.repo, [image!]),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () => pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_outlined),
                      label: const Text('从相册选'),
                    ),
                    TextButton.icon(
                      onPressed: () => pick(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('拍照'),
                    ),
                    if (bytes != null || image != null)
                      TextButton(
                        onPressed: () => setState(() {
                          image = null;
                          bytes = null;
                          dirty = true;
                        }),
                        child: const Text('移除图片'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),

        if (warning != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              warning!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (inline)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => setState(() => expanded = !expanded),
                icon: Icon(expanded ? Icons.expand_less : Icons.add, size: 18),
                label: Text(expanded ? '收起补充信息' : '备注、链接和照片'),
              ),
              submit,
            ],
          ),
      ],
    );
    return PopScope(
      canPop: !busy && !dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || busy) return;
        if (await ask(
              context,
              '离开许愿？',
              unknown ? '保存结果尚未确认，请先查看许愿池。' : '未保存的修改会丢失。',
              '离开',
            ) &&
            context.mounted) {
          Navigator.pop(context);
        }
      },

      child: inline
          ? fields
          : Scaffold(
              appBar: AppBar(
                centerTitle: true,
                title: const PaperTitle('编辑愿望'),
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(18),
                        child: fields,
                      ),
                    ),
                    Padding(padding: const EdgeInsets.all(10), child: submit),
                  ],
                ),
              ),
            ),
    );
  }
}
