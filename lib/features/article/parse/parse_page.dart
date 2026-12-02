import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../core/api_client.dart';
import '../../../widgets/app_toast.dart';
import '../publish/publish_media.dart';
import '../publish/publish_page.dart';
import 'gallery_saver.dart';
import 'parse_api.dart';
import 'parse_downloader.dart';
import 'parse_models.dart';

/// 发布解析页。
///
/// 入口：底部「+」→ 发布解析。
/// 流程：粘贴分享口令 → 点「开始解析」→ 后端随机给一个 API → App 自己请求
/// 第三方 → 认出图片/视频 → **下载到本机缓存** → 展示 → 勾选 / 存相册 → 去发布。
///
/// 这里是**图文与视频共用的统一入口**，页面标题不写「视频」：
/// 解析结果是什么，结果区就长什么样，用户粘之前不需要先选类型。
///
/// 解析出的媒体下载到 `cacheDir/wak_parse/`，和相册选出来的
/// LocalImage / LocalVideo 是同一类型，交给 PublishPage 走既有发布链路。
/// 不主动清理缓存，设置页有独立的「清除解析缓存」按钮。
class ParsePage extends StatefulWidget {
  const ParsePage({super.key});

  static Route<bool> route() =>
      MaterialPageRoute<bool>(builder: (_) => const ParsePage());

  @override
  State<ParsePage> createState() => _ParsePageState();
}

class _ParsePageState extends State<ParsePage> {
  final _input = TextEditingController();
  ParsedMedia? _result;
  bool _working = false;
  bool _saving = false;
  String _error = '';

  /// 图片勾选集合，用 URL 下标做 key（下载后的 LocalImage 另存）。
  final Set<int> _selectedImages = {};

  /// 下载好的图片（顺序和 _result.imageUrls 对应）。
  final Map<int, LocalImage> _downloadedImages = {};

  /// 下载好的视频。
  ParsedVideoFile? _downloadedVideo;

  bool get _allSelected =>
      _downloadedImages.isNotEmpty &&
      _selectedImages.length == _downloadedImages.length;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _toast(String msg, {AppToastTone tone = AppToastTone.info}) {
    if (!mounted) return;
    AppToast.show(context, msg, tone: tone);
  }

  /// 从剪贴板取内容填进输入框。
  ///
  /// 这是用户主动点击，读一次就够；不像邀请码那样需要在启动时偷偷读。
  /// Android 12+ 会因此弹一次系统提示，属于预期。
  Future<void> _pasteFromClipboard() async {
    try {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      final t = (d?.text ?? '').trim();
      if (t.isEmpty) {
        _toast('剪贴板里没有内容');
        return;
      }
      _input.text = t;
      _input.selection = TextSelection.collapsed(offset: t.length);
    } catch (_) {
      _toast('读取剪贴板失败，请长按输入框粘贴');
    }
  }

  void _clearInput() {
    _input.clear();
    setState(() {});
  }

  /// 开始解析：解析 + 下载到本地。
  Future<void> _start() async {
    if (_working) return;
    final text = _input.text.trim();
    if (text.isEmpty) {
      _toast('先粘贴分享链接');
      return;
    }

    setState(() {
      _working = true;
      _saving = false;
      _error = '';
      _result = null;
      _selectedImages.clear();
      _downloadedImages.clear();
      _downloadedVideo = null;
    });

    try {
      final parsed = await ParseApi.resolveText(text);
      if (!mounted) return;
      setState(() => _result = parsed);

      // 解析成功后立刻把媒体下载到本机 —— 展示、存相册、发布都读这份缓存。
      if (parsed.isVideo) {
        final v = await ParseDownloader.downloadVideo(parsed.videoUrl);
        if (!mounted) return;
        if (v == null) {
          setState(() => _error = '视频下载失败，再点一次试试');
        } else {
          setState(() => _downloadedVideo = v);
        }
      } else {
        for (var i = 0; i < parsed.imageUrls.length; i++) {
          final img = await ParseDownloader.downloadImage(
            parsed.imageUrls[i],
            i,
          );
          if (!mounted) return;
          if (img != null) {
            setState(() {
              _downloadedImages[i] = img;
              // 默认全选：用户点「开始解析」就是想要这些图，再让他逐张点一遍
              // 是多余动作；不想发的自己取消。
              _selectedImages.add(i);
            });
          }
        }
      }
    } on ParseException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '解析失败：$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// 去发布：把已下载的本机媒体塞进 PublishPage。
  Future<void> _goPublish() async {
    final parsed = _result;
    if (parsed == null) return;

    if (parsed.isVideo && _downloadedVideo == null) {
      _toast('视频还没下载好');
      return;
    }
    if (parsed.isImage && _selectedImages.isEmpty) {
      _toast('至少选 1 张再发布');
      return;
    }

    final seed = PublishSeed(
      type: parsed.kind,
      title: parsed.title,
      // 解析结果没有正文字段；拿不到就不填，省得用户每次还要删。
      body: '',
      images: parsed.isImage
          ? _selectedImages
              .where((i) => _downloadedImages.containsKey(i))
              .map((i) => _downloadedImages[i]!)
              .toList()
          : const [],
      video: parsed.isVideo ? _toVideoLocal() : null,
    );

    final published = await Navigator.of(context).push<bool>(
      PublishPageRoute(seed: seed),
    );
    if (published == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  /// 存相册：只搬登记，不重新下载。
  ///
  /// 图文按勾选逐张保存；视频保存当前下载好的那一个。
  Future<void> _saveSelected() async {
    if (_saving) return;
    final parsed = _result;
    if (parsed == null) return;

    setState(() => _saving = true);
    var saved = 0;
    try {
      if (parsed.isVideo) {
        final v = _downloadedVideo;
        if (v == null) {
          _toast('视频还没下载好');
          return;
        }
        await GallerySaver.save(v.path, isVideo: true);
        saved = 1;
      } else {
        final indexes = _selectedImages.toList()..sort();
        for (final i in indexes) {
          final img = _downloadedImages[i];
          if (img == null) continue;
          await GallerySaver.save(img.path, isVideo: false);
          saved++;
        }
      }
      if (saved > 0) {
        _toast(
          '已保存 $saved 项到相册「我爱看app」',
          tone: AppToastTone.success,
        );
      }
    } on PlatformException catch (e) {
      _toast(e.message ?? '保存失败');
    } catch (_) {
      _toast('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 解析视频 → LocalVideo。
  ///
  /// 解析视频是本机文件，没有 content:// uri，所以 uri 留空、只给 path。
  /// PublishPage 构造 UploadTask 时会据此走 Dart 流式 PUT（不是原生 SAF PUT）。
  LocalVideo? _toVideoLocal() {
    final v = _downloadedVideo;
    if (v == null) return null;
    return LocalVideo(
      uri: '',
      localPath: v.path,
      name: 'parsed_video.${v.ext}',
      width: v.width,
      height: v.height,
      durationMs: v.durationMs,
      size: v.size,
      ext: v.ext,
      coverPath: v.coverPath,
      coverWidth: v.coverWidth,
      coverHeight: v.coverHeight,
    );
  }

  void _toggleImage(int i) {
    setState(() {
      if (_selectedImages.contains(i)) {
        _selectedImages.remove(i);
      } else {
        _selectedImages.add(i);
      }
    });
  }

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selectedImages.clear();
      } else {
        _selectedImages.addAll(_downloadedImages.keys);
      }
    });
  }

  String _fmtSize(int bytes) {
    if (bytes <= 0) return '—';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  String _fmtDuration(int ms) {
    final total = (ms / 1000).round();
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('发布解析'),
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(18, 6, 18, _result == null ? 24 : 110),
          children: [
            _intro(),
            const SizedBox(height: 16),
            _inputCard(),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 14),
              _errorCard(),
            ],
            if (_result != null) ...[
              const SizedBox(height: 20),
              _resultView(),
            ],
          ],
        ),
      ),
      bottomNavigationBar: _result == null ? null : _bottomActions(),
    );
  }

  /// 顶部一句话 + 两个类型标签。
  ///
  /// 标签不是筛选器，只是告诉用户「这里图文和视频都能解析」；
  /// 做成可点的分段控件会让人以为要先选类型，反而多一步。
  Widget _intro() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '图文、视频，粘贴一个链接就够',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _typeChip('图文'),
            const SizedBox(width: 6),
            _typeChip('视频'),
            const SizedBox(width: 8),
            const Text(
              '同一个入口',
              style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
            ),
          ],
        ),
      ],
    );
  }

  Widget _typeChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.settingsCard,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _inputCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '分享链接',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _input,
            minLines: 3,
            maxLines: 5,
            style: const TextStyle(fontSize: 13, height: 1.5),
            decoration: InputDecoration(
              hintText: '把复制的内容粘贴到这里',
              hintStyle: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textTertiary,
              ),
              filled: true,
              fillColor: AppColors.settingsCard,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.all(11),
              isDense: true,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton.icon(
                onPressed: _working ? null : _pasteFromClipboard,
                icon: const Icon(Icons.content_paste_rounded, size: 15),
                label: const Text('从剪贴板粘贴'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: _working ? null : _clearInput,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textTertiary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  textStyle: const TextStyle(fontSize: 12),
                ),
                child: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: AppSizes.buttonHeight,
            child: ElevatedButton(
              onPressed: _working ? null : _start,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.divider,
                disabledForegroundColor: AppColors.textTertiary,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSizes.cardRadius),
                ),
              ),
              child: _working
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 8),
                        Text(
                          '解析中…',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  : const Text(
                      '开始解析',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
          if (_working) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: const LinearProgressIndicator(
                minHeight: 3,
                backgroundColor: AppColors.settingsCard,
                color: AppColors.primary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _errorCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 17, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error,
              style: TextStyle(fontSize: 12.5, color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultView() {
    final parsed = _result!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: AppColors.success,
            ),
            const SizedBox(width: 6),
            const Text(
              '解析完成',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.settingsCard,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                parsed.isVideo ? '视频' : '图文',
                style: const TextStyle(fontSize: 11, color: AppColors.primary),
              ),
            ),
            const Spacer(),
            Text(
              parsed.isVideo
                  ? (_downloadedVideo == null ? '下载中…' : '已下载')
                  : '已下载 ${_downloadedImages.length} 张',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textTertiary,
              ),
            ),
          ],
        ),
        if (parsed.title.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            parsed.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (parsed.isVideo) _videoResult() else _imageResult(),
      ],
    );
  }

  Widget _videoResult() {
    final v = _downloadedVideo;
    if (v == null) {
      return Container(
        height: 180,
        decoration: BoxDecoration(
          color: AppColors.settingsCard,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: const Text('视频下载中…', style: TextStyle(fontSize: 13)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 200,
          decoration: BoxDecoration(
            color: AppColors.videoBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Stack(
            children: [
              const Center(
                child: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 52,
                  color: Colors.white70,
                ),
              ),
              if (v.width > 0 && v.height > 0)
                Positioned(
                  left: 10,
                  top: 10,
                  child: _mediaBadge('${v.width}×${v.height}'),
                ),
              if (v.durationMs > 0)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: _mediaBadge(_fmtDuration(v.durationMs)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${_fmtSize(v.size)} · ${v.ext.toUpperCase()}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
        ),
      ],
    );
  }

  Widget _mediaBadge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 10.5, color: Colors.white),
      ),
    );
  }

  Widget _imageResult() {
    final images = _downloadedImages;
    if (images.isEmpty) {
      return Container(
        height: 120,
        decoration: BoxDecoration(
          color: AppColors.settingsCard,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: const Text('图片下载中…', style: TextStyle(fontSize: 13)),
      );
    }
    return Column(
      children: [
        Row(
          children: [
            Text(
              '已选 ${_selectedImages.length}/${images.length}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: _toggleAll,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: const TextStyle(fontSize: 12),
              ),
              child: Text(_allSelected ? '取消全选' : '全选'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: images.length,
          itemBuilder: (context, index) {
            final entry = images.entries.elementAt(index);
            final i = entry.key;
            final img = entry.value;
            final selected = _selectedImages.contains(i);
            return GestureDetector(
              onTap: () => _toggleImage(i),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(File(img.path), fit: BoxFit.cover),
                  ),
                  if (!selected)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected ? AppColors.primary : Colors.white,
                      size: 20,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  /// 底部固定操作条：左存相册、右去发布。
  ///
  /// 视频与图文共用一条，只换左边文案；没有可操作内容时两个按钮都置灰，
  /// 避免用户点了才发现没下载完。
  Widget _bottomActions() {
    final parsed = _result!;
    final ready = parsed.isVideo
        ? _downloadedVideo != null
        : _selectedImages.isNotEmpty;
    final saveLabel = parsed.isVideo
        ? '存相册'
        : '存所选 ${_selectedImages.length} 张';

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: OutlinedButton(
                  onPressed: (_saving || !ready) ? null : _saveSelected,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: BorderSide(color: AppColors.divider),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    _saving ? '保存中…' : saveLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 44,
                child: ElevatedButton(
                  onPressed: (ready && !_working) ? _goPublish : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.divider,
                    disabledForegroundColor: AppColors.textTertiary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    !ready && parsed.isImage ? '至少选 1 张' : '去发布',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 带 seed 的发布页路由。
class PublishPageRoute<T> extends MaterialPageRoute<T> {
  PublishPageRoute({required PublishSeed seed, super.settings})
      : super(builder: (_) => PublishPage(
            initialType: seed.type,
            seed: seed,
          ));
}
