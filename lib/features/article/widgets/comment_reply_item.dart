import 'package:flutter/material.dart';

import '../../../core/comment_time.dart';
import '../../../widgets/mention_text.dart';
import '../../profile/profile_detail_page.dart';
import '../comment_api.dart';
import 'comment_theme.dart';

/// 楼层里的一条回复。
///
/// 与一级评论的区别就三点：**没有头像**、整体左缩进、正文小一号。
/// 微信/抖音都这么排——回复再带头像，一屏就只能放三四条，而且缩进会越来越深。
class CommentReplyTile extends StatelessWidget {
  const CommentReplyTile({
    super.key,
    required this.item,
    required this.theme,
    this.onReply,
    this.onLongPress,
  });

  final CommentItem item;
  final CommentTheme theme;
  final VoidCallback? onReply;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    // 左侧竖线：告诉眼睛「这些是同一层的」，比缩进更明确。
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onLongPress,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: theme.divider, width: 2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 楼层回复没有头像（加了会破坏缩进与一屏条数），所以昵称是唯一点击入口。
            GestureDetector(
              onTap: item.authorId <= 0
                  ? null
                  : () => Navigator.of(context)
                      .push(ProfileDetailPage.route(item.authorId)),
              behavior: HitTestBehavior.opaque,
              child: Text(
                item.nickname.isEmpty ? '用户已注销' : item.nickname,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                  color: theme.nickname,
                ),
              ),
            ),
            const SizedBox(height: 3),
            MentionText(
              item.content,
              mentions: item.mentions,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.45,
                color: theme.content,
              ),
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Text(
                  commentTime(item.createdAt),
                  style: TextStyle(fontSize: 11.5, color: theme.meta),
                ),
                if (onReply != null) ...[
                  const SizedBox(width: 16),
                  GestureDetector(
                    onTap: onReply,
                    behavior: HitTestBehavior.opaque,
                    child: Text(
                      '回复',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: theme.meta,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
