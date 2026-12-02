import 'package:flutter/material.dart';

import '../app/theme.dart';

/// 底部面板的统一外壳。
///
/// 相册切换、发布入口、以后的各种"选一个"都走这里：
/// 圆角、拖拽条、标题字重、内边距只写一次，不然每个面板都会差几个像素。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  required Widget child,
  bool isScrollControlled = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: isScrollControlled,
    builder: (_) => AppSheet(title: title, child: child),
  );
}

class AppSheet extends StatelessWidget {
  const AppSheet({super.key, this.title, required this.child});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSizes.sheetRadius),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            // 拖拽条：告诉用户这是可以往下划走的面板，不是新页面。
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title!,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              )
            else
              const SizedBox(height: 10),
            child,
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
