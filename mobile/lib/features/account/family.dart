part of 'home_drawer.dart';

String _time(String iso) =>
    DateTime.parse(iso).toLocal().toString().substring(0, 16);

class MemberDirectory extends StatefulWidget {
  const MemberDirectory(
    this.api,
    this.session,
    this.expired, {
    super.key,
    this.changed,
  });
  final AccountApi api;
  final Session session;
  final Future<void> Function() expired;
  final ValueChanged<Json>? changed;
  @override
  State<MemberDirectory> createState() => _DirectoryState();
}

class _DirectoryState extends State<MemberDirectory> {
  Session get session => widget.session;
  bool get admin => session.admin;
  final people = <String, Json>{};
  late Json table = session.profile['household'];
  bool pending = false;
  String? error, cursor;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<Json> request(String path, {String method = 'GET', Json? data}) =>
      widget.api.call(
        session.origin,
        path,
        method: method,
        data: data,
        session: session,
      );
  Future<void> run(
    Future<void> Function() task, {
    bool mutation = false,
  }) async {
    if (pending) return;
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await task();
    } on AccountError catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        await widget.expired();
        return;
      }
      final unknown = mutation && (e.status == null || e.status! >= 500);
      final message = unknown ? '未能确认操作结果，请刷新核对，避免重复生成。' : e.message;
      if (mutation) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      } else {
        error = message;
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  void apply(Json latest) {
    if (!mounted) return;
    setState(() => table = latest);
    widget.changed?.call(latest);
  }

  Future<void> load({bool more = false}) => run(() async {
    if (!more && table['rev'] != null) {
      final latest = admin
          ? await request('admin/household')
          : (await request('me'))['household'] as Json;
      if (!mounted) return;
      if (latest['rev'] != table['rev']) apply(latest);
    }
    final path = admin ? 'admin/members' : 'household/members';
    final data = await request(more ? '$path?cursor=$cursor' : path);
    if (!mounted) return;
    if (!more) people.clear();
    for (final m in (data['items'] as List).cast<Json>()) {
      people[m['id']] = m;
    }
    cursor = data['next_cursor'];
  });
  Future<void> edit() async {
    final theme = Theme.of(context);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Theme(
          data: theme,
          child: _EditTable(table, request, apply, widget.expired),
        ),
      ),
    );
  }

  Future<void> link(Json data, {Json? user}) async {
    if (!mounted) return;
    final kind = user == null ? 'invite' : 'reset';
    final url = '${session.origin}/#$kind=${data["token"]}';
    final expires = data['grant']['expires_at'] as String;
    final theme = Theme.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Theme(
        data: theme,
        child: AlertDialog(
          scrollable: true,
          title: Text(
            user == null ? '邀请加入餐桌' : '重置密码链接',
            style: RecipeStyle.of(context).heading(22),
            textAlign: TextAlign.center,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                user == null ? table['name'] : '仅发送给 @${user["username"]}',
                textAlign: TextAlign.center,
              ),
              if (user == null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: SizedBox.square(
                      dimension: 200,
                      child: QrImageView(
                        data: url,
                        size: 200,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
              Text(
                '仅限使用一次，${_time(expires)} 前有效（本机时间）。关闭后无法再次查看链接。',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              _CopyLink(url, expires, user == null ? '复制邀请链接' : '复制重置链接'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> invite() => run(() async {
    final ids = <String>[];
    String? after;
    do {
      final page = await request(
        'admin/invitations?active_only=true${after == null ? "" : "&cursor=$after"}',
      );
      if (!mounted) return;
      ids.addAll((page['items'] as List).map((row) => row['id'] as String));
      after = page['next_cursor'];
    } while (after != null);
    bool? replace = false;
    if (ids.isNotEmpty) {
      if (!mounted) return;
      replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text('还有 ${ids.length} 份有效邀请'),
          content: const Text('可保留旧邀请并新增一份。替换后，之前发出的所有有效邀请将立即失效。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('替换全部邀请'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('保留并新增'),
            ),
          ],
        ),
      );
    }
    if (!mounted || replace == null) return;
    final result = await request(
      'admin/invitations',
      method: 'POST',
      data: {'expected_active': ids, 'replace_active': replace},
    );
    if (mounted) await link(result);
  }, mutation: true);
  Future<void> help(Json user) => run(() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('生成密码重置链接？'),
        content: Text(
          '仅供 ${user["nickname"]}（@${user["username"]}）使用，30 分钟内有效。对方重置密码后，所有设备均需重新登录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('生成链接'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    final result = await request(
      'admin/members/${user["id"]}/password-resets',
      method: 'POST',
    );
    if (mounted) await link(result, user: user);
  }, mutation: true);
  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 26),
          children: [
            const Center(child: Brand(width: 100)),
            const SizedBox(height: 10),
            Center(
              child: Text(
                table['name'],
                style: s.heading(25),
                textAlign: TextAlign.center,
              ),
            ),
            if (table['timezone'] != null)
              Text(
                '家庭时区 · ${table["timezone"]}',
                style: TextStyle(color: s.muted),
                textAlign: TextAlign.center,
              ),
            if (admin)
              Center(
                child: TextButton.icon(
                  onPressed: pending ? null : edit,
                  icon: const PenIcon('edit', Icons.edit_outlined, size: 18),
                  label: const Text('编辑餐桌'),
                ),
              ),
            const SizedBox(height: 16),
            const PaperRule(),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: Swash(
                color: s.accent,
                child: Text('同桌成员', style: s.heading(19)),
              ),
            ),
            for (final m in people.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: AccountPortrait(
                  api: widget.api,
                  session: session,
                  id: m['avatar_id'] ?? m['avatar']?['id'],
                  portrait: m,
                  radius: 22,
                ),
                title: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(m['nickname'], style: s.heading(18)),
                    if (m['id'] == session.profile['member']['id'])
                      const Text('我', style: TextStyle(fontSize: 13)),
                  ],
                ),
                subtitle: admin
                    ? Text(
                        '@${m["username"]}${m["is_admin"] == true ? " · 管理员" : ""}',
                      )
                    : null,
                trailing:
                    admin &&
                        m['is_admin'] == false &&
                        m['id'] != session.profile['member']['id']
                    ? PopupMenuButton<String>(
                        enabled: !pending,
                        onSelected: (_) => help(m),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'reset',
                            child: Text('帮助重置密码'),
                          ),
                        ],
                      )
                    : null,
              ),
            if (pending && people.isEmpty)
              const Center(child: CircularProgressIndicator()),
            if (error != null) Text(error!),
            if (!pending && (error != null || cursor != null))
              TextButton(
                onPressed: () => load(more: error == null),
                child: Text(error == null ? '加载更多' : '重试'),
              ),
            if (admin) ...[
              const PaperRule(),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const PenIcon('invite', Icons.person_add_alt),
                title: Text('邀请加入餐桌', style: s.heading(18)),
                subtitle: const Text('生成一次性二维码和链接，24 小时有效'),
                onTap: pending ? null : invite,
                trailing: const Icon(Icons.chevron_right),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const PenIcon('clock', Icons.history),
                title: Text('邀请记录', style: s.heading(18)),
                trailing: const Icon(Icons.chevron_right),
                onTap: pending
                    ? null
                    : () async {
                        final theme = Theme.of(context);
                        await Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => Theme(
                              data: theme,
                              child: _History(request, widget.expired),
                            ),
                          ),
                        );
                        if (mounted) load();
                      },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CopyLink extends StatefulWidget {
  const _CopyLink(this.url, this.expires, this.label);
  final String url, expires, label;
  @override
  State<_CopyLink> createState() => _CopyLinkState();
}

class _CopyLinkState extends State<_CopyLink> {
  String? message;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () async {
      if (!DateTime.parse(widget.expires).isAfter(DateTime.now())) {
        setState(() => message = '链接已过期');
        return;
      }
      try {
        await Clipboard.setData(ClipboardData(text: widget.url));
        if (mounted) setState(() => message = '已复制');
      } on PlatformException {
        if (mounted) setState(() => message = '复制失败，重试');
      }
    },
    child: Text(message ?? widget.label),
  );
}

typedef _Request = Future<Json> Function(
  String path, {
  String method,
  Json? data,
});

class _EditTable extends StatefulWidget {
  const _EditTable(this.table, this.request, this.apply, this.expired);
  final Json table;
  final _Request request;
  final ValueChanged<Json> apply;
  final Future<void> Function() expired;
  @override
  State<_EditTable> createState() => _EditTableState();
}

class _EditTableState extends State<_EditTable> {
  late Json base = widget.table;
  late final name = TextEditingController(text: base['name']);
  late final zone = TextEditingController(text: base['timezone']);
  bool busy = false;
  String? error;
  Json? conflict;
  bool get dirty =>
      name.text.trim() != base['name'] || zone.text.trim() != base['timezone'];
  @override
  void dispose() {
    name.dispose();
    zone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !dirty) return;
    FocusScope.of(context).unfocus();
    if (zone.text.trim().isEmpty ||
        name.text.trim().isEmpty ||
        name.text.trim().runes.length > 100) {
      setState(() => error = '请填写餐桌名称（最多 100 字）和家庭时区');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      Json result;
      try {
        result = await widget.request(
          'admin/household',
          method: 'PATCH',
          data: {
            'rev': base['rev'],
            if (name.text.trim() != base['name']) 'name': name.text.trim(),
            if (zone.text.trim() != base['timezone'])
              'timezone': zone.text.trim(),
          },
        );
      } on AccountError catch (e) {
        if (e.code != 'revision_conflict' &&
            e.status != null &&
            e.status! < 500) {
          rethrow;
        }
        result = await widget.request('admin/household', method: 'GET');
        if (!mounted) return;
        if (result['name'] != name.text.trim() ||
            result['timezone'] != zone.text.trim()) {
          if (result['rev'] == base['rev']) {
            error = '未确认保存结果，请核对后重试';
            return;
          }
          widget.apply(result);
          conflict = result;
          return;
        }
      }
      if (!mounted) return;
      widget.apply(result);
      Navigator.pop(context);
    } on AccountError catch (e) {
      if (e.status == 401) {
        await widget.expired();
        return;
      }
      error = e.message;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void resolve(bool mine) {
    final latest = conflict!;
    if (!mine || name.text.trim() == base['name']) name.text = latest['name'];
    if (!mine || zone.text.trim() == base['timezone']) {
      zone.text = latest['timezone'];
    }
    setState(() {
      base = latest;
      conflict = null;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !dirty,
    onPopInvokedWithResult: (done, _) async {
      if (done || busy) return;
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('放弃未保存的修改？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('继续编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('放弃修改'),
            ),
          ],
        ),
      );
      if (context.mounted && discard == true) Navigator.pop(context);
    },
    child: Scaffold(
      appBar: AppBar(centerTitle: true, title: const PaperTitle('编辑餐桌')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            const Center(child: Brand(width: 100)),
            const SizedBox(height: 24),
            TextField(
              controller: name,
              enabled: !busy,
              decoration: const InputDecoration(labelText: '餐桌名称'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: zone,
              enabled: !busy,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: '家庭时区',
                helperText: '影响全家餐次的日期归属，请填写时区名称',
                helperMaxLines: 3,
              ),
              onChanged: (_) => setState(() {}),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final z in [
                  'Asia/Shanghai',
                  'Asia/Hong_Kong',
                  'Asia/Taipei',
                  'Asia/Tokyo',
                  'UTC',
                ])
                  ActionChip(
                    label: Text(z),
                    onPressed: busy
                        ? null
                        : () => setState(() => zone.text = z),
                  ),
              ],
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (conflict case final latest?) ...[
              const PaperRule(),
              Text(
                '其他设备已修改餐桌\n最新名称　${latest["name"]}\n最新时区　${latest["timezone"]}',
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: () => resolve(false),
                    child: const Text('使用最新'),
                  ),
                  TextButton(
                    onPressed: () => resolve(true),
                    child: const Text('保留我的修改'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy || !dirty || conflict != null ? null : save,
              child: Text(busy ? '保存中…' : '保存修改'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _History extends StatefulWidget {
  const _History(this.request, this.expired);
  final _Request request;
  final Future<void> Function() expired;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  final records = <String, Json>{};
  String? cursor, error;
  bool pending = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false, String? revoke}) async {
    if (pending) return;
    setState(() {
      pending = true;
      error = null;
    });
    try {
      if (revoke != null) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('撤销这份邀请？'),
            content: Text('邀请 #$revoke 的二维码和链接将同时失效。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('撤销邀请'),
              ),
            ],
          ),
        );
        if (!mounted || yes != true) return;
        try {
          await widget.request('admin/invitations/$revoke', method: 'DELETE');
          records.remove(revoke);
        } on AccountError catch (e) {
          if (e.status == 401) rethrow;
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  e.status == 409 ? '邀请已使用，正在更新记录' : '撤销结果待核对，正在更新记录',
                ),
              ),
            );
          }
        }
      }
      final data = await widget.request(
        more ? 'admin/invitations?cursor=$cursor' : 'admin/invitations',
        method: 'GET',
      );
      if (!mounted) return;
      if (!more) records.clear();
      for (final row in (data['items'] as List).cast<Json>()) {
        records[row['id']] = row;
      }
      cursor = data['next_cursor'];
    } on AccountError catch (e) {
      if (e.status == 401) {
        await widget.expired();
        return;
      }
      error = e.message;
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Widget item(Json row) {
    final status = row['status'];
    final active = status == 'active';
    final s = RecipeStyle.of(context);
    const labels = {
      'active': '有效',
      'revoked': '已撤销',
      'expired': '已过期',
      'used': '已使用',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Wrap(
        spacing: 8,
        children: [
          Text('邀请 #${row["id"]}'),
          Swash(
            color: active ? s.marker : Colors.transparent,
            child: Text(labels[status] ?? '未知'),
          ),
        ],
      ),
      subtitle: Text(
        '创建于 ${_time(row["created_at"])}${active ? "\n到期于 ${_time(row["expires_at"])}" : ""}',
      ),
      trailing: active
          ? TextButton(
              onPressed: pending ? null : () => load(revoke: row['id']),
              child: const Text('撤销'),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(centerTitle: true, title: const PaperTitle('邀请记录')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            const Text('时间按本机时区显示。邀请链接只在创建时展示。'),
            const SizedBox(height: 14),
            if (records.isEmpty && !pending && error == null) ...[
              const Center(child: Brand(width: 120)),
              const Center(child: Text('还没有邀请记录')),
            ],
            for (final row in records.values) ...[const PaperRule(), item(row)],
            if (pending && records.isEmpty)
              const Center(child: CircularProgressIndicator()),
            if (error != null) Text(error!),
            if (!pending && (error != null || cursor != null))
              TextButton(
                onPressed: () => load(more: error == null),
                child: Text(error == null ? '加载更多' : '重试'),
              ),
          ],
        ),
      ),
    ),
  );
}
