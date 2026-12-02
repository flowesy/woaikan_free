import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../comment_api.dart';
import 'comment_input_bar.dart';
import 'comment_item.dart';
import 'comment_theme.dart';

/// 视频页的评论浮层：默认 62%，可上滑拖到 95%，下拉收起。
///
/// **2026-11-23 起与图文 `CommentSection` 完全独立**：只共用数据层
/// （`CommentApi` / `sendComment`）与单条渲染（`CommentItemTile`），
/// 容器、标题行、空态、翻页重试各写一份。
///
/// 三个刻意的取舍：
///   1. 用 `DraggableScrollableSheet` 而不是自己算高度——拖拽展开是内建的，
///      手写高度切换会出现「拖到一半跳一下」。
///   2. **删掉了 `_kbOpen` 开关**。之前点发送时把高度从 60% 直接跳到 85%，
///      而键盘本身也在动，两段运动叠加就是卡顿感的来源。现在高度只由
///      拖拽与键盘各自的动画驱动，两者同时在动但都走同一个曲线。
///   3. 加载中给三行灰条占位，**不能返回空盒子**——那是一片空白，
///      用户会以为评论丢了（这就是 2026-11-23 反馈的「点开一片空白」）。
class CommentPanel extends StatefulWidget {
  const CommentPanel({
    super.key,
    required this.articleId,
    this.currentUserId = 0,
    this.controller,
  });

  final int articleId;
  final int currentUserId;

  /// 由 `DraggableScrollableSheet` 注入，列表必须挂它才能拖拽展开。
  final ScrollController? controller;

  /// 打开浮层。返回后调用方负责恢复播放。
  static Future<void> show(
    BuildContext context, {
    required int articleId,
    int currentUserId = 0,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => _SheetHost(
        articleId: articleId,
        currentUserId: currentUserId,
      ),
    );
  }

  @override
  State<CommentPanel> createState() => _CommentPanelState();
}

/// 承载 `DraggableScrollableSheet` 并处理键盘留白。
///
/// 这一层单独存在是因为 `MediaQuery.viewInsets` 必须在 sheet 内部读：
/// 放进 `CommentPanel` 会拿到外层路由的值，键盘弹起时不会更新。
class _SheetHost extends StatefulWidget {
  const _SheetHost({required this.articleId, required this.currentUserId});

  final int articleId;
  final int currentUserId;

  @override
  State<_SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<_SheetHost> {
  final DraggableScrollableController _sheet = DraggableScrollableController();
  bool _expandedForKeyboard = false;

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  /// 键盘弹起时同步把面板撑到 95%。
  ///
  /// 不这样做的话，`Padding(bottom: viewInsets)` 会让可分配高度变小，
  /// 62% 只剩下两三百像素，输入框挤在一条缝里。
  /// `animateTo` 与键盘同一时长（240ms），视觉上是一次动作而不是两段。
  void _syncWithKeyboard(double kb) {
    if (!_sheet.isAttached) return;
    if (kb > 0 && !_expandedForKeyboard) {
      _expandedForKeyboard = true;
      _sheet.animateTo(
        0.95,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    } else if (kb == 0 && _expandedForKeyboard) {
      _expandedForKeyboard = false;
      _sheet.animateTo(
        0.62,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = MediaQuery.viewInsetsOf(context).bottom;

    // 键盘变化时下一帧再动 sheet，避免在 build 期间改动画。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncWithKeyboard(kb);
    });

    return Padding(
      padding: EdgeInsets.only(bottom: kb),
      child: DraggableScrollableSheet(
        controller: _sheet,
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.42,
        maxChildSize: 0.95,
        snap: true,
        snapSizes: const [0.62, 0.95],
        builder: (context, scrollController) => CommentPanel(
          articleId: widget.articleId,
          currentUserId: widget.currentUserId,
          controller: scrollController,
        ),
      ),
    );
  }
}

class _CommentPanelState extends State<CommentPanel> {
  final List<CommentItem> _items = [];
  final Map<int, int> _replyTokens = {};

  String _cursor = '';
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String _error = '';
  String _moreError = '';

  CommentItem? _replyTarget;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final c = widget.controller;
    if (c == null || !c.hasClients) return;
    if (c.position.pixels >= c.position.maxScrollExtent - 260) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final page = await CommentApi.list(widget.articleId);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _total = page.total;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '评论加载失败，点下面重试';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _loading) return;
    setState(() {
      _loadingMore = true;
      _moreError = '';
    });
    try {
      final page = await CommentApi.list(widget.articleId, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreError = e.message;
      });
    }
  }

  void _needLogin() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('登录后才能评论'),
        duration: Duration(milliseconds: 1600),
      ),
    );
  }

  void _onReply(CommentItem target) {
    if (widget.currentUserId <= 0) {
      _needLogin();
      return;
    }
    setState(() => _replyTarget = target);
  }

  Future<bool> _send(String text) async {
    if (widget.currentUserId <= 0) {
      _needLogin();
      return false;
    }
    final target = _replyTarget;
    try {
      final c = await sendComment(
        articleId: widget.articleId,
        text: text,
        target: target,
      );
      if (!mounted) return false;
      setState(() {
        if (target == null) {
          _items.insert(0, c);
          _total += 1;
        } else {
          final rootId = target.parentId > 0 ? target.parentId : target.id;
          final i = _items.indexWhere((e) => e.id == rootId);
          if (i >= 0) {
            _items[i] = _items[i].copyWith(
              replyCount: _items[i].replyCount + 1,
            );
          }
          _replyTokens[rootId] = (_replyTokens[rootId] ?? 0) + 1;
          _total += 1;
        }
        _replyTarget = null;
      });
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return false;
    }
  }

  Future<void> _delete(CommentItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        content: const Text('删除这条评论？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(color: Color(0xFF8A8A8A))),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除', style: TextStyle(color: Color(0xFFF6425A))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await CommentApi.remove(item.id);
      if (!mounted) return;
      setState(() {
        final i = _items.indexWhere((e) => e.id == item.id);
        if (i >= 0) {
          _total -= 1 + _items[i].replyCount;
          _items.removeAt(i);
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 8),
          _grabber(),
          _titleRow(),
          Expanded(child: _list()),
          SafeArea(
            top: false,
            child: CommentInputBar(
              theme: CommentTheme.light,
              replyTarget: _replyTarget,
              onCancelReply: () => setState(() => _replyTarget = null),
              canComment: widget.currentUserId > 0,
              onBlockedTap: _needLogin,
              onSend: _send,
            ),
          ),
        ],
      ),
    );
  }

  Widget _grabber() {
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: const Color(0xFFE2E2E6),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  /// 标题行：「共 N 条评论」+ 关闭。不做「大家都在搜」（2026-11-23 砍掉）。
  Widget _titleRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _total > 0 ? '共 $_total 条评论' : '评论',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: CommentTheme.light.title,
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded, size: 20),
            color: const Color(0xFF8A8A8A),
            splashRadius: 18,
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  Widget _list() {
    final t = CommentTheme.light;

    // 加载中：三行灰条占位，不是空盒子（那就是「一片空白」的成因）。
    if (_loading) {
      return ListView(
        controller: widget.controller,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        children: const [
          _CommentSkeleton(),
          _CommentSkeleton(),
          _CommentSkeleton(),
        ],
      );
    }

    if (_error.isNotEmpty) {
      return ListView(
        controller: widget.controller,
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 12),
        children: [
          Text(
            _error,
            style: TextStyle(fontSize: 13, color: t.meta),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton(onPressed: _load, child: const Text('重试')),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        controller: widget.controller,
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 12),
        children: [
          Icon(Icons.chat_bubble_outline_rounded, size: 34, color: t.meta),
          const SizedBox(height: 10),
          Text(
            '还没有评论，来说点什么吧',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: t.empty),
          ),
        ],
      );
    }

    return ListView.builder(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      itemCount: _items.length + 1,
      itemBuilder: (context, i) {
        if (i < _items.length) {
          final c = _items[i];
          return CommentItemTile(
            item: c,
            theme: t,
            currentUserId: widget.currentUserId,
            reloadToken: _replyTokens[c.id] ?? 0,
            onReply: _onReply,
            onDelete: _delete,
          );
        }
        if (_moreError.isNotEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: GestureDetector(
                onTap: _loadMore,
                behavior: HitTestBehavior.opaque,
                child: const Text('加载失败，点此重试'),
              ),
            ),
          );
        }
        if (!_hasMore) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Text(
                '没有更多评论了',
                style: TextStyle(fontSize: 12, color: t.meta),
              ),
            ),
          );
        }
        return const SizedBox(height: 12);
      },
    );
  }
}

/// 评论占位：头像圆 + 两行灰条。纯静态，不做动画（动画反而更显慢）。
class _CommentSkeleton extends StatelessWidget {
  const _CommentSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: const BoxDecoration(
              color: Color(0xFFF1F1F4),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 72,
                  height: 10,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F1F4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 10,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6F6F8),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
