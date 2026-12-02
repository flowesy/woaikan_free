import 'dart:async';

import 'package:flutter/material.dart';

import '../core/avatar_cache.dart';

/// 全 App 唯一的「自己头像」组件。
///
/// 被「我的」页、「设置」页和「编辑资料」页使用，按板块归属规则放 widgets/。
/// 优先级：缓存字节 → 昵称首字。**没有 Image.network** ——
/// 裸网络图每次进页面都会重新访问链接，这正是要解决的问题。
///
/// 组件自己不做任何联网决策：warm() 在 URL 没变时同步短路（零请求），
/// 只有服务端链接真的变了才会去取新图。
///
/// **2026-11-16 改成 Stack 三层**：
///
/// 1. 底层画圆和底色（不透明）；
/// 2. 中层 `ClipOval(Image.memory)` 铺满整个圆；
/// 3. 顶层单独画边框。
///
/// 之前是一个 Container 同时做背景、裁切和边框，`border` 画在 decoration 上
/// 属于 child 的下层，会被 `Image.memory` 盖掉；配上调用方传的半透明白底，
/// 头像四周就露出浅色的一圈 —— 用户反馈的「有空白的位置」就是它。
/// 分层之后图片真正铺满，边框也不会再被吞。
class UserAvatar extends StatefulWidget {
  const UserAvatar({
    super.key,
    required this.size,
    required this.url,
    required this.fallbackText,
    this.backgroundColor,
    this.gradient,
    this.border,
    this.textColor = Colors.white,
    this.fontSize,
  });

  final double size;
  final String url;
  final String fallbackText;
  final Color? backgroundColor;
  final Gradient? gradient;
  final BoxBorder? border;
  final Color textColor;
  final double? fontSize;

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  @override
  void initState() {
    super.initState();
    _ensure();
  }

  @override
  void didUpdateWidget(covariant UserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _ensure();
  }

  void _ensure() {
    // 不 await：首帧不等网络。URL 没变时 warm 立即返回，不发请求。
    unawaited(AvatarCache.instance.warm(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AvatarCache.instance,
      builder: (context, _) {
        final bytes = AvatarCache.instance.bytes;
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1) 底色：只在没有头像图时露出（昵称首字垫在下面）。
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.backgroundColor ?? const Color(0xFFEDE9F9),
                  gradient: widget.gradient,
                ),
                alignment: Alignment.center,
                child: bytes == null
                    ? Text(
                        widget.fallbackText,
                        style: TextStyle(
                          color: widget.textColor,
                          fontSize: widget.fontSize ?? widget.size * 0.38,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : null,
              ),

              // 2) 头像图：铺满整个圆，不留边。
              if (bytes != null)
                ClipOval(
                  child: Image.memory(
                    bytes,
                    width: widget.size,
                    height: widget.size,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),

              // 3) 边框单独画在最上层，不会被图片盖住。
              if (widget.border != null)
                IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: widget.border,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
