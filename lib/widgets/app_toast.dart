import 'package:flutter/material.dart';

import '../app/theme.dart';

/// 全 App 的浅色提示条。
///
/// 为什么不用裸 `SnackBar`：主题里把它设成了近黑底 + 白字，
/// 登录成功、资料保存这些「轻提示」弹出来像一块黑砖，用户说不好看。
///
/// 但**不改全局主题** —— 全项目十几处都在用 SnackBar，改主题会一次性
/// 把所有错误提示也变成浅色，得不偿失。这里只提供一个可选组件，
/// 哪些页面要换成浅色卡片由调用方自己决定。
///
/// 实现仍然是 SnackBar（保留「进队列、自动消失、划走关闭」这些成熟行为），
/// 只是把背景设成透明、内容换成一张白卡片。
enum AppToastTone {
  success,
  info,
  error,
}

class AppToast {
  AppToast._();

  static void show(
    BuildContext context,
    String message, {
    AppToastTone tone = AppToastTone.info,
    Duration duration = const Duration(seconds: 2),
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          behavior: SnackBarBehavior.floating,
          // SnackBarTheme 里那个 insetPadding 是给黑条用的，这里自己给边距。
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 22),
          duration: duration,
          content: _ToastCard(message: message, tone: tone),
        ),
      );
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({required this.message, required this.tone});

  final String message;
  final AppToastTone tone;

  @override
  Widget build(BuildContext context) {
    final style = switch (tone) {
      AppToastTone.success => (icon: Icons.check_circle_rounded, color: AppColors.success),
      AppToastTone.error => (icon: Icons.error_outline_rounded, color: AppColors.danger),
      AppToastTone.info => (icon: Icons.info_outline_rounded, color: AppColors.primary),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 18, color: style.color),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
