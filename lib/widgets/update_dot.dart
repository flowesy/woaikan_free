import 'package:flutter/material.dart';

import '../app/theme.dart';

/// 8dp 实心小红点：表示「有新版本」。
///
/// 2026-11-18 二次评审要求「设置 → 关于我爱看 → 检查更新」这条链上
/// 每一级都点一滴红，外加底栏「我的」。四处共用一个组件，是为了
/// 大小、颜色、圆度完全一致 —— 各写一份迟早出现 7dp 和 8dp 混着来，
/// 用户看不出差在哪，只觉得「有点不齐」。
class UpdateDot extends StatelessWidget {
  const UpdateDot({super.key, this.size = 8, this.ring = false});

  final double size;

  /// 压在深色图标/渐变上时给一圈白边，避免红点和背景糊在一起。
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: AppColors.danger,
        shape: BoxShape.circle,
      ),
    );
    if (!ring) return dot;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        shape: BoxShape.circle,
      ),
      child: dot,
    );
  }
}
