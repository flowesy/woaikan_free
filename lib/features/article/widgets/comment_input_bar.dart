import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../widgets/mention_editing_controller.dart';
import '../../../widgets/user_picker_sheet.dart';
import '../comment_api.dart';
import 'comment_theme.dart';

/// 底部评论输入条。
///
/// 形态对齐抖音（参考图）：一条胶囊，占位文案「爱评论的人，运气不会差」，
/// 右侧「@」与「表情」两个图标。图片图标**故意不放**——
/// 图片评论这一期不做，放一个点了没反应的图标比缺功能更糟。
///
/// 回复态：胶囊上方多一条灰底条「回复 @昵称 ✕」，取消即回到发一级评论。
class CommentInputBar extends StatefulWidget {
  const CommentInputBar({
    super.key,
    required this.theme,
    required this.onSend,
    this.replyTarget,
    this.onCancelReply,
    this.canComment = true,
    this.onBlockedTap,
    this.favoriteAction,
    this.showCommentAction = false,
  });

  final CommentTheme theme;

  /// 返回 true 表示发送成功，输入框自行清空。
  final Future<bool> Function(String text) onSend;

  /// 正在回复哪一条（一级评论或楼层）。为空表示发一级评论。
  final CommentItem? replyTarget;
  final VoidCallback? onCancelReply;

  /// 未登录时为 false：点击不弹键盘，改走 [onBlockedTap]。
  final bool canComment;
  final VoidCallback? onBlockedTap;

  /// 输入条右侧的收藏按钮（图文详情专用）。
  ///
  /// 由调用方构造、调用方管状态：收藏逻辑属于内容域，不该塞进一个
  /// 「评论输入框」里。为 null 时布局与原来一字不差——视频页的评论浮层
  /// 也复用这个组件，不能替它长出一颗星。
  final Widget? favoriteAction;

  /// 是否在右侧画一颗评论图标。
  ///
  /// 图文详情要它，是因为底部变成「输入条 + 藏 + 评」之后，只有一颗星
  /// 会显得像是漏了一个按钮。点它与点输入条效果相同（都聚焦输入框）——
  /// 这不是冗余到该删，而是让这一条读起来是「评论 + 收藏」而不是「一颗孤星」。
  final bool showCommentAction;

  @override
  State<CommentInputBar> createState() => _CommentInputBarState();
}

class _CommentInputBarState extends State<CommentInputBar> {
  static const int _maxRunes = 500;

  /// 用带 @ 能力的控制器：底层存 `@[uid]`，屏幕画成 `@昵称`，
  /// 按一次退格整段删掉（用户 2026-11-23 定）。
  final _controller = MentionEditingController();
  final _focus = FocusNode();
  bool _sending = false;
  bool _emojiOpen = false;

  @override
  void initState() {
    super.initState();
    // 聚焦时胶囊底色深一点点，给一个「正在输入」的弱提示。
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 楼层回复时服务端会拼「回复 @昵称：」，前缀也占 500 字额度，
  /// 所以回复态下用户能打的上限要扣掉它，否则会「没到 500 却被拒」。
  int get _prefixRunes {
    final name = widget.replyTarget?.nickname ?? '';
    if (widget.replyTarget == null || name.isEmpty) return 0;
    return '回复 @$name：'.runes.length;
  }

  int get _limit => _maxRunes - _prefixRunes;

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    if (text.runes.length > _limit) {
      // ⚠️ 计数按显示长度、校验按真实字符，差的就是 @ 标记。
      // 1.4.3 的文案还是老的，等下次打包改成「@ 会额外占用几个字符」。
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('最多 $_limit 字')),
      );
      return;
    }
    setState(() => _sending = true);
    final ok = await widget.onSend(text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _controller.clear();
      _focus.unfocus();
      setState(() => _emojiOpen = false);
    }
  }

  /// 选一个关注的人插进正文。
  ///
  /// 选完把焦点还给输入框：不给的话用户还得再点一下才能接着打，
  /// 中间那一下会让人以为刚才的点击没生效。
  Future<void> _pickMention() async {
    if (!widget.canComment) {
      widget.onBlockedTap?.call();
      return;
    }
    setState(() => _emojiOpen = false);
    _focus.unfocus();
    final u = await UserPickerSheet.show(context);
    if (u == null || !mounted) return;
    _controller.insertMention(u.id, u.nickname);
    setState(() {});
    _focus.requestFocus();
  }

  void _toggleEmoji() {
    if (!widget.canComment) {
      widget.onBlockedTap?.call();
      return;
    }
    if (_emojiOpen) {
      setState(() => _emojiOpen = false);
      _focus.unfocus();
    } else {
      _focus.unfocus();
      setState(() => _emojiOpen = true);
    }
  }

  void _insertEmoji(String e) {
    final sel = _controller.selection;
    final text = _controller.text;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    final next = text.replaceRange(start, end, e);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + e.length),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    // 计数按**显示长度**算：`@[12]` 在屏幕上只占 `@小明` 三个字。
    // 发送时仍按真实字符拦（服务端就是这么算的），两步不能混。
    final len = _controller.displayLength;

    return Container(
      decoration: BoxDecoration(
        color: t.background,
        // 0.5px 发丝线：让输入条是「浮在内容上面的一条」，而不是内容穿过去。
        // 不加这条线，白条和白色正文之间没有界线，看起来像图片被裁了一块。
        border: Border(
          top: BorderSide(color: t.divider, width: 0.5),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 回复态条：高度 0↔28 平滑过渡，不做硬切。
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: widget.replyTarget != null
                ? _replyStrip(t)
                : const SizedBox(width: double.infinity),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: _pill(t, len)),
                // 发送按钮：无内容时宽度收成 0，有内容才「长出来」。
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: _canSend
                      ? Padding(
                          padding: const EdgeInsets.only(left: 8, bottom: 1),
                          child: _sendButton(),
                        )
                      : const SizedBox.shrink(),
                ),
                if (widget.favoriteAction != null) ...[
                  const SizedBox(width: 6),
                  widget.favoriteAction!,
                ],
                if (widget.showCommentAction) ...[
                  const SizedBox(width: 4),
                  _commentAction(t),
                ],
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _emojiOpen
                ? _emojiPanel(t)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  bool get _canSend => widget.canComment && _controller.text.trim().isNotEmpty;

  Widget _pill(CommentTheme t, int len) {
    final showCount = len > _limit - 100;
    return GestureDetector(
      onTap: () {
        if (!widget.canComment) {
          widget.onBlockedTap?.call();
          return;
        }
        setState(() => _emojiOpen = false);
        _focus.requestFocus();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          // 聚焦时略深一点，弱提示「正在输入」，不做描边（描边太重）。
          color: _focus.hasFocus
              ? Color.alphaBlend(const Color(0x0A000000), t.inputBg)
              : t.inputBg,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Expanded(
              child: widget.canComment
                  ? TextField(
                      controller: _controller,
                      focusNode: _focus,
                      maxLines: 4,
                      minLines: 1,
                      style: TextStyle(fontSize: 14, color: t.inputText),
                      cursorColor: AppColors.primary,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '爱评论的人，运气不会差',
                        hintStyle: TextStyle(fontSize: 14, color: t.inputHint),
                      ),
                      onChanged: (_) => setState(() {}),
                      onTap: () => setState(() => _emojiOpen = false),
                    )
                  : Text(
                      '爱评论的人，运气不会差',
                      style: TextStyle(fontSize: 14, color: t.inputHint),
                    ),
            ),
            if (showCount)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  '$len/$_limit',
                  style: TextStyle(
                    fontSize: 11,
                    color: len > _limit ? AppColors.danger : t.meta,
                  ),
                ),
              ),
            const SizedBox(width: 10),
            // 真 @ 的唯一入口：只列我关注的人（用户 2026-11-23 定）。
            // 点「回复」自动带的「回复 @昵称：」不算 @，那是普通文字。
            GestureDetector(
              onTap: () => _pickMention(),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  '@',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: t.inputHint,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _toggleEmoji,
              behavior: HitTestBehavior.opaque,
              child: Icon(
                _emojiOpen
                    ? Icons.keyboard_alt_outlined
                    : Icons.sentiment_satisfied_alt_outlined,
                size: 21,
                color: t.inputHint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 右侧那颗评论图标。点击与点输入条**完全同效**：聚焦输入框。
  ///
  /// 不做「滚到评论区」——图文详情的评论区就在正文下面，用户已经在往那滑了，
  /// 再给一个跳转反而会在两种行为之间制造疑问。
  Widget _commentAction(CommentTheme t) {
    return GestureDetector(
      onTap: () {
        if (!widget.canComment) {
          widget.onBlockedTap?.call();
          return;
        }
        setState(() => _emojiOpen = false);
        _focus.requestFocus();
      },
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Icon(
          Icons.mode_comment_outlined,
          size: 24,
          color: t.inputHint,
        ),
      ),
    );
  }

  Widget _sendButton() {
    return GestureDetector(
      onTap: _sending ? null : _send,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        height: 34,
        constraints: const BoxConstraints(minWidth: 58),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: _sending ? AppColors.primary.withValues(alpha: 0.55) : AppColors.primary,
          borderRadius: BorderRadius.circular(17),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: _sending
              ? const SizedBox(
                  key: ValueKey('loading'),
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  '发送',
                  key: ValueKey('text'),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _replyStrip(CommentTheme t) {
    final name = widget.replyTarget?.nickname ?? '';
    return Container(
      color: const Color(0xFFF7F7F8),
      padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '回复 @${name.isEmpty ? '用户已注销' : name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: t.nickname),
            ),
          ),
          GestureDetector(
            onTap: widget.onCancelReply,
            behavior: HitTestBehavior.opaque,
            child: Icon(Icons.close_rounded, size: 16, color: t.meta),
          ),
        ],
      ),
    );
  }

  /// 一层系统 emoji，够用且零成本。不做第三方表情包（要下载、要审核）。
  static const List<String> _emojis = [
    '😀', '😄', '😁', '😆', '😅', '🤣', '😂', '🙂',
    '😉', '😊', '😍', '🥰', '😘', '😜', '🤪', '🤗',
    '🤔', '🤨', '😐', '😴', '😪', '😮', '😲', '🥺',
    '😢', '😭', '😤', '😡', '🥳', '😎', '🤓', '🫠',
    '👍', '👎', '👏', '🙏', '🤝', '💪', '✌️', '🤙',
    '❤️', '💔', '🔥', '✨', '🎉', '🌹', '🍺', '☕',
    '🐶', '🐱', '🌙', '☀️', '🌈', '⭐', '💯', '❓',
  ];

  Widget _emojiPanel(CommentTheme t) {
    return Container(
      height: 216,
      width: double.infinity,
      decoration: BoxDecoration(
        color: t.background,
        border: Border(top: BorderSide(color: t.divider, width: 0.6)),
      ),
      child: GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
        ),
        itemCount: _emojis.length,
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _insertEmoji(_emojis[i]),
          behavior: HitTestBehavior.opaque,
          child: Center(
            child: Text(_emojis[i], style: const TextStyle(fontSize: 24)),
          ),
        ),
      ),
    );
  }
}
