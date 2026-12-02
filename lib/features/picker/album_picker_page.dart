import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../app/theme.dart';
import '../../core/album_media.dart';
import 'widgets/album_sheet.dart';
import 'widgets/asset_tile.dart';

/// 自建相册选择页。
///
/// 为什么不用系统照片选择器：Android 13 起，只要发 `image/*` 的选择请求，
/// 系统会强制换成 Photo Picker，而它只有一条按时间倒序的大网格，
/// 不按文件夹分组 —— 自己整理的 Pictures/xxx、微信 QQ 存图的目录都看不到。
/// 这一页读的是 MediaStore 的 BUCKET_ID（真实目录），所以能按相册切换。
///
/// 两种模式共用一个页面：
///  - `maxCount == 1`：点一张立刻返回（头像、视频封面走这条）
///  - `maxCount > 1`：点击切换选中、右上角「完成(n)」返回（发图文走这条）
///
/// 第三维是 [kind]：`image` 读图片，`video` 读视频（2026-11-18 加）。
/// 两条通道共用同一套相册分组、分页与骨架，只是过滤类型和返回类型不同。
/// 视频选中后返回 [AssetEntity] 本身，uri 由上层去拿 —— 这一层不该知道
/// 「上传要用 content://」这种事。
///
/// 返回的是 [ImageSource] 而不是字节：9 张 20MB 的原图一起读进内存会 OOM，
/// 读字节这一步交给真正需要它的地方逐张做。
class AlbumPickerPage extends StatefulWidget {
  const AlbumPickerPage({
    super.key,
    required this.access,
    this.maxCount = 1,
    this.kind = AssetType.image,
  });

  final AlbumAccess access;

  /// 最多选几张。1 表示单选（点一下即返回）。
  final int maxCount;

  /// 读图片还是读视频。
  final AssetType kind;

  bool get multi => maxCount > 1;

  bool get video => kind == AssetType.video;

  /// 单张：头像 / 视频封面。
  static Route<PickedImage> route({required AlbumAccess access}) =>
      MaterialPageRoute<PickedImage>(
        builder: (_) => AlbumPickerPage(access: access),
      );

  /// 多张：发图文（最多 9 张）。
  static Route<List<ImageSource>> multiRoute({
    required AlbumAccess access,
    int maxCount = 9,
  }) =>
      MaterialPageRoute<List<ImageSource>>(
        builder: (_) => AlbumPickerPage(access: access, maxCount: maxCount),
      );

  /// 单段视频：发视频。返回选中的 [AssetEntity]，uri 由调用方去取。
  static Route<AssetEntity> videoRoute({required AlbumAccess access}) =>
      MaterialPageRoute<AssetEntity>(
        builder: (_) => AlbumPickerPage(
          access: access,
          kind: AssetType.video,
        ),
      );

  @override
  State<AlbumPickerPage> createState() => _AlbumPickerPageState();
}

class _AlbumPickerPageState extends State<AlbumPickerPage> {
  static const _pageSize = 80;

  final ScrollController _scroll = ScrollController();

  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  AssetPathEntity? _current;
  List<AssetEntity> _assets = <AssetEntity>[];

  /// 已选中的图，用 id 做键。用 LinkedHashMap 保证「按点击顺序」，
  /// 用户上传的顺序和点选的顺序一致，不会因为翻相册而乱掉。
  final Map<String, AssetEntity> _selected = <String, AssetEntity>{};

  bool _initializing = true;
  bool _busy = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _init();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final albums = await AlbumMedia.albums(kind: widget.kind);
      if (albums.isEmpty) {
        if (mounted) setState(() => _initializing = false);
        return;
      }
      // 不记上次选的相册：每次进都从「最近」开始。
      // 想看某个文件夹，用顶栏的相册下拉自己选，比「上次看到哪儿」更好找。
      final current = AlbumMedia.recentOf(albums);
      final first = await AlbumMedia.assets(current, 0);

      if (!mounted) return;
      setState(() {
        _albums = albums;
        _current = current;
        _assets = first;
        _hasMore = first.length >= _pageSize;
        _initializing = false;
      });
    } catch (_) {
      // 读相册失败（机型差异、系统限制）时，页面留空但右上角降级入口还在，
      // 用户仍然能用系统文件选择器选图。
      if (mounted) setState(() => _initializing = false);
    }
  }

  void _onScroll() {
    if (_loadingMore || !_hasMore) return;
    if (_scroll.position.extentAfter < 500) _loadMore();
  }

  Future<void> _loadMore() async {
    final album = _current;
    if (album == null) return;
    setState(() => _loadingMore = true);
    try {
      final next = await AlbumMedia.assets(album, _page + 1);
      if (!mounted) return;
      setState(() {
        _page += 1;
        _assets.addAll(next);
        _hasMore = next.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _switchAlbum() async {
    if (_albums.isEmpty) return;
    final picked = await showAlbumSheet(
      context,
      albums: _albums,
      currentId: _current?.id ?? '',
    );
    if (picked == null || picked.id == _current?.id) return;

    setState(() {
      _current = picked;
      _assets = <AssetEntity>[];
      _page = 0;
      _hasMore = true;
      _initializing = true;
    });
    try {
      final first = await AlbumMedia.assets(picked, 0);
      if (!mounted) return;
      setState(() {
        _assets = first;
        _hasMore = first.length >= _pageSize;
        _initializing = false;
      });
    } catch (_) {
      if (mounted) setState(() => _initializing = false);
    }
  }

  /// 选中一个。
  ///
  /// 单选：图片读原图字节后返回（头像要拿 bytes 去裁剪），
  /// 视频直接返回 [AssetEntity]；两者都是点一下就走。
  /// 多选：只记下这张，一个字节都不读。
  Future<void> _pick(AssetEntity asset) async {
    if (widget.multi) {
      _toggle(asset);
      return;
    }
    if (_busy) return;

    // 视频不读字节：上层只要 uri，读字节等于把 200MB 拉进内存。
    if (widget.video) {
      Navigator.of(context).pop(asset);
      return;
    }

    setState(() => _busy = true);
    try {
      final image = await AlbumMedia.fromAsset(asset);
      if (!mounted) return;
      if (image != null) Navigator.of(context).pop(image);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 多选模式下点一下 = 加入或移出。再点一次取消，是最不容易误操作的做法。
  void _toggle(AssetEntity asset) {
    HapticFeedback.selectionClick();
    if (_selected.containsKey(asset.id)) {
      setState(() => _selected.remove(asset.id));
      return;
    }
    if (_selected.length >= widget.maxCount) {
      _toast('最多还能选 ${widget.maxCount} 张');
      return;
    }
    setState(() => _selected[asset.id] = asset);
  }

  void _done() {
    if (_selected.isEmpty) return;
    Navigator.of(context).pop(
      _selected.values.map(ImageSource.ofAsset).toList(growable: false),
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  /// 长按全屏预览。用 1200 的缩略图而不是原图，避免为了看一眼
  /// 把一张 20MB 的照片整个解码进内存。
  ///
  /// 视频不做这层预览：真要预览得挂一个播放器，而用户在这个页面上
  /// 只是挑一段片子 —— 长按直接选中，比多一层黑屏弹窗快。
  Future<void> _preview(AssetEntity asset) async {
    if (widget.video) {
      await _pick(asset);
      return;
    }
    final bytes = await asset.thumbnailDataWithSize(
      const ThumbnailSize(1200, 1200),
    );
    if (bytes == null || !mounted) return;
    final use = await showDialog<bool>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          children: [
            Center(child: Image.memory(bytes, fit: BoxFit.contain)),
            Positioned(
              left: 12,
              top: 12,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 24,
              child: Center(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(
                    widget.multi && _selected.containsKey(asset.id)
                        ? '取消选择'
                        : '使用这张',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (use == true && mounted) await _pick(asset);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                _buildTopBar(),
                if (widget.access == AlbumAccess.partial) _buildPartialBanner(),
                Expanded(child: _buildGrid()),
              ],
            ),
            if (_busy)
              Container(
                color: Colors.black.withValues(alpha: 0.28),
                child: const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _buildDoneBar(),
    );
  }

  /// 多选模式才有的底栏。
  ///
  /// 「完成」必须有明确数字：用户点了一路，最后要能确认自己选了 7 张还是 8 张，
  /// 发出去以后才发现少一张，只能删帖重发。
  Widget? _buildDoneBar() {
    if (!widget.multi) return null;
    final n = _selected.length;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.divider, width: 0.8)),
        ),
        child: Row(
          children: [
            Text(
              n == 0 ? '选几张图片' : '已选 $n / ${widget.maxCount}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const Spacer(),
            GestureDetector(
              onTap: n == 0 ? null : _done,
              child: Container(
                height: 38,
                constraints: const BoxConstraints(minWidth: 98),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: n == 0 ? const Color(0xFFF0F0F2) : null,
                  gradient: n == 0 ? null : AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  n == 0 ? '完成' : '完成 ($n)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: n == 0 ? AppColors.textTertiary : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final name = _current == null
        ? '最近'
        : (_current!.isAll ? '最近' : _current!.name);
    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                child: Text(
                  '取消',
                  style: TextStyle(fontSize: 15, color: AppColors.textPrimary),
                ),
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: _switchAlbum,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 170),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F6),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    const Icon(
                      Icons.keyboard_arrow_down,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  Widget _buildPartialBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F0FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              // 文案跟着类型走：读视频时说「照片」会让人以为授权范围不对。
              widget.video
                  ? '只显示了你允许访问的视频'
                  : '只显示了你允许访问的照片',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          GestureDetector(
            onTap: _managePartial,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '管理',
                style: TextStyle(fontSize: 11.5, color: AppColors.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 「管理」不能是死按钮。
  ///
  /// `presentLimited()` 在 Android 13 及以下是空实现，14+ 权限已给过时
  /// 也可能直接返回、什么都不弹。所以回来必须重读权限：变 full 就重载列表，
  /// 仍 partial 就明确跳系统设置（这条路 100% 有反应）。
  Future<void> _managePartial() async {
    await AlbumMedia.managePartial(kind: widget.kind);
    final access = await AlbumMedia.currentAccess(kind: widget.kind);
    if (access == AlbumAccess.full) {
      await _init();
      return;
    }
    await AlbumMedia.openSettings();
  }

  Widget _buildGrid() {
    if (_initializing) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    if (_assets.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.video ? '这个相册里没有视频' : '这个相册里没有图片',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              // 2026-11-18：不再给「用系统文件选择器」的出口。
              // 这里空通常是因为权限被设成「仅部分照片」，
              // 指路到设置比换一条不弹权限的选择器更符合产品要求。
              '换个相册，或去系统设置里放开权限',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textTertiary,
              ),
            ),
          ],
        ),
      );
    }
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(3, 0, 3, 12),
      itemCount: _assets.length + (_hasMore ? 1 : 0),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
      ),
      itemBuilder: (context, index) {
        if (index >= _assets.length) {
          return const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        final asset = _assets[index];
        final tile = AssetTile(
          asset: asset,
          // 视频要角标：四列网格里「一张图」和「一段视频」长得一样。
          durationMs: widget.video ? asset.duration * 1000 : 0,
          onTap: () => _pick(asset),
          onLongPress: () => _preview(asset),
        );
        if (!widget.multi) return tile;

        // 角标写「第几张选中的」，不是简单的对勾：用户按顺序选完之后
        // 要能对着缩略图核对自己排的顺序，一个勾给不了这个信息。
        final order = _selectedOrder(asset.id);
        return Stack(
          fit: StackFit.expand,
          children: [
            tile,
            if (order > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: AppColors.primary, width: 2),
                      color: AppColors.primary.withValues(alpha: 0.12),
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 4,
              top: 4,
              child: IgnorePointer(
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: order > 0 ? AppColors.primary : Colors.black26,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.4),
                  ),
                  child: Text(
                    order > 0 ? '$order' : '',
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 这张图是第几个被选中的（1 起），没选返回 0。
  int _selectedOrder(String id) {
    if (_selected.isEmpty) return 0;
    var i = 1;
    for (final k in _selected.keys) {
      if (k == id) return i;
      i++;
    }
    return 0;
  }
}
