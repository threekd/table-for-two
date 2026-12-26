part of 'settings_page.dart';

class _EditProfile extends StatefulWidget {
  const _EditProfile(
    this.api,
    this.session,
    this.photo,
    this.apply,
    this.expire,
  );
  final AccountApi api;
  final Session session;
  final bool photo;
  final ValueChanged<Json> apply;
  final Future<void> Function() expire;
  @override
  State<_EditProfile> createState() => _EditProfileState();
}

typedef _Photo = ({String? id, String? preset});
_Photo _photo(Json m) =>
    (id: m['avatar']?['id'] as String?, preset: m['avatar_preset'] as String?);

class _EditProfileState extends State<_EditProfile> {
  late final nick = TextEditingController(text: widget.session.nickname)
    ..selection = TextSelection.collapsed(
      offset: widget.session.nickname.length,
    );
  late Json base = widget.session.profile['member'];
  late _Photo selection = _photo(base);
  Uint8List? bytes, source;
  String? uploaded, error;
  bool busy = false, closing = false;
  bool get dirty => widget.photo
      ? bytes != null || selection != _photo(base)
      : nick.text.trim() != base['nickname'];
  String? get invalid => widget.photo
      ? null
      : nick.text.trim().isEmpty
      ? '昵称不能为空'
      : nick.text.trim().runes.length > 40
      ? '昵称最多 40 个字符'
      : null;
  @override
  void dispose() {
    nick.dispose();
    super.dispose();
  }

  Future<void> close() async {
    if (busy || closing) return;
    closing = true;
    if (!dirty ||
        await _confirm(
          context,
          '放弃修改？',
          widget.photo ? '头像还没有保存。' : '昵称还没有保存。',
          '放弃修改',
          cancel: '继续编辑',
        )) {
      if (mounted) Navigator.pop(context);
    }
    closing = false;
  }

  _CropState? lastCrop;
  Future<void> pick([ImageSource? from]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      var raw = source;
      if (from != null) {
        final file = await ImagePicker().pickImage(
          source: from,
          maxWidth: 2048,
          maxHeight: 2048,
          imageQuality: 95,
          requestFullMetadata: false,
        );
        if (file == null) return;
        if (await file.length() > 15 * 1024 * 1024) {
          throw const AccountError('图片不能超过 15 MiB');
        }
        raw = await file.readAsBytes();
      }
      if (raw == null || !mounted) return;
      final theme = Theme.of(context);
      final result = await Navigator.push<_CropResult>(
        context,
        MaterialPageRoute(
          builder: (_) => Theme(
            data: theme,
            child: _Crop(raw!, from == null ? lastCrop : null),
          ),
        ),
      );
      if (result == null || !mounted) return;
      source = raw;
      bytes = result.bytes;
      lastCrop = result.state;
      uploaded = null;
      selection = (id: null, preset: null);
    } on AccountError catch (e) {
      error = e.message;
    } on Exception {
      error = '无法读取图片，请检查权限或换一张照片';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void choose(String? preset) => setState(() {
    bytes = source = null;
    uploaded = error = null;
    selection = (id: null, preset: preset);
  });
  Future<Json> request({Json? patch}) => widget.api.call(
    widget.session.origin,
    'me',
    method: patch == null ? 'GET' : 'PATCH',
    session: widget.session,
    data: patch,
  );
  Widget preview(_Photo v, {double size = 104, Uint8List? file}) => file != null
      ? ClipOval(
          child: Image.memory(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        )
      : v.id == null
      ? _rice(v.preset, size, base['id'])
      : AccountPortrait(
          api: widget.api,
          session: widget.session,
          id: v.id,
          radius: size / 2,
        );
  Future<bool?> conflict(Json latest) async {
    final current = widget.photo ? _photo(latest) : latest['nickname'];
    final previous = widget.photo ? _photo(base) : base['nickname'];
    if (current == previous) return true;
    Widget side(String label, Widget value) => Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [value, const SizedBox(height: 8), Text(label)],
      ),
    );
    final keep = await _choice(
      context,
      widget.photo ? '头像已在其他设备修改' : '昵称已在其他设备修改',
      '',
      '保留我的',
      danger: false,
      cancel: '使用最新',
      comparison: widget.photo
          ? Row(
              children: [
                side('最新头像', preview(_photo(latest), size: 68)),
                side('本次选择', preview(selection, size: 68, file: bytes)),
              ],
            )
          : Text(
              '最新昵称    ${latest["nickname"]}\n\n本次填写    ${nick.text.trim()}',
            ),
    );
    return keep;
  }

  Future<void> save() async {
    if (busy || invalid != null || !dirty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (bytes != null) {
        uploaded ??= await widget.api.uploadAvatar(widget.session, bytes!);
      }
      final target = widget.photo
          ? (id: uploaded ?? selection.id, preset: selection.preset)
          : nick.text.trim();
      for (int retry = 0; mounted && retry < 3; retry++) {
        Json result;
        try {
          result = await request(
            patch: {
              'rev': base['rev'],
              if (!widget.photo)
                'nickname': nick.text.trim()
              else ...{
                'avatar_id': uploaded ?? selection.id,
                'avatar_preset': selection.preset,
              },
            },
          );
        } on AccountError catch (e) {
          if (e.code != 'revision_conflict' &&
              e.status != null &&
              e.status! < 500) {
            rethrow;
          }
          result = await request();
          if (!mounted) return;
          final latest = result['member'] as Json;
          widget.apply(result);
          if ((widget.photo ? _photo(latest) : latest['nickname']) != target) {
            if (e.code != 'revision_conflict') {
              error = '尚未确认保存结果，请核对后重试';
              return;
            }
            final overwrite = await conflict(latest);
            if (overwrite == null) return;
            if (!overwrite) {
              if (mounted) Navigator.pop(context, '已使用最新资料');
              return;
            }
            base = latest;
            continue;
          }
        }
        if (!mounted) return;
        widget.apply(result);
        Navigator.pop(context, widget.photo ? '头像已更新' : '昵称已更新');
        return;
      }
      error = '资料再次发生变化，请核对后重试';
    } on AccountError catch (e) {
      if (e.status == 401 && mounted) {
        await widget.expire();
        return;
      }
      error = e.message;
    } on Exception {
      error = '保存失败，请检查网络后重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = RecipeStyle.of(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    Widget option(
      String label,
      String icon,
      IconData fallback,
      VoidCallback tap, {
      bool reset = false,
    }) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: PenIcon(icon, fallback),
      title: Text(label, style: s.heading(17)),
      trailing: reset
          ? selection == (id: null, preset: null) && bytes == null
                ? const Icon(Icons.check)
                : null
          : const Icon(Icons.chevron_right),
      onTap: tap,
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: Material(
        color: s.paper,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: inset),
            child: AbsorbPointer(
              absorbing: busy,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragEnd: (d) {
                        if ((d.primaryVelocity ?? 0) > 100) close();
                      },
                      child: Column(
                        children: [
                          Container(width: 40, height: 4, color: s.rule),
                          Row(
                            children: [
                              PaperTitle(widget.photo ? '更换头像' : '修改昵称'),
                              const Spacer(),
                              IconButton(
                                onPressed: close,
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (widget.photo) ...[
                      Center(
                        child: Stack(
                          children: [
                            preview(selection, file: bytes),
                            if (bytes != null)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: CircleAvatar(
                                  backgroundColor: s.paper,
                                  child: IconButton(
                                    tooltip: '重新裁剪',
                                    icon: const Icon(Icons.crop),
                                    onPressed: pick,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (dirty)
                        const Text('保存后生效', textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      const PaperRule(),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Swash(
                          color: s.accent,
                          child: Text('米饭头像', style: s.heading(18)),
                        ),
                      ),
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final cols =
                              c.maxWidth < 280 ||
                                  MediaQuery.textScalerOf(ctx).scale(15) > 21
                              ? 2
                              : 4;
                          return Wrap(
                            children: [
                              for (final face in _faces.entries)
                                SizedBox(
                                  width: c.maxWidth / cols,
                                  child: InkWell(
                                    onTap: () => choose(face.key),
                                    child: Column(
                                      children: [
                                        Stack(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(4),
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color:
                                                    selection.preset == face.key
                                                    ? s.marker
                                                    : null,
                                              ),
                                              child: _rice(face.key, 56),
                                            ),
                                            if (selection.preset == face.key)
                                              Positioned(
                                                right: 0,
                                                bottom: 0,
                                                child: CircleAvatar(
                                                  radius: 10,
                                                  backgroundColor: s.ink,
                                                  child: const Icon(
                                                    Icons.check,
                                                    color: Colors.white,
                                                    size: 15,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Text(face.value),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      const PaperRule(),
                      option(
                        '从相册选择',
                        'photo',
                        Icons.photo_outlined,
                        () => pick(ImageSource.gallery),
                      ),
                      option(
                        '拍照',
                        'camera',
                        Icons.camera_alt_outlined,
                        () => pick(ImageSource.camera),
                      ),
                      if (_photo(base) != (id: null, preset: null))
                        option(
                          '恢复默认头像',
                          'undo',
                          Icons.undo,
                          () => choose(null),
                          reset: true,
                        ),
                    ] else
                      TextField(
                        controller: nick,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => save(),
                        onChanged: (_) => setState(() => error = null),
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          hintText: '请输入昵称',
                          helperText: ' ',
                          errorText: invalid,
                          counterText: '${nick.text.trim().runes.length} / 40',
                          suffixIcon: nick.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清空昵称',
                                  icon: const Icon(Icons.cancel_outlined),
                                  onPressed: () => setState(() {
                                    nick.clear();
                                    error = null;
                                  }),
                                ),
                        ),
                      ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: !busy && dirty && invalid == null
                          ? save
                          : null,
                      child: Text(
                        busy
                            ? '处理中…'
                            : widget.photo
                            ? (error != null ? '重试' : '保存头像')
                            : '保存昵称',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
