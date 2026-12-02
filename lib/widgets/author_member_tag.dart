import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// 作者名右侧的会员码胶囊：`会员码 10105`。
///
/// 只给**详情**用：图文详情页（白底）与视频播放页（黑底蒙层）。
/// 瀑布流卡片不放——那里宽度只够昵称，多一块编号会把标题挤掉。
///
/// 靓号（`is_vanity=1`）整颗变金：会员码本身就是身份标识，
/// 不再额外挂「靓号」两个字。
class AuthorMemberTag extends StatelessWidget {
  const AuthorMemberTag({
    super.key,
    required this.label,
    required this.isVanity,
    this.dark = false,
  });

  /// 已拼好的文案，例如 `会员码 10105`。
  final String label;

  /// 该账号是靓号：金底深字。
  final bool isVanity;

  /// 是否压在深色背景上（视频页蒙层）。深色底用白色半透明胶囊，
  /// 浅色底用中性灰胶囊，两边都不抢昵称的注意力。
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (isVanity) {
      bg = AppColors.gold;
      fg = AppColors.goldInk;
    } else if (dark) {
      bg = Colors.white.withValues(alpha: 0.14);
      fg = Colors.white.withValues(alpha: 0.8);
    } else {
      bg = const Color(0xFFF2F2F2);
      fg = AppColors.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.25,
          fontWeight: isVanity ? FontWeight.w600 : FontWeight.w400,
          color: fg,
        ),
      ),
    );
  }
}
