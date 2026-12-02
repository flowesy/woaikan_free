import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../core/api_client.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/mention_editing_controller.dart';
import '../../../widgets/user_picker_sheet.dart';
import '../../square/circle/circle_icon.dart';
import '../../square/circle/circle_models.dart';
import '../../square/circle/circle_picker.dart';
import '../article_api.dart';
import 'publish_media.dart';
import 'publish_progress.dart';
import 'upload_queue.dart';

/// 发布页。
///
/// 正文是**块**：一段文字、一张图各是一块，顺序就是渲染顺序。
/// 所以图片能任意穿插在文字中间，而不是「一大段文字 + 末尾一堆图」。
///
/// 上传策略是「先骨架、后媒体」：
/// 点发布时先把标题与块结构落到服务端（100~300 毫秒），拿到文章编号，
/// 再并发上传文件。这样即使中途退出，文字也不会丢，
/// 而且每张图从上传那一刻起就绑在某个块上，不会出现无主的孤儿文件。
/// 解析页塞进来的预填内容（发布解析功能，2026-11-16）。
///
/// 解析页负责「粘贴 → 请求 → 勾选 → 下载到本地」，
/// 到这里已经变成和相册选出来一样的 LocalImage / LocalVideo。
/// 发布页只负责编辑标题正文 + 走既有上传链路 —— 一行发布逻辑都不用改。
class PublishSeed {
  const PublishSeed({
    required this.type,
    required this.title,
    this.body = '',
    this.images = const [],
    this.video,
  });

  final String type; // image_text / video
  final String title;
  final String body;

  /// 已经下载到本机的图片（走和相册选图一样的 LocalImage）。
  final List<LocalImage> images;

  /// 已经下载到本机的视频。
  final LocalVideo? video;
}

class PublishPage extends StatefulWidget {
  const PublishPage({
    super.key,
    this.initialType = 'image_text',
    this.seed,
  });

  /// image_text 或 video。由入口决定，进页面后不再切换——
  /// 图文与视频的编辑形态差太远，来回切只会让用户丢内容。
  final String initialType;

  /// 发布解析页传来的预填内容。为 null 时就是普通的从相册发布。
  final PublishSeed? seed;

  @override
  State<PublishPage> createState() => _PublishPageState();
}

/// 编辑期的一个块。
class EditBlock {
  EditBlock.text()
      : type = 'text',
        controller = MentionEditingController(),
        focus = FocusNode(),
        image = null;

  EditBlock.image(LocalImage this.image)
      : type = 'image',
        controller = null,
        focus = null;

  final String type;

  /// 文字块用带 @ 能力的控制器（底层存 `@[uid]`，屏幕画成 `@昵称`）。
  final MentionEditingController? controller;

  /// 只为了「@ 按钮插到哪一段」——插到用户最后点进去的那段。
  final FocusNode? focus;

  final LocalImage? image;
}

class _PublishPageState extends State<PublishPage> {
  final _titleCtrl = TextEditingController();

  /// 选中的小圈子。图文必选，视频恒为 null（服务端自动绑定，界面上不出现）。
  ///
  /// 不预设默认值：默认选中某个圈等于替用户做决定，而「归属哪个圈子」
  /// 正是这一版要用户自己表达的东西。
  CircleInfo? _circle;
  final _topicCtrl = TextEditingController();
  final _scroll = ScrollController();

  final List<EditBlock> _blocks = [];

  /// 用户最后点进去的那一段。@ 按钮优先插到这里；
  /// 没有焦点（刚进页面、或点在图片上）就退回第一段。
  int _focusedBlock = -1;

  LocalVideo? _video;
  LocalImage? _cover; // 用户自选封面（视频帖）
  String _audioPath = '';
  String _audioExt = '';
  int _audioSize = 0;

  bool _busy = false;
  double _progress = 0;
  String _phase = '';

  /// 上传中的任务列表。进度界面要按它逐格画状态，所以得留在 State 上，
  /// 不能只活在 _runPublish 的局部变量里。
  List<UploadTask> _uploadTasks = const [];
  final _meter = UploadSpeedometer();
  Duration? _remaining;

  int _sentBytes = 0;
  int _totalBytes = 0;

  bool get _isVideo => widget.initialType == 'video';

  @override
  void initState() {
    super.initState();
    // 两种模式都先给一个空段落：图文里它是正文的第一段，
    // 视频里它是那条简介。用户点进来就能直接写，不用先找「添加段落」。
    _blocks.add(EditBlock.text());

    final seed = widget.seed;
    if (seed != null) {
      // 解析页已经把媒体下载成 LocalImage / LocalVideo，
      // 这里塞进和「用户自己选的」完全一样的位置，发布链路无需区分来源。
      _titleCtrl.text = seed.title;
      if (seed.body.isNotEmpty) {
        _blocks.first.controller!.text = seed.body;
      }
      if (seed.type == 'image_text') {
        for (final img in seed.images.take(PublishMedia.maxImages)) {
          _blocks.add(EditBlock.image(img));
        }
      } else if (seed.video != null) {
        _video = seed.video;
      }
    }
  }

  @override
  void dispose() {
    for (final b in _blocks) {
      b.controller?.dispose();
      b.focus?.dispose();
    }
    _titleCtrl.dispose();
    _topicCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---- 块操作 ----

  void _addText() {
    setState(() => _blocks.add(EditBlock.text()));
    _scrollToBottom();
  }

  /// 选一个关注的人，插进正在写的那一段。
  ///
  /// 只能 @ 关注的人（用户 2026-11-23 定），所以这里不提供搜索全站用户。
  Future<void> _pickMention() async {
    final u = await UserPickerSheet.show(context);
    if (u == null || !mounted) return;

    var index = _focusedBlock;
    if (index < 0 || index >= _blocks.length || _blocks[index].type != 'text') {
      index = _blocks.indexWhere((b) => b.type == 'text');
    }
    if (index < 0) {
      // 一段文字都没有（理论上不会，进来就有一段）：先补一段再插。
      _addText();
      index = _blocks.length - 1;
    }

    final block = _blocks[index];
    block.controller!.insertMention(u.id, u.nickname);
    setState(() {});
    block.focus?.requestFocus();
  }

  /// 一次可以选多张，但总张数不超过 9。
  ///
  /// 先算「还差几张」，把剩余额度交给相册页，用户在相册里就能看到上限，
  /// 不会选了 9 张、回来只加进去 2 张。
  Future<void> _addImage() async {
    final images = _blocks.where((b) => b.type == 'image').length;
    final room = PublishMedia.maxImages - images;
    if (room <= 0) {
      _toast('最多只能放 ${PublishMedia.maxImages} 张图片');
      return;
    }
    try {
      final picked = await PublishMedia.pickImages(context, maxCount: room);
      if (picked.isEmpty || !mounted) return;
      setState(() {
        for (final img in picked) {
          _blocks.add(EditBlock.image(img));
        }
      });
      _scrollToBottom();
    } catch (e) {
      _toast('选图失败：$e');
    }
  }

  void _removeBlock(int index) {
    setState(() {
      _blocks[index].controller?.dispose();
      _blocks[index].focus?.dispose();
      _blocks.removeAt(index);
      _focusedBlock = -1;
    });
  }

  void _moveBlock(int index, int delta) {
    final to = index + delta;
    if (to < 0 || to >= _blocks.length) return;
    setState(() {
      final b = _blocks.removeAt(index);
      _blocks.insert(to, b);
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  // ---- 视频 ----

  Future<void> _pickVideo() async {
    try {
      final v = await PublishMedia.pickVideo(context);
      if (v == null || !mounted) return;
      setState(() {
        _video = v;
        _cover = null;
      });
    } on FormatException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('选视频失败：$e');
    }
  }

  Future<void> _pickCover() async {
    final img = await PublishMedia.pickCover(context);
    if (img == null) return;
    setState(() => _cover = img);
  }

  Future<void> _pickAudio() async {
    final files = await FilePicker.pickFiles(
      type: FileType.audio,
      compressionQuality: 0,
    );
    if (files.isEmpty) return;
    final f = files.first;
    if (f.path == null) return;
    final size = await File(f.path!).length();
    if (size > 50 << 20) {
      _toast('音频超过 50MB');
      return;
    }
    final name = f.name;
    final i = name.lastIndexOf('.');
    setState(() {
      _audioPath = f.path!;
      _audioExt = i > 0 ? name.substring(i + 1).toLowerCase() : 'mp3';
      _audioSize = size;
    });
  }

  // ---- 发布 ----

  Future<void> _publish() async {
    if (_busy) return;

    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      _toast('给这条内容起个标题');
      return;
    }
    if (_isVideo && _video == null) {
      _toast('先选一段视频');
      return;
    }
    if (!_isVideo &&
        _blocks.every((b) => b.type == 'text' && b.controller!.text.trim().isEmpty)) {
      _toast('正文还是空的');
      return;
    }
    // 图文与视频都必须归一个小圈子（2026-11-23 起视频不再自动绑隐藏圈）。
    // 这里不只拦，还直接把选择器弹出来——
    // 只说「请选择小圈子」然后让用户自己去找那一行，是最常见的摩擦。
    if (_circle == null) {
      _toast('请先选择一个小圈子');
      await _pickCircle();
      return;
    }

    setState(() {
      _busy = true;
      _progress = 0;
      _phase = '正在创建…';
    });

    try {
      await _runPublish(title);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(e is ApiException ? e.message : '发布失败：$e');
    }
  }

  Future<void> _runPublish(String title) async {
    // 1) 构造骨架：只说明「这块是文字还是图片」，文件此时还没上传。
    final payload = <Map<String, dynamic>>[];
    // payload 下标 → 待上传任务，拿到 blockIds 后再补 blockId。
    final mediaPlan = <int, UploadTask>{};

    if (_isVideo) {
      final intro = _blocks.isNotEmpty ? (_blocks.first.controller?.text ?? '') : '';
      if (intro.trim().isNotEmpty) {
        payload.add({'type': 'text', 'text': intro.trim()});
      }
      mediaPlan[payload.length] = UploadTask(
        kind: 'video',
        // 相册选的视频是 SAF 的 content:// uri（不复制文件）；
        // 解析下载的视频是本机文件，uri 为空、path 有值。
        // UploadTask.isStreamed 看 uri 是否为空，自动选原生流 / Dart 流，
        // 两种来源走同一条上传链路。
        uri: _video!.uri,
        path: _video!.localPath,
        ext: _video!.ext,
        size: _video!.size,
        width: _video!.width,
        height: _video!.height,
        durationMs: _video!.durationMs,
        label: '视频',
      );
      payload.add({'type': 'video'});
    } else {
      for (final b in _blocks) {
        if (b.type == 'text') {
          final t = b.controller!.text.trim();
          if (t.isEmpty) continue; // 空段落不进库
          payload.add({'type': 'text', 'text': t});
        } else {
          mediaPlan[payload.length] = UploadTask(
            kind: 'image',
            path: b.image!.path,
            ext: b.image!.ext,
            size: b.image!.size,
            width: b.image!.width,
            height: b.image!.height,
            label: '第 ${mediaPlan.length + 1} 张图',
          );
          payload.add({'type': 'image'});
        }
      }
    }

    if (payload.isEmpty) {
      throw const FormatException('正文还是空的');
    }

    final draft = await ArticleApi.createDraft(
      articleType: _isVideo ? 'video' : 'image_text',
      title: title,
      blocks: payload,
      visibility: _visibility,
      topics: _topics(),
      // 两类形态同义：都必须带用户选的小圈子（服务端只认这一项）。
      circleId: _circle?.id ?? 0,
    );

    // 2) 把任务和块号对上，再补上视频封面。
    final tasks = <UploadTask>[];
    for (final entry in mediaPlan.entries) {
      final t = entry.value;
      final blockId = entry.key < draft.blockIds.length
          ? draft.blockIds[entry.key]
          : 0;
      tasks.add(UploadTask(
        kind: t.kind,
        path: t.path,
        uri: t.uri,
        ext: t.ext,
        size: t.size,
        blockId: blockId,
        width: t.width,
        height: t.height,
        durationMs: t.durationMs,
        label: t.label,
      ));
    }

    String coverPath = _cover?.path ?? '';
    if (_isVideo) {
      // 用户没自选就用自动截的第 0.5 秒那一帧。
      if (coverPath.isEmpty && (_video!.coverPath.isNotEmpty)) {
        coverPath = _video!.coverPath;
      }
      if (coverPath.isNotEmpty) {
        tasks.add(UploadTask(
          kind: 'cover',
          path: coverPath,
          ext: 'jpg',
          size: await File(coverPath).length(),
          width: _cover?.width ?? _video!.coverWidth,
          height: _cover?.height ?? _video!.coverHeight,
          label: '封面',
        ));
      }
    }
    if (_audioPath.isNotEmpty) {
      tasks.add(UploadTask(
        kind: 'audio',
        path: _audioPath,
        ext: _audioExt,
        size: _audioSize,
        label: '配乐',
      ));
    }

    // 3) 上传
    final queue = UploadQueue(articleId: draft.articleId, tasks: tasks);
    queue.progress.addListener(() {
      if (!mounted) return;
      _meter.tick(queue.sentBytes);
      setState(() {
        _progress = queue.progress.value;
        _phase = '正在上传';
        _sentBytes = queue.sentBytes;
        _totalBytes = queue.totalBytes;
        _remaining = _meter.remaining(queue.totalBytes, queue.sentBytes);
      });
    });

    if (tasks.isNotEmpty) {
      _meter.reset();
      setState(() {
        _phase = '正在上传';
        _uploadTasks = tasks;
        _sentBytes = 0;
        _totalBytes = queue.totalBytes;
        _remaining = null;
      });
      await queue.run();
    }

    // 4) 有失败就问用户怎么办
    if (queue.failedTasks.isNotEmpty) {
      final choice = await _askFailed(queue.failedTasks);
      if (choice == null) {
        // 放弃：文章转 abandoned，已传的媒体留着
        await ArticleApi.abandon(draft.articleId).catchError((_) {});
        queue.dispose();
        if (!mounted) return;
        setState(() => _busy = false);
        Navigator.of(context).pop(false);
        return;
      }
      if (choice == _FailedChoice.retry) {
        setState(() => _phase = '正在重试…');
        await queue.retryFailed();
        if (queue.failedTasks.isNotEmpty) {
          queue.dispose();
          if (!mounted) return;
          setState(() => _busy = false);
          _toast('还有 ${queue.failedTasks.length} 件没传上去，可以稍后再试');
          return;
        }
      }
      // 选「继续发」：不传的那些块由服务端在发布时清掉，这里不做额外处理。
    }

    // 5) 发布
    setState(() {
      _phase = '正在发布…';
      _progress = 1;
    });
    final coverTask = tasks.where((t) => t.kind == 'cover' && t.done);
    final published = await ArticleApi.publish(
      draft.articleId,
      coverMediaId: coverTask.isEmpty ? 0 : coverTask.first.mediaId,
    );
    queue.dispose();

    if (!mounted) return;
    // 审核关闭时服务端直接给 published；开启时是 pending。
    // 文案必须跟着状态走，不能一律说「发布成功」——那会让用户
    // 以为别人已经能看到了。
    await _showSubmitted(published.item.status == 'pending');
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  /// 发布后的结果弹窗。审核中与直接成功共用一套外观，只换图标与文案。
  Future<void> _showSubmitted(bool pending) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppDialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
              child: Column(
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF0EBFF),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      pending
                          ? Icons.hourglass_top_rounded
                          : Icons.check_rounded,
                      size: 30,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    pending ? '已提交审核' : '发布成功',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    pending
                        ? '内容会在管理员审核后公开，审核结果会通过通知告诉你。'
                        : '现在所有人都能看到了。',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.7,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: AppDialogButton(
                label: '知道了',
                color: AppColors.primary,
                textColor: Colors.white,
                bold: true,
                onTap: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 上传失败后问用户怎么办。
  ///
  /// 一定要把**每一件的具体原因**列出来。之前这里只写「网络可能不太稳」，
  /// 结果把服务端返回的「扩展名不支持」吞掉了 —— 用户看到的是「1 件没传上去」，
  /// 排查方向直接被带偏到网络上。失败原因必须能被人看见。
  Future<_FailedChoice?> _askFailed(List<UploadTask> failed) {
    return showDialog<_FailedChoice>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppDialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '有 ${failed.length} 件没传上去',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '已经传上去的内容不会丢，可以重试或去掉这几件继续发布。',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  // 原因清单：标签 + 服务端原文。
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final t in failed.take(5))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text(
                              '${t.label.isEmpty ? '这一件' : t.label} · ${t.error.isEmpty ? '上传失败' : t.error}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: Color(0xFFB4283C),
                              ),
                            ),
                          ),
                        if (failed.length > 5)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              '还有 ${failed.length - 5} 件…',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textTertiary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Column(
                children: [
                  AppDialogButton(
                    label: '重试这几件',
                    onTap: () => Navigator.of(ctx).pop(_FailedChoice.retry),
                    color: AppColors.primary,
                    textColor: Colors.white,
                  ),
                  const SizedBox(height: 8),
                  AppDialogButton(
                    label: '去掉它们继续发',
                    onTap: () => Navigator.of(ctx).pop(_FailedChoice.skip),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text(
                  '放弃发布',
                  style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- 表单取值 ----

  String _visibility = 'public';

  List<String> _topics() {
    final raw = _topicCtrl.text;
    if (raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'[\s,，#＃]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(5)
        .toList();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  // ---- 构建 ----

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 上传中不让返回：退出去这批上传就断了，用户会以为发出去了。
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _busy) {
          _toast('正在发布，请不要退出');
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _topBar(),
                  Expanded(
                    child: Stack(
                      children: [
                        ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(18, 2, 18, 120),
                          children: [
                            _titleField(),
                            // 视频与图文一样要选圈（2026-11-23 起视频也归用户选的圈）。
                            _circleRow(),
                            const SizedBox(height: 6),
                            if (_isVideo) ..._videoBody() else ..._imageBody(),
                            const SizedBox(height: 18),
                            _topicField(),
                            const SizedBox(height: 14),
                            _visibilityRow(),
                          ],
                        ),
                        // 图文上传：卡片贴底，上面的正文照样能滚着看。
                        if (_busy && !_isVideo)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: _imageUploadCard(),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // 视频上传：全屏。一个大文件要传几分钟，全屏把「这一屏就是这件事」说清楚。
            if (_busy && _isVideo)
              Positioned.fill(
                child: VideoUploadOverlay(
                  progress: _progress,
                  sentBytes: _sentBytes,
                  totalBytes: _totalBytes,
                  phase: _phase,
                  remaining: _remaining,
                ),
              ),
          ],
        ),
        bottomNavigationBar: _busy ? null : _bottomBar(),
      ),
    );
  }

  /// 手写顶栏，不用 Material 的 AppBar。
  ///
  /// 两个原因：本项目其余页面都是「大字标题 + 内容」的写法，AppBar 会把标题
  /// 压成 17px 并加一条分割线，混在一起显得碎；另外标题要居中、右侧要放
  /// 一个渐变按钮，AppBar 的 actions 区域对齐起来反而更绕。
  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 22),
            color: AppColors.textPrimary,
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              _isVideo ? '发布视频' : '发布图文',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          GestureDetector(
            onTap: _busy ? null : _publish,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                '发布',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _titleField() {
    return TextField(
      controller: _titleCtrl,
      maxLength: 40,
      maxLines: null,
      textInputAction: TextInputAction.next,
      style: const TextStyle(
        fontSize: 21,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
      decoration: const InputDecoration(
        hintText: '添加标题',
        hintStyle: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w700,
          color: AppColors.textTertiary,
        ),
        border: InputBorder.none,
        counterText: '',
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  List<Widget> _imageBody() {
    return [
      const SizedBox(height: 2),
      for (var i = 0; i < _blocks.length; i++) _blockView(i),
      const SizedBox(height: 8),
      Row(
        children: [
          _addButton(
            icon: Icons.notes_rounded,
            label: '段落',
            onTap: _addText,
          ),
          const SizedBox(width: 10),
          _addButton(
            icon: Icons.image_outlined,
            label: '图片',
            onTap: _addImage,
          ),
          const SizedBox(width: 10),
          // 三个并排刚好放得下（每个约 74 宽，页宽 324）。
          _addButton(
            icon: Icons.alternate_email_rounded,
            label: '艾特',
            onTap: _pickMention,
          ),
        ],
      ),
    ];
  }

  Widget _blockView(int index) {
    final b = _blocks[index];

    if (b.type == 'text') {
      return _BlockShell(
        index: index,
        total: _blocks.length,
        onMove: _moveBlock,
        onRemove: _removeBlock,
        child: TextField(
          controller: b.controller,
          focusNode: b.focus,
          // 记下用户正在写哪一段，@ 按钮就插到这一段里。
          onTap: () => _focusedBlock = index,
          maxLines: null,
          // 两行起步就够：给三行会让空段落看起来像一大片留白，
          // 而用户真正写了内容之后高度会自动长，不需要预留。
          minLines: 2,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(
            fontSize: 15.5,
            height: 1.72,
            color: AppColors.textPrimary,
          ),
          decoration: const InputDecoration(
            hintText: '写点什么…',
            hintStyle: TextStyle(fontSize: 15.5, color: AppColors.textTertiary),
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      );
    }

    final img = b.image!;
    return _BlockShell(
      index: index,
      total: _blocks.length,
      onMove: _moveBlock,
      onRemove: _removeBlock,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: img.aspectRatio.clamp(0.55, 1.9),
          child: Image.file(
            File(img.path),
            // 2026-11-23：预览也不裁切，整图可见，比例不符就留白。
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => Container(
              color: const Color(0xFFF3F1F9),
              alignment: Alignment.center,
              child: const Icon(Icons.broken_image_outlined,
                  color: AppColors.textTertiary),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _videoBody() {
    return [
      const SizedBox(height: 8),
      if (_video == null)
        _pickVideoCard()
      else ...[
        _videoPreview(),
        const SizedBox(height: 10),
        Row(
          children: [
            _smallPill('换视频', onTap: _pickVideo),
            const SizedBox(width: 8),
            _smallPill('换封面', onTap: _pickCover),
            const SizedBox(width: 8),
            _smallPill(
              _audioPath.isEmpty ? '加配乐' : '已加配乐',
              onTap: _pickAudio,
              active: _audioPath.isNotEmpty,
            ),
            if (_audioPath.isNotEmpty) ...[
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => setState(() {
                  _audioPath = '';
                  _audioExt = '';
                  _audioSize = 0;
                }),
                child: const Icon(Icons.close_rounded,
                    size: 16, color: AppColors.textTertiary),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _blocks.isEmpty ? null : _blocks.first.controller,
          focusNode: _blocks.isEmpty ? null : _blocks.first.focus,
          onTap: () => _focusedBlock = 0,
          maxLines: 4,
          minLines: 2,
          style: const TextStyle(
            fontSize: 15,
            height: 1.7,
            color: AppColors.textPrimary,
          ),
          decoration: const InputDecoration(
            hintText: '写点介绍…（选填）',
            hintStyle: TextStyle(fontSize: 15, color: AppColors.textTertiary),
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: (_) {},
        ),
        const SizedBox(height: 10),
        // 视频帖只有一个文字块（那段简介），@ 就插在它里面。
        Row(
          children: [
            _addButton(
              icon: Icons.alternate_email_rounded,
              label: '艾特',
              onTap: _pickMention,
            ),
          ],
        ),
        if (_blocks.isEmpty) const SizedBox.shrink(),
      ],
    ];
  }

  Widget _pickVideoCard() {
    return GestureDetector(
      onTap: _pickVideo,
      child: Container(
        height: 200,
        decoration: BoxDecoration(
          color: const Color(0xFFF7F5FC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE8E2F7), width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(Icons.video_library_outlined,
                  size: 26, color: AppColors.primary),
            ),
            const SizedBox(height: 12),
            const Text(
              '选一段视频',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              '单个，最大 200MB',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _videoPreview() {
    final v = _video!;
    final cover = _cover?.path ?? v.coverPath;
    final seconds = (v.durationMs / 1000).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: v.aspectRatio <= 0 ? 0.75 : v.aspectRatio.clamp(0.5, 1.6),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: AppColors.videoBg),
            if (cover.isNotEmpty)
              // 封面同样不裁切：外面已经是黑底，contain 反而更像播放器。
              Image.file(File(cover), fit: BoxFit.contain)
            else
              const Center(
                child: Icon(Icons.movie_outlined, size: 40, color: Colors.white24),
              ),
            const Center(
              child: Icon(Icons.play_circle_fill_rounded,
                  size: 52, color: Colors.white70),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topicField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Text(
            '#',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _topicCtrl,
              style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
              decoration: const InputDecoration(
                hintText: '加话题，多个用空格分开（选填）',
                hintStyle: TextStyle(fontSize: 13, color: AppColors.textTertiary),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 选圈那一行。放在标题正下方，不放到页面底部——
  /// 「归属哪个圈子」是发帖时要做的第一个决定，和标题同一层级；
  /// 塞到「谁能看」旁边会被当成可选项，而它是必选。
  Widget _circleRow() {
    final picked = _circle;
    return GestureDetector(
      onTap: _pickCircle,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Color(0xFFF2F2F4), width: 0.5),
          ),
        ),
        child: Row(
          children: [
            if (picked != null)
              CircleIcon(circle: picked, size: 22, radius: 7)
            else
              const Icon(Icons.groups_2_outlined,
                  size: 17, color: AppColors.primary),
            const SizedBox(width: 7),
            Text(
              picked?.name ?? '选择小圈子',
              style: TextStyle(
                fontSize: 13,
                fontWeight: picked == null ? FontWeight.w600 : FontWeight.w500,
                color: picked == null
                    ? AppColors.primary
                    : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              picked == null ? '必选' : '· ${picked.postCountLabel}',
              style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.textTertiary,
              ),
            ),
            const Spacer(),
            const Icon(Icons.chevron_right_rounded,
                size: 18, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCircle() async {
    final picked = await showCirclePicker(context);
    if (picked == null || !mounted) return;
    setState(() => _circle = picked);
  }

  Widget _visibilityRow() {
    return Row(
      children: [
        const Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.textSecondary),
        const SizedBox(width: 6),
        const Text(
          '谁能看',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 10),
        _choiceChip('公开', _visibility == 'public', () {
          setState(() => _visibility = 'public');
        }),
        const SizedBox(width: 8),
        _choiceChip('仅自己', _visibility == 'private', () {
          setState(() => _visibility = 'private');
        }),
      ],
    );
  }

  Widget _choiceChip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFF1EBFE) : const Color(0xFFF4F4F6),
          borderRadius: BorderRadius.circular(20),
          border: active
              ? Border.all(color: AppColors.primary.withValues(alpha: 0.5), width: 1)
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _addButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F5FC),
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: const Color(0xFFEBE5F8), width: 1),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: AppColors.primary),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _smallPill(String label, {required VoidCallback onTap, bool active = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFF1EBFE) : const Color(0xFFF4F4F6),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: active ? AppColors.primary : AppColors.textSecondary,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded,
                size: 14, color: AppColors.textTertiary),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                _isVideo ? '视频不超过 200MB' : '最多 9 张图，单张不超过 20MB',
                style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
              ),
            ),
            Text(
              '${_blocks.where((b) => b.type == 'image').length}/9',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
            ),
          ],
        ),
      ),
    );
  }

  /// 图文的底部上传卡片。
  ///
  /// 只把图片排成格子：封面、配乐是附属件，塞进九宫格只会让用户
  /// 以为「我明明选了 5 张图，怎么多出两格」。
  Widget _imageUploadCard() {
    final imageTasks = _uploadTasks.where((t) => t.kind == 'image');
    return ImageTextUploadCard(
      slots: [
        for (final t in imageTasks)
          UploadSlot(
            thumbPath: t.path,
            progress: t.progress,
            done: t.done,
            failed: t.error.isNotEmpty,
          ),
      ],
      progress: _progress,
      sentBytes: _sentBytes,
      totalBytes: _totalBytes,
      phase: _phase,
      remaining: _remaining,
    );
  }
}

enum _FailedChoice { retry, skip }

/// 每个块的外壳：上面是内容，下面一排很淡的操作按钮。
///
/// 上移/下移而不是拖拽：拖拽在长文里很容易误触，
/// 两个箭头虽然朴素，但一眼就知道按了会发生什么。
class _BlockShell extends StatelessWidget {
  const _BlockShell({
    required this.index,
    required this.total,
    required this.onMove,
    required this.onRemove,
    required this.child,
  });

  final int index;
  final int total;
  final void Function(int index, int delta) onMove;
  final void Function(int index) onRemove;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          child,
          // 三个操作icon紧凑靠右排成一组。
          // 之前左右分开摆，视觉上像三个不相干的符号散在一条线上。
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _icon(
                Icons.keyboard_arrow_up_rounded,
                index == 0 ? null : () => onMove(index, -1),
              ),
              _icon(
                Icons.keyboard_arrow_down_rounded,
                index == total - 1 ? null : () => onMove(index, 1),
              ),
              _icon(Icons.delete_outline_rounded, () => onRemove(index)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _icon(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap();
            },
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Icon(
          icon,
          size: 17,
          color: onTap == null
              ? AppColors.textTertiary.withValues(alpha: 0.35)
              : AppColors.textTertiary,
        ),
      ),
    );
  }
}
