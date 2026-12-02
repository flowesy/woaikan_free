import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../features/auth/login_page.dart';

/// 未登录整页引导。
///
/// 「消息」「我的」这类**整页都需要账号**的页面用它，而不是逐条拦截。
/// 三个刻意的决定：
///  1. 没有取消按钮——整页都要登录，给了取消等于给了死路；
///  2. 底部导航仍然可用，用户不会被锁死在这一页；
///  3. 不用弹窗。弹窗在每次进入 Tab 时都会弹，打断感极强。
class LoginGuide extends StatelessWidget {
  const LoginGuide({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 34, color: AppColors.primary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: 180,
              height: 44,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(AppSizes.chipRadius),
                ),
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).push(LoginPage.route());
                  },
                  child: const Text(
                    '登录 / 注册',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
