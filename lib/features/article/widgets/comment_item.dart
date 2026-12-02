import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/comment_time.dart';
import '../../../widgets/avatar_image.dart';
import '../../../widgets/mention_text.dart';
import '../../profile/profile_detail_page.dart';
import '../comment_api.dart';
import 'comment_reply_item.dart';
import 'comment_theme.dart';

/// 一条一级评论（含它下面的楼层回复）。
///
/// 版式对齐抖音（`D:\TIM\ALiYuanPan\评论区开发.jpg`）：
///
/// ```
/// ○  昵称
///    正文正文正文……
///    2小时前   回复
///    — 展开 3 条回复 ⌄
/// ```
///
/// 昵称在正文**上方**、且与正文左对齐（不是与头像对齐）。这个顺序和微博相反，
/// 但抖音就是这么排的，用户一眼就能分清「谁说的」和「说的什么」。
///
/// 楼层回复默认全收起：只显示一行「展开 N 条回复」。展开后不会自动收回——
/// 用户点了展开就是想看，再自动折叠回去属于跟用户对着干。
class CommentItemTile extends StatefulWidget {
  const CommentItemTile({
    super.key,
    required this.item,
    required this.theme,
    this.currentUserId = 0,
    this.reloadToken = 0,
    this.onReply,
    this.onDelete,
  });

  final CommentItem item;
  final CommentTheme theme;

  /// 用来判断「这条是不是我发的」，成立才允许长按删除。
  final int currentUserId;

  /// 外层每加一条回复就 +1，本组件据此重拉一次楼层。
  ///
  /// 为什么不用「插进去一条」：回复可能来自任意层，插错位置比重拉更难查；
  /// 而一层的回复通常就几条，重拉一次很便宜。
  final int reloadToken;

  /// 点「回复」时回调，参数是这条评论（一级或楼层）。
  final void Function(CommentItem target)? onReply;

  /// 长按删除自己的评论。
  final void Function(CommentItem item)? onDelete;

  @override
  State<CommentItemTile> createState() => _CommentItemTileState();
}

class _CommentItemTileState extends State<CommentItemTile> {
  List<CommentItem> _replies = const [];
  bool _expanded = false;
  bool _loading = false;
  bool _loadedOnce = false;

  Future<void> _toggle() async {
    if (_expanded) {
      // 收起是纯本地操作，不再请求。
      setState(() => _expanded = false);
      return;
    }
    setState(() => _expanded = true);
    if (_loadedOnce) return;
    await _fetch();
  }

  @override
  void didUpdateWidget(covariant CommentItemTile old) {
    super.didUpdateWidget(old);
    // 外层刚发了一条回复：强制重拉，保证展开后看到的就是最新的。
    if (widget.reloadToken != old.reloadToken) {
      _loadedOnce = false;
      _expanded = true;
      _fetch();
    }
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final page = await CommentApi.replies(widget.item.id);
      if (!mounted) return;
      setState(() {
        _replies = page.items;
        _loadedOnce = true;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _expanded = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  /// 本页新增一条回复时由外层调用，避免重新拉整个列表。
  void appendReply(CommentItem reply) {
    if (!mounted) return;
    setState(() {
      _expanded = true;
      _loadedOnce = true;
      _replies = [..._replies, reply];
    });
  }

  /// 点别人的头像/昵称进主页。自己点自己也不拦——进自己的主页是正常动作。
  void _openUser(BuildContext context, int uid) {
    if (uid <= 0) return;
    Navigator.of(context).push(ProfileDetailPage.route(uid));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final item = widget.item;
    final mine = widget.currentUserId > 0 && widget.currentUserId == item.authorId;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: mine ? () => widget.onDelete?.call(item) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 头像可点进主页（用户 2026-11-23 提）。已注销的人 authorId=0，点了不跳。
            GestureDetector(
              onTap: () => _openUser(context, item.authorId),
              behavior: HitTestBehavior.opaque,
              child: AvatarImage(
                url: item.avatarUrl,
                size: 36,
                name: item.nickname,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => _openUser(context, item.authorId),
                    behavior: HitTestBehavior.opaque,
                    child: Text(
                      item.nickname.isEmpty ? '用户已注销' : item.nickname,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        color: t.nickname,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  // 正文里的 `@[uid]` 画成蓝色昵称并可点；
                  // 「回复 @昵称：」是普通文字，不受影响。
                  MentionText(
                    item.content,
                    mentions: item.mentions,
                    style: TextStyle(
                      fontSize: 15.5,
                      height: 1.42,
                      color: t.content,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Text(
                        commentTime(item.createdAt),
                        style: TextStyle(fontSize: 12, color: t.meta),
                      ),
                      const SizedBox(width: 18),
                      GestureDetector(
                        onTap: widget.onReply == null
                            ? null
                            : () => widget.onReply!(item),
                        behavior: HitTestBehavior.opaque,
                        child: Text(
                          '回复',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: t.meta,
                          ),
                        ),
                      ),
                    ],
                  ),
                  // 折叠区高度用 AnimatedSize 过渡，代替 setState 硬切。
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: (item.replyCount > 0 || _expanded)
                        ? _replyBlock(t)
                        : const SizedBox(width: double.infinity),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _replyBlock(CommentTheme t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        GestureDetector(
          onTap: _toggle,
          behavior: HitTestBehavior.opaque,
          child: Container(
            color: Colors.transparent,
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                // 抖音那根短横线：告诉眼睛「下面是一层折叠内容」。
                Container(width: 14, height: 1, color: t.meta),
                const SizedBox(width: 6),
                Text(
                  _expanded ? '收起回复' : '展开 ${widget.item.replyCount} 条回复',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: t.meta,
                  ),
                ),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: t.meta,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_loading)
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 1.8, color: t.meta),
            ),
          ),
        if (_expanded && !_loading)
          for (final r in _replies)
            CommentReplyTile(
              item: r,
              theme: t,
              onReply: widget.onReply == null
                  ? null
                  : () => widget.onReply!(r),
              onLongPress:
                  (widget.currentUserId > 0 && widget.currentUserId == r.authorId)
                      ? () => widget.onDelete?.call(r)
                      : null,
            ),
      ],
    );
  }
}
