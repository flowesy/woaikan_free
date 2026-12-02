/// 全 App 的弹窗外观。
///
/// 为什么不用 `AlertDialog`：Material 默认把按钮塞进右下角的 `actions`，
/// 两个以上就开始挤，而且「退出登录」和「注销账号」长得一模一样。
/// 这里把它换成「图标徽章 + 标题 + 正文 + 竖排按钮」，让危险程度先于文字被看见。
///
/// 三条约定：
///  1. 一个弹窗只有一个主操作（通栏填充按钮），次要动作是文字链，不并排
///  2. 竖排按钮：取消在上、主操作在下。危险按钮离拇指远，误触成本更低
///  3. 内容超长时只滚正文，按钮永远固定在底部可见
library;

import 'package:flutter/material.dart';

import '../app/theme.dart';

/// 弹窗语义。决定图标底色、主按钮颜色和是否显示警示条。
enum DialogTone {
  /// 紫：正常流程（退出登录、保留照片）。
  normal,

  /// 琥珀：可逆但要谨慎（解绑邮箱 / QQ，之后还能再绑）。
  warning,

  /// 红：不可撤销（注销账号）。
  danger,
}

class _ToneStyle {
  const _ToneStyle({
    required this.badgeBg,
    required this.badgeFg,
    required this.button,
    required this.noteBg,
    required this.noteFg,
  });

  final Color badgeBg;
  final Color badgeFg;
  final Color button;
  final Color noteBg;
  final Color noteFg;

  static _ToneStyle of(DialogTone tone) {
    switch (tone) {
      case DialogTone.normal:
        return const _ToneStyle(
          badgeBg: Color(0xFFF3EEFE),
          badgeFg: AppColors.primary,
          button: AppColors.primary,
          noteBg: Color(0xFFF7F4FE),
          noteFg: AppColors.primaryDark,
        );
      case DialogTone.warning:
        return const _ToneStyle(
          badgeBg: Color(0xFFFFF6E8),
          badgeFg: AppColors.warning,
          button: AppColors.warning,
          noteBg: Color(0xFFFFF9EC),
          noteFg: Color(0xFFB8730A),
        );
      case DialogTone.danger:
        return const _ToneStyle(
          badgeBg: Color(0xFFFFF1F2),
          badgeFg: AppColors.danger,
          button: AppColors.danger,
          noteBg: Color(0xFFFFF5F6),
          noteFg: Color(0xFFD93B52),
        );
    }
  }
}

/// 弹窗白卡外壳：圆角、阴影、最大宽度、内容可滚。
///
/// `maxWidth: 340` 是必须的：平板和折叠屏上不加约束，弹窗会被拉成一张大饼；
/// 真机 375dp 宽时 340 刚好留出两侧呼吸位。
class AppDialogShell extends StatelessWidget {
  const AppDialogShell({
    super.key,
    required this.child,
    this.maxWidth = 340,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppSizes.dialogRadius),
          boxShadow: AppShadows.dialog,
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// 通栏按钮。主操作用填充，次要操作用浅灰底。
class AppDialogButton extends StatelessWidget {
  const AppDialogButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color,
    this.textColor,
    this.gradient,
    this.bold = false,
  });

  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final Color? textColor;

  /// 品牌渐变底色。传了它就不再用 [color]。
  /// 用于「立即更新」这类希望更醒目的主操作。
  final Gradient? gradient;

  /// 加大字号并加粗，配合 [gradient] 用。
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? const Color(0xFFF2F3F5);
    final fg = textColor ?? const Color(0xFF5B5F6B);
    final disabled = onTap == null;
    final useGradient = gradient != null && !disabled;

    return SizedBox(
      height: AppSizes.buttonHeight,
      width: double.infinity,
      child: Material(
        color: useGradient
            ? Colors.transparent
            : (disabled ? bg.withValues(alpha: 0.55) : bg),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration:
              useGradient ? BoxDecoration(gradient: gradient) : null,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: bold ? 15 : 14,
                  fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
                  color: disabled ? fg.withValues(alpha: 0.5) : fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 通用确认框。返回 true 表示用户点了确认。
///
/// 全 App 的「取消 / 确定」都走这里，不要再各写一遍 `AlertDialog`：
/// 之前 4 个页面各写一份，结果是危险操作和普通操作视觉上没区别。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String? note,
  String confirmText = '确定',
  String cancelText = '取消',
  DialogTone tone = DialogTone.normal,
  IconData icon = Icons.help_outline_rounded,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => AppConfirmDialog(
      title: title,
      message: message,
      note: note,
      confirmText: confirmText,
      cancelText: cancelText,
      tone: tone,
      icon: icon,
    ),
  );
  return result == true;
}

class AppConfirmDialog extends StatelessWidget {
  const AppConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.note,
    this.confirmText = '确定',
    this.cancelText = '取消',
    this.tone = DialogTone.normal,
    this.icon = Icons.help_outline_rounded,
  });

  final String title;
  final String message;
  final String? note;
  final String confirmText;
  final String cancelText;
  final DialogTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final style = _ToneStyle.of(tone);
    return AppDialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: style.badgeBg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 26, color: style.badgeFg),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.75,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (note != null && note!.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: style.noteBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 14,
                            color: style.noteFg,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              note!,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.5,
                                color: style.noteFg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppDialogButton(
                  label: cancelText,
                  onTap: () => Navigator.of(context).pop(false),
                ),
                const SizedBox(height: 9),
                AppDialogButton(
                  label: confirmText,
                  color: style.button,
                  textColor: Colors.white,
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 弹窗里的大选项卡（目前用于更新弹窗的两种安装方式）。
///
/// `primary` 那张用浅紫底 + 紫描边，视觉上明确是「推荐走这条」；
/// 另一张用浅灰底，弱但不至于像禁用。
class AppActionTile extends StatelessWidget {
  const AppActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final bg = primary ? const Color(0xFFFAF7FF) : const Color(0xFFF7F7F8);
    final border = primary ? const Color(0xFFE8DEFC) : AppColors.divider;
    final iconBg = primary ? AppColors.primary : const Color(0xFFE9E9EC);
    final iconFg = primary ? Colors.white : const Color(0xFF5B5F6B);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: iconFg),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
