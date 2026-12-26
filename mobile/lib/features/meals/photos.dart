import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account_api.dart';
import 'meals.dart';

class PendingPhoto {
  PendingPhoto(this.bytes);
  PendingPhoto.saved(this.id) : bytes = null;
  final Uint8List? bytes;
  String? id;
  bool failed = false;
}

typedef PickPhoto = Future<Uint8List?> Function(ImageSource source);

Future<Uint8List?> pickPhoto(ImageSource source) async {
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 3000,
    maxHeight: 3000,
    imageQuality: 88,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  if (await file.length() > 15 * 1024 * 1024) {
    throw const AccountError('照片超过 15 MiB，请选择较小的图片');
  }
  return file.readAsBytes();
}

class PhotoPicker extends StatefulWidget {
  const PhotoPicker({
    super.key,
    required this.table,
    required this.photos,
    required this.changed,
    required this.busy,
    this.pick = pickPhoto,
    this.savedPreview,
    this.singleDish = false,
  });
  final MealTable table;
  final List<PendingPhoto> photos;
  final VoidCallback changed;
  final ValueChanged<bool> busy;
  final PickPhoto pick;
  final bool singleDish;
  final Widget Function(String)? savedPreview;
  @override
  State<PhotoPicker> createState() => _PhotoPickerState();
}

class _PhotoPickerState extends State<PhotoPicker> {
  bool working = false;
  String? warning;
  void progress(bool value) {
    setState(() => working = value);
    widget.busy(value);
  }

  Future<void> upload(PendingPhoto photo) async {
    photo.failed = false;
    try {
      final api = widget.table.api;
      photo.id = await api.api.uploadImage(api.session, photo.bytes!);
    } catch (e) {
      if (!mounted) return;
      photo.failed = true;
      if (e is AccountError && e.status == 401) {
        await widget.table.expired();
        return;
      }
      warning = '照片上传失败，请重试或移除后继续';
    }
  }

  Future<void> select(ImageSource source) async {
    if (working) return;
    warning = null;
    progress(true);
    try {
      final bytes = await widget.pick(source);
      if (bytes == null || !mounted) return;
      final photo = PendingPhoto(bytes);
      widget.photos.add(photo);
      widget.changed();
      await upload(photo);
    } catch (e) {
      warning = e is AccountError ? e.message : '未能获取照片，请检查权限';
    } finally {
      if (mounted) progress(false);
    }
  }

  Future<void> retry(PendingPhoto photo) async {
    warning = null;
    progress(true);
    await upload(photo);
    if (mounted) progress(false);
  }

  Widget strip() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final photo in widget.photos)
        SizedBox(
          width: 116,
          child: Column(
            children: [
              Stack(
                children: [
                  InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (ctx) => Dialog(
                        child: InteractiveViewer(
                          child: Image.memory(photo.bytes!),
                        ),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        photo.bytes!,
                        width: 116,
                        height: 94,
                        fit: BoxFit.cover,
                        cacheWidth: 320,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                  if (photo == widget.photos.first)
                    const Positioned(
                      left: 2,
                      bottom: 3,
                      child: ColoredBox(
                        color: Colors.white,
                        child: Text(' 封面 '),
                      ),
                    ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton(
                      tooltip: '移除合照',
                      icon: const CircleAvatar(
                        radius: 13,
                        backgroundColor: Colors.white,
                        child: Icon(Icons.close, size: 17, color: Colors.black),
                      ),
                      onPressed: working
                          ? null
                          : () {
                              widget.photos.remove(photo);
                              warning = null;
                              widget.changed();
                            },
                    ),
                  ),
                ],
              ),
              if (photo.failed)
                TextButton(
                  onPressed: working ? null : () => retry(photo),
                  child: const Text('重试上传'),
                )
              else if (photo != widget.photos.first && photo.id != null)
                TextButton(
                  onPressed: working
                      ? null
                      : () {
                          widget.photos.remove(photo);
                          widget.photos.insert(0, photo);
                          widget.changed();
                        },
                  child: const Text('设为封面'),
                ),
            ],
          ),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          OutlinedButton.icon(
            onPressed: working ? null : () => select(ImageSource.camera),
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(widget.singleDish ? '拍成品照' : '拍张合照（可选）'),
          ),
          OutlinedButton.icon(
            onPressed: working ? null : () => select(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('从相册选'),
          ),
        ],
      ),
      if (working) const LinearProgressIndicator(),
      if (warning != null) Text(warning!),
      if (widget.savedPreview == null)
        strip()
      else
        for (final photo in widget.photos)
          Row(
            children: [
              if (photo.bytes == null)
                widget.savedPreview!(photo.id!)
              else
                InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => Dialog(
                      child: InteractiveViewer(
                        child: Image.memory(photo.bytes!),
                      ),
                    ),
                  ),
                  child: Image.memory(
                    photo.bytes!,
                    width: 80,
                    height: 66,
                    fit: BoxFit.cover,
                    cacheWidth: 240,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: photo.failed
                    ? TextButton(
                        onPressed: working ? null : () => retry(photo),
                        child: const Text('重试上传'),
                      )
                    : Text(
                        photo.id == null
                            ? '上传中'
                            : widget.photos.first == photo
                            ? '封面'
                            : widget.singleDish
                            ? '成品照'
                            : '合照',
                      ),
              ),
              if (widget.savedPreview != null && widget.photos.length > 1)
                PopupMenuButton<int>(
                  tooltip: '调整顺序',
                  enabled: !working,
                  icon: const Icon(Icons.swap_vert),
                  itemBuilder: (_) => [
                    if (widget.photos.first != photo)
                      const PopupMenuItem(value: 0, child: Text('设为封面')),
                    if (widget.photos.first != photo)
                      const PopupMenuItem(value: -1, child: Text('前移')),
                    if (widget.photos.last != photo)
                      const PopupMenuItem(value: 1, child: Text('后移')),
                  ],
                  onSelected: (delta) {
                    final i = widget.photos.indexOf(photo);
                    widget.photos.removeAt(i);
                    widget.photos.insert(delta == 0 ? 0 : i + delta, photo);
                    widget.changed();
                  },
                ),
              IconButton(
                tooltip: widget.singleDish ? '移除成品照' : '移除合照',
                icon: const Icon(Icons.close),
                onPressed: working
                    ? null
                    : () {
                        widget.photos.remove(photo);
                        warning = null;
                        widget.changed();
                      },
              ),
            ],
          ),
      if (widget.savedPreview == null && widget.photos.any((p) => p.failed))
        TextButton(
          onPressed: working
              ? null
              : () {
                  widget.photos.clear();
                  warning = null;
                  widget.changed();
                },
          child: const Text('移除全部合照，先无图开饭'),
        ),
    ],
  );
}
