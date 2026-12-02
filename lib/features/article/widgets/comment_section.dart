import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/api_client.dart';
import '../comment_api.dart';
import 'comment_item.dart';
import 'comment_theme.dart';

/// 评论区主体：标题「评论 N」+ 一级评论列表 + 加载更多。
///
/// 两种用法：
///
/// | 用法 | `scrollable` | 谁负责滚动 |
/// |---|---|---|
/// | 图文详情页下半部分 | false | 外层页面的 ListView |
/// | 视频 60% 浮层 | true | 自己 |
///
/// 输入条**不在这里**：图文页要把它钉在页面底部（不能跟着滚走），
/// 浮层里也要钉在浮层底部。放进来会变成「滚到一半输入框没了」。
///
/// 通过 GlobalKey 调 [CommentSectionState] 的方法做局部更新，
/// 发完评论不重查整个列表——那会把用户滚动位置也一并冲掉。
class CommentSection extends StatefulWidget {
  const CommentSection({
    super.key,
    required this.articleId,
    required this.theme,
    this.currentUserId = 0,
    this.scrollable = false,
    this.scrollController,
    this.showHeader = true,
    this.hPadding = 16,
    this.onReply,
    this.onDelete,
  });

  final int articleId;
  final CommentTheme theme;

  /// 用来判断哪些评论是自己的（长按可删）。
  final int currentUserId;

  final bool scrollable;
  final ScrollController? scrollController;
  final bool showHeader;

  /// 左右留白。图文页内嵌时外层 ListView 已经有 18，这里传 0；
  /// 视频浮层自己撑满，用默认 16。
  final double hPadding;

  final void Function(CommentItem target)? onReply;
  final void Function(CommentItem item)? onDelete;

  @override
  State<CommentSection> createState() => CommentSectionState();
}

class CommentSectionState extends State<CommentSection> {
  final List<CommentItem> _items = [];
  final Map<int, int> _replyTokens = {};

  /// 每条评论一个 key，用来「发完把自己那条滚到正中」。
  final Map<int, GlobalKey> _itemKeys = {};

  String _cursor = '';
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String _error = '';

  /// 翻页失败时才显示一行可点的重试；正常加载**不显示任何东西**。
  String _moreError = '';

  @override
  void initState() {
    super.initState();
    _load();
    widget.scrollController?.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.scrollController?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final c = widget.scrollController;
    if (c == null || !c.hasClients) return;
    if (c.position.pixels >= c.position.maxScrollExtent - 260) {
      loadMore();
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
    }
  }

  /// 由外层在滚到底部时调用（图文页用自己的 ListView 滚动）。
  Future<void> loadMore() async {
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

  /// 把某条评论滚到屏幕正中。
  ///
  /// 用 `ensureVisible(alignment: 0.5)` 而不是自己算 offset：内容不足一屏时
  /// 它会自动 clamp，正好是「只有一条评论就滑到底」的效果，不用特判。
  Future<void> focusItem(int id) async {
    final ctx = _itemKeys[id]?.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  /// 刚发出去的一级评论插到最前面（列表是最新在前），总数 +1。
  void prepend(CommentItem c) {
    if (!mounted) return;
    setState(() {
      _items.insert(0, c);
      _total += 1;
    });
  }

  /// 楼层里新增了一条回复：楼层评论数 +1，并让那条评论重新拉一次回复。
  void bumpReplies(int rootId) {
    if (!mounted) return;
    final i = _items.indexWhere((e) => e.id == rootId);
    setState(() {
      if (i >= 0) {
        _items[i] = _items[i].copyWith(replyCount: _items[i].replyCount + 1);
      }
      _replyTokens[rootId] = (_replyTokens[rootId] ?? 0) + 1;
      _total += 1;
    });
  }

  void removeLocal(int id) {
    if (!mounted) return;
    setState(() {
      final i = _items.indexWhere((e) => e.id == id);
      if (i >= 0) {
        _total -= 1 + _items[i].replyCount;
        _items.removeAt(i);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.scrollable) {
      return Column(
        children: [
          if (widget.showHeader) _header(),
          Expanded(
            child: ListView(
              controller: widget.scrollController,
              padding: EdgeInsets.fromLTRB(widget.hPadding, 0, widget.hPadding, 16),
              children: _content(),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) _header(),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.hPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _content(),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.hPadding, 14, widget.hPadding, 6),
      child: Row(
        children: [
          Text(
            // 2026-11-23 起文案统一为「共 N 条评论」，与视频浮层一致。
            // 视频浮层已改用自己的实现，这里只服务图文详情页。
            _total > 0 ? '共 $_total 条评论' : '评论',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: widget.theme.title,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content() {
    final t = widget.theme;

    if (_loading) {
      // 不显示骨架也不显示转圈（用户 2026-11-22 定：那个灰块动画丑）。
      // 评论请求与详情请求并行发出，正常情况下这一帧只存在几十毫秒。
      return const [SizedBox(height: 12)];
    }

    if (_error.isNotEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Text(
                _error,
                style: TextStyle(fontSize: 13, color: t.meta),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _load,
                child: const Text(
                  '重试',
                  style: TextStyle(color: AppColors.primary),
                ),
              ),
            ],
          ),
        ),
      ];
    }

    if (_items.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 34,
                color: t.meta,
              ),
              const SizedBox(height: 10),
              Text(
                '还没有评论，来说点什么吧',
                style: TextStyle(fontSize: 13, color: t.empty),
              ),
            ],
          ),
        ),
      ];
    }

    return [
      for (final c in _items)
        CommentItemTile(
          key: _itemKeys.putIfAbsent(c.id, () => GlobalKey()),
          item: c,
          theme: t,
          currentUserId: widget.currentUserId,
          reloadToken: _replyTokens[c.id] ?? 0,
          onReply: widget.onReply,
          onDelete: widget.onDelete,
        ),
      // 翻页**不显示加载态**：阈值 900 让数据在用户滑到之前就绪，
      // 转圈只会让人以为「卡了一下」。只有失败才给一行可点的重试。
      if (_moreError.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Center(
            child: GestureDetector(
              onTap: loadMore,
              behavior: HitTestBehavior.opaque,
              child: Text(
                '加载失败，点此重试',
                style: TextStyle(fontSize: 12.5, color: AppColors.primary),
              ),
            ),
          ),
        )
      else if (!_hasMore && _items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Text(
              '没有更多评论了',
              style: TextStyle(fontSize: 12, color: t.meta),
            ),
          ),
        ),
    ];
  }
}
