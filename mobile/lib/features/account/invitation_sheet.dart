import 'package:material_ui/material_ui.dart';

import '../../design/feedback.dart';
import '../../design/recipe_style.dart';
import 'account_api.dart';
import 'connect_page.dart';
import 'entry_ui.dart';
import 'scan_page.dart';
import 'discovery.dart';

typedef CheckedInvite = ({InvitationLink link, String family});

class InvitationSheet extends StatefulWidget {
  const InvitationSheet(
    this.api,
    this.probe,
    this.origin,
    this.initial, {
    super.key,
  });
  final AccountApi api;
  final Probe probe;
  final String origin, initial;
  @override
  State<InvitationSheet> createState() => _InvitationSheetState();
}

class _InvitationSheetState extends State<InvitationSheet> {
  final field = TextEditingController();
  String? error;
  bool busy = false;
  InvitationLink? parsed;
  @override
  void initState() {
    super.initState();
    if (widget.initial.isNotEmpty) read(widget.initial);
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void read(String raw) {
    final url = sharedLink(raw);
    parsed = parseInvitation(url ?? '');
    if (parsed != null) field.clear();
    error = raw.isEmpty || parsed != null ? null : '请粘贴一条完整的餐桌邀请链接';
  }

  Future<void> check() async {
    FocusScope.of(context).unfocus();
    final link = parsed;
    if (link == null) {
      setState(() => error = '请粘贴一条完整的餐桌邀请链接');
      return;
    }
    if (busy) return;
    try {
      if (link.origin != widget.origin) {
        final ok = await confirmNote(
          context,
          title: '确认邀请来源',
          explanation: '邀请服务器\n${link.origin}\n仅在信任此服务器时继续。',
          action: '继续检查',
          keep: '取消',
        );
        if (!ok || !mounted) return;
      }
      setState(() {
        busy = true;
        error = null;
      });
      final state = await widget.probe(endpoint(link.origin)!);
      if (!mounted) return;
      if (state != ConnectionStatus.ready) {
        throw AccountError(
          state == ConnectionStatus.empty ? '这张餐桌尚未创建' : state.message,
        );
      }
      final result = await widget.api.call(
        link.origin,
        'invitations/inspect',
        data: {'token': link.token},
      );
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        Navigator.pop<CheckedInvite>(context, (
          link: link,
          family: result['household_name'] as String,
        ));
      }
    } on AccountError catch (e) {
      error = e.message;
    } catch (_) {
      error = '检查邀请失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    header: const SheetTitle('使用邀请'),
    body: SingleChildScrollView(
      child: AbsorbPointer(
        absorbing: busy,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (parsed == null)
              EntryField(
                '邀请链接',
                field,
                const PenIcon('invite', Icons.mail_outline),
                paste: true,
                secret: true,
                hint: '粘贴邀请链接',
                submit: check,
                changed: (value) => setState(() => read(value)),
              )
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(parsed!.origin),
                subtitle: const Text('已识别邀请链接'),
                trailing: IconButton(
                  tooltip: '清空邀请',
                  onPressed: () => setState(() => read('')),
                  icon: const Icon(Icons.close),
                ),
              ),
            if (error != null) entryNote(error!),
            EntryAction(busy ? '检查中…' : '检查邀请', check, loading: busy),
            TextButton(
              onPressed: () async {
                final raw = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(builder: (_) => const ScanPage()),
                );
                if (mounted && raw != null && raw.isNotEmpty) {
                  setState(() => read(raw));
                  if (parsed != null) await check();
                }
              },
              child: const Text('扫描邀请二维码'),
            ),
          ],
        ),
      ),
    ),
  );
}
