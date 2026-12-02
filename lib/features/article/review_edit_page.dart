import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/image_url.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/disk_image.dart';
import 'article_api.dart';
import 'article_models.dart';
import 'publish/publish_media.dart';
import 'publish/upload_queue.dart';

/// 内容修改页。两种来源共用：
///
///  - 被驳回的稿子：改完重新进待审（rejected → pending）；
///  - 已发布的内容：改完立刻生效，不重新审核（published → published）。
///
/// 刻意不复用发布页：发布页背着媒体选择、裁剪、上传队列、断点续传，
/// 为一个低频的改稿动作把那套状态机再走一遍，风险和收益不成比例。
///
/// 这一版**支持删图和加图**（2026-11-27）：
///  - 删：只从这次的正文里去掉引用，图库里的行与 COS 文件都不删，
///    服务端会把那张图标成 discarded；
///  - 加：复用发布页的上传队列，签票 → 直传 → commit，
///    旧图一张都不用重传。
/// 视频帖的视频本体与封面换不了（服务端只接受 1 个视频块、不接受图片块），
/// 能改的只有标题与文案。
class ReviewEditPage extends StatefulWidget {
  const ReviewEditPage({super.key, required this.detail});

  final ArticleDetail detail;

  static Route<bool> route(ArticleDetail detail) {
    return MaterialPageRoute<bool>(
      builder: (_) => ReviewEditPage(detail: detail),
    );
  }

  @override
  State<ReviewEditPage> createState() => _ReviewEditPageState();
}

/// 正文里的一块，按显示顺序存放。文字块带控制器，媒体块带原 block 或本地新图。
class _EditNode {
  _EditNode.text(String value)
      : type = 'text',
        controller = TextEditingController(text: value),
        block = null,
        local = null;

  _EditNode.existing(ArticleBlock b)
      : type = b.type,
        controller = null,
        block = b,
        local = null;

  _EditNode.local(LocalImage img)
      : type = 'image',
        controller = null,
        block = null,
        local = img;

  final String type;
  final TextEditingController? controller;
  final ArticleBlock? block;
  final LocalImage? local;

  /// 新图上传成功后的 mediaId；旧块直接用 block.mediaId。
  int mediaId = 0;

  int get resolvedMediaId => block?.mediaId ?? mediaId;

  void dispose() => controller?.dispose();
}

class _ReviewEditPageState extends State<ReviewEditPage> {
  late final TextEditingController _title;
  late final TextEditingController _topics;
  final List<_EditNode> _nodes = [];
  bool _busy = false;
  int _uploadTotal = 0;
  int _uploadDone = 0;
  ValueNotifier<double>? _progress;

  /// 已发布的内容改完不重新审核，按钮与文案都要跟着变。
  bool get _isPublished => widget.detail.item.status == 'published';

  bool get _isVideo => widget.detail.item.articleType == 'video';

  int get _imageCount =>
      _nodes.where((n) => n.type == 'image').length;

  @override
  void initState() {
    super.initState();
    final d = widget.detail;
    _title = TextEditingController(text: d.item.title);
    _topics = TextEditingController(text: d.topics.join('，'));
    for (final b in d.blocks) {
      _nodes.add(b.isText ? _EditNode.text(b.text) : _EditNode.existing(b));
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _topics.dispose();
    for (final n in _nodes) {
      n.dispose();
    }
    _progress?.dispose();
    super.dispose();
  }

  Future<void> _addImages() async {
    final room = 9 - _imageCount;
    if (room <= 0) {
      AppToast.show(context, '一条内容最多 9 张图片');
      return;
    }
    final picked = await PublishMedia.pickImages(context, maxCount: room);
    if (picked.isEmpty || !mounted) return;
    setState(() {
      for (final img in picked) {
        _nodes.add(_EditNode.local(img));
      }
    });
  }

  void _removeNode(_EditNode node) {
    setState(() {
      _nodes.remove(node);
    });
    node.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      AppToast.show(context, '标题不能为空');
      return;
    }
    // 正文不能空：至少留一块。图文帖删光图后只要还有文字就合法。
    final hasContent = _nodes.any((n) => n.type != 'text' ||
        (n.controller?.text.trim().isNotEmpty ?? false));
    if (!hasContent) {
      AppToast.show(context, '正文不能为空');
      return;
    }

    setState(() => _busy = true);
    try {
      await _uploadNewImages();
      if (!mounted) return;

      final blocks = <Map<String, dynamic>>[];
      for (final n in _nodes) {
        if (n.type == 'text') {
          final t = n.controller?.text.trim() ?? '';
          if (t.isNotEmpty) blocks.add({'type': 'text', 'text': t});
        } else {
          blocks.add({'type': n.type, 'mediaId': n.resolvedMediaId});
        }
      }
      final topics = _topics.text
          .split(RegExp(r'[,，\s]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final saved = await ArticleApi.revise(
        widget.detail.item.id,
        title: title,
        blocks: blocks,
        topics: topics,
        circleId: widget.detail.item.circleId,
      );
      if (!mounted) return;
      // pending = 驳回后重提，还在审核；published = 已发布内容改完直接生效。
      AppToast.show(
        context,
        saved.item.status == 'pending' ? '已提交审核' : '已保存',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, e.toString());
    }
  }

  /// 上传这次新加的图。旧图一个字节都不重传——它们的 mediaId 直接回传。
  Future<void> _uploadNewImages() async {
    final fresh = _nodes.where((n) => n.local != null && n.mediaId == 0).toList();
    if (fresh.isEmpty) return;

    final tasks = <UploadTask>[];
    for (var i = 0; i < fresh.length; i++) {
      final img = fresh[i].local!;
      tasks.add(UploadTask(
        kind: 'image',
        path: img.path,
        ext: img.ext,
        size: img.size,
        width: img.width,
        height: img.height,
        label: '第 ${i + 1} 张图',
      ));
    }
    final queue = UploadQueue(articleId: widget.detail.item.id, tasks: tasks);
    _progress?.dispose();
    _progress = queue.progress;
    setState(() {
      _uploadTotal = tasks.length;
      _uploadDone = 0;
    });
    queue.progress.addListener(_onProgress);

    await queue.run();
    queue.progress.removeListener(_onProgress);

    if (queue.failedTasks.isNotEmpty) {
      final first = queue.failedTasks.first.error;
      queue.dispose();
      // 进度条绑的是已释放的 notifier，必须一起清掉，
      // 否则下一次 build 会读到已 dispose 的 ValueNotifier 直接报错。
      _progress = null;
      if (mounted) setState(() => _uploadTotal = 0);
      throw Exception(first.isEmpty ? '图片上传失败，请重试' : first);
    }
    for (var i = 0; i < fresh.length; i++) {
      fresh[i].mediaId = tasks[i].mediaId;
    }
    queue.dispose();
    _progress = null;
    if (mounted) setState(() => _busy = true);
  }

  void _onProgress() {
    // 字节进度换算成「已传完几张」，比百分比更好懂。
    final p = _progress?.value ?? 0;
    final done = (_uploadTotal * p).floor().clamp(0, _uploadTotal);
    if (done != _uploadDone && mounted) {
      setState(() => _uploadDone = done);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: Text(
          _isPublished ? '修改内容' : '修改后重提',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
        children: [
          if (widget.detail.item.status == 'rejected') _rejectNote(),
          if (_isPublished) _publishedNote(),
          _card(
            child: TextField(
              controller: _title,
              maxLength: 40,
              maxLines: 2,
              minLines: 1,
              decoration: const InputDecoration(
                hintText: '标题',
                border: InputBorder.none,
                counterText: '',
              ),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (final n in _nodes) ...[
            if (n.type == 'text')
              _card(
                child: TextField(
                  controller: n.controller,
                  maxLines: null,
                  minLines: 4,
                  maxLength: 5000,
                  decoration: const InputDecoration(
                    hintText: '正文',
                    border: InputBorder.none,
                    counterText: '',
                  ),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.8,
                    color: AppColors.textPrimary,
                  ),
                ),
              )
            else
              _mediaCard(n),
            const SizedBox(height: 10),
          ],
          if (!_isVideo) _addImageButton(),
          _card(
            child: TextField(
              controller: _topics,
              decoration: const InputDecoration(
                hintText: '话题（用逗号分隔，可留空）',
                border: InputBorder.none,
              ),
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_uploadTotal > 0 && _uploadDone < _uploadTotal)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: _progress?.value ?? 0,
                          minHeight: 3,
                          backgroundColor: AppColors.divider,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '正在上传图片 $_uploadDone/$_uploadTotal',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              SizedBox(
                height: 46,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _busy ? '提交中…' : (_isPublished ? '保存修改' : '重新提交审核'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 一块媒体。图片右上角带 ×（删了只是不再引用，文件还在服务端）；
  /// 视频没有 ×——服务端只接受 1 个视频块，删掉这条视频帖就不成立了。
  Widget _mediaCard(_EditNode n) {
    final isImage = n.type == 'image';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 96,
              height: 96,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (n.local != null)
                    Image.file(File(n.local!.path), fit: BoxFit.cover)
                  else if (isImage)
                    AppImage(url: ImageUrl.detail(n.block?.url ?? ''))
                  else
                    const ColoredBox(
                      color: Color(0xFF1C1C1E),
                      child: Icon(
                        Icons.play_circle_outline_rounded,
                        color: Colors.white70,
                        size: 30,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isImage ? '图片' : '视频',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isImage
                      ? (n.local != null ? '新添加，保存时上传' : '已在内容中')
                      : '视频本身不能更换，只能改标题与文案',
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (isImage)
            IconButton(
              onPressed: _busy ? null : () => _removeNode(n),
              icon: const Icon(Icons.close_rounded, size: 18),
              color: AppColors.textTertiary,
              tooltip: '删除这张图',
            ),
        ],
      ),
    );
  }

  Widget _addImageButton() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _addImages,
        icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
        label: Text('添加图片（$_imageCount/9）'),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: BorderSide(color: AppColors.divider),
          minimumSize: const Size(double.infinity, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Widget _rejectNote() {
    final note = widget.detail.item.reviewNote;
    if (note.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '驳回理由：$note',
        style: const TextStyle(
          fontSize: 12.5,
          height: 1.6,
          color: Color(0xFFB4283C),
        ),
      ),
    );
  }

  /// 已发布内容的规则提示。这条是整个「已发布可修改」里唯一新增的信息：
  /// 用户最想知道的是「我改完会不会别人看不到」。
  Widget _publishedNote() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7EC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded,
              size: 16, color: Color(0xFFB26A00)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '改完立刻生效，不会下线。已发布内容的修改不重新审核，'
              '但管理员仍可事后下架。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: Color(0xFFB26A00),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: child,
    );
  }
}
