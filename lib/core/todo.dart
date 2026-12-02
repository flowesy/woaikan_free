import 'package:flutter/material.dart';

/// 占位提示的统一出口。
///
/// 本期只做骨架，除「Tab 切换 / 登录注册退出 / 未登录引导 / 下拉刷新回弹」
/// 之外的功能全部走这里。三条硬规则：
///  1. 只能有一个函数，禁止各页自己写 SnackBar 文案；
///  2. 禁止用弹窗——浏览页反复弹窗要用户点「确定」，会打断体验；
///  3. 禁止让占位元素显示 loading 或骨架屏，用户会以为在加载。
void showTodo(BuildContext context, String feature) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('$feature功能待开发'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
}

/// 统一的无内容占位块（空态、错误态）。
class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: const Color(0xFFD5D5D5)),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Color(0xFF6B6B6B),
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: Color(0xFF9B9B9B)),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}
