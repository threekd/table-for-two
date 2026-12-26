part of 'settings_page.dart';

class _ChangePassword extends StatefulWidget {
  const _ChangePassword(this.host, this.session);
  final SettingsPage host;
  final Session session;
  @override
  State<_ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends State<_ChangePassword> {
  final fields = List.generate(3, (_) => TextEditingController());
  final visible = [false, false, false], checked = [false, false, false];
  bool busy = false, wrong = false, unknown = false;
  String? message;
  String get current => fields[0].text;
  String get next => fields[1].text;
  String? issue(int i) {
    if (i == 0) {
      return wrong
          ? '当前密码不正确'
          : current.isEmpty
          ? '请输入当前密码'
          : null;
    }
    if (i == 2) return next != fields[2].text ? '两次输入的新密码不一致' : null;
    if (next.runes.length < 12) return '新密码至少需要 12 个字符';
    if (next.runes.length > 128) return '新密码不能超过 128 个字符';
    return next == current ? '请使用与当前密码不同的新密码' : null;
  }

  @override
  void dispose() {
    for (final c in fields) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> finish(bool success) async {
    for (final c in fields) {
      c.clear();
    }
    final callback = widget.host.passwordFinished;
    if (callback != null) {
      await callback(success);
      return;
    }
    await widget.host.onExpired();
  }

  Future<void> verify() async {
    try {
      await widget.host.api.call(
        widget.session.origin,
        'me',
        method: 'GET',
        session: widget.session,
      );
      if (mounted) {
        setState(() {
          unknown = false;
          message = '当前登录仍有效，请核对后再提交。';
        });
      }
    } on AccountError catch (e) {
      if (mounted && e.status == 401) await finish(false);
    }
  }

  Future<void> submit() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (unknown) {
      setState(() => busy = true);
      try {
        await verify();
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    setState(() => checked.fillRange(0, 3, true));
    if ([0, 1, 2].any((i) => issue(i) != null)) return;
    if (widget.host.draftCount > 0 &&
        !await _confirm(
          context,
          '还有 ${widget.host.draftCount} 道菜未提交',
          '修改密码后需要重新登录，当前选菜清单和口味备注将被清空。',
          '继续修改',
          cancel: '暂不修改',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      message = null;
      visible.fillRange(0, 3, false);
    });
    try {
      await widget.host.api.call(
        widget.session.origin,
        'me/password',
        session: widget.session,
        data: {'current_password': current, 'new_password': next},
      );
      if (mounted) await finish(true);
    } on AccountError catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        await finish(false);
      } else if (e.status == 422 && e.message.contains('当前密码')) {
        wrong = true;
      } else if (e.status == null || e.status! >= 500) {
        unknown = true;
        message = '暂时无法确认修改结果，请先核对登录状态。';
        await verify();
      } else {
        message = e.message;
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    const labels = ['当前密码', '新密码', '确认新密码'];
    final dirty = fields.any((c) => c.text.isNotEmpty);
    return PopScope(
      canPop: !dirty && !busy,
      onPopInvokedWithResult: (done, _) async {
        if (!done &&
            !busy &&
            await _confirm(
              context,
              '放弃修改？',
              '离开后会清空已填写的密码。',
              '放弃修改',
              cancel: '继续编辑',
            ) &&
            context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(centerTitle: true, title: const PaperTitle('修改密码')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: AutofillGroup(
              onDisposeAction: AutofillContextAction.cancel,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < 3; i++) ...[
                    Text(labels[i], style: s.heading(18)),
                    const SizedBox(height: 8),
                    Focus(
                      onFocusChange: (v) {
                        if (!v && mounted && fields[i].text.isNotEmpty) {
                          setState(() => checked[i] = true);
                        }
                      },
                      child: TextField(
                        controller: fields[i],
                        enabled: !busy && !unknown,
                        obscureText: !visible[i],
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.visiblePassword,
                        autofillHints: [
                          i == 0
                              ? AutofillHints.password
                              : AutofillHints.newPassword,
                        ],
                        textInputAction: i == 2
                            ? TextInputAction.done
                            : TextInputAction.next,
                        onSubmitted: i == 2 ? (_) => submit() : null,
                        onChanged: (_) => setState(() {
                          if (i == 0) wrong = false;
                          message = null;
                        }),
                        decoration: InputDecoration(
                          hintText: i == 2 ? '再次输入新密码' : '请输入${labels[i]}',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          helperText: i == 1 ? '12～128 个字符' : ' ',
                          errorText: checked[i] ? issue(i) : null,
                          errorMaxLines: 2,
                          suffixIcon: IconButton(
                            tooltip: '${visible[i] ? "隐藏" : "显示"}${labels[i]}',
                            icon: Icon(
                              visible[i]
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setState(() => visible[i] = !visible[i]),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const PaperRule(),
                  const SizedBox(height: 12),
                  Text(
                    '修改后，当前账号在所有设备上都需要重新登录。',
                    style: TextStyle(color: s.muted),
                  ),
                  if (message != null)
                    Text(
                      message!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed:
                        busy ||
                            (!unknown && [0, 1, 2].any((i) => issue(i) != null))
                        ? null
                        : submit,
                    child: Text(
                      busy
                          ? '处理中…'
                          : unknown
                          ? '核对登录状态'
                          : '修改并重新登录',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
