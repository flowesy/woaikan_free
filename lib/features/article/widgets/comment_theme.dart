import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// 评论区配色。
///
/// 2026-11-22：图文详情页与视频页**都用浅色**（用户定：视频评论区也改白底），
/// 所以现在只有 `light()` 在用。
///
/// 为什么仍然留这个文件和 `dark()`：两处的承载方式不同——图文是页面下半部分，
/// 视频是 60% 浮层。以后想给视频那块单独调（比如夜间模式、或者回到黑底），
/// 只改一处即可，不用回头把每个组件里的颜色常量再抠一遍。
@immutable
class CommentTheme {
  const CommentTheme({
    required this.background,
    required this.title,
    required this.nickname,
    required this.content,
    required this.meta,
    required this.divider,
    required this.inputBg,
    required this.inputText,
    required this.inputHint,
    required this.empty,
  });

  /// 面板 / 区域底色。
  final Color background;

  /// 「评论 354」标题色。
  final Color title;

  final Color nickname;
  final Color content;

  /// 时间、「回复」、展开行的颜色。
  final Color meta;

  final Color divider;

  /// 输入胶囊底色。
  final Color inputBg;
  final Color inputText;
  final Color inputHint;

  /// 空态文案色。
  final Color empty;

  static const CommentTheme light = CommentTheme(
    background: Colors.white,
    title: AppColors.textPrimary,
    nickname: AppColors.textSecondary,
    content: AppColors.textPrimary,
    meta: AppColors.textTertiary,
    divider: AppColors.divider,
    inputBg: Color(0xFFF2F2F4),
    inputText: AppColors.textPrimary,
    inputHint: AppColors.textTertiary,
    empty: AppColors.textTertiary,
  );

  /// 深色版：暂未启用，留给视频页将来单独变黑。
  static const CommentTheme dark = CommentTheme(
    background: Color(0xFF141414),
    title: Colors.white,
    nickname: Colors.white60,
    content: Colors.white,
    meta: Colors.white38,
    divider: Color(0xFF262626),
    inputBg: Color(0xFF232323),
    inputText: Colors.white,
    inputHint: Colors.white38,
    empty: Colors.white38,
  );
}
