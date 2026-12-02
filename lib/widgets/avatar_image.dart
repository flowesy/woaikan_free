import 'dart:async';

import 'package:flutter/material.dart';

import '../core/image_disk_cache.dart';
import '../core/image_url.dart';
import 'disk_image.dart';

/// 别人的头像。
///
/// 和「我的」页的 [UserAvatar] 是两套但同一个思路：
///
/// | | 自己的头像 | 别人的头像 |
/// |---|---|---|
/// | 组件 | `widgets/user_avatar.dart` | 这里 |
/// | 缓存 | `files/avatar/`，带 uid，退出登录保留 | `files/img/`，按 URL 存 |
/// | 更新时机 | 改资料 / 重新登录才取新链接 | URL 变了才换，否则一直用缓存 |
///
/// 为什么不干脆合并成一个：自己的头像要在**首帧之前**同步读盘
/// （`main.dart` 里 `loadFromDisk` 之后才 `runApp`），否则进「我的」页会闪一下；
/// 别人的头像没有这个诉求，走通用磁盘缓存 + 异步解码就够了。
/// 硬合并会让启动路径背上一堆与首屏无关的逻辑。
///
/// **2026-11-27 补了两件事**（此前是纯 StatelessWidget）：
///
/// 1. **首次显示时把头像写进磁盘**。之前全项目只预热帖子封面、商品图、聊天图，
///    没有一处预热「别人的头像」——而 `AppImage` 的网络路径只显示、不落盘。
///    后果是邀请页、客服、私信里对方的头像每次进页面都重新下载。
///    这里 warm 一次、按 URL 去重，第二次起零请求。
/// 2. **昵称首字永远画在底下**。以前只有「没头像」时才画首字，
///    加载中是一个空圆，和旁边同样空着的图片占位撞在一起——
///    用户说的「返回后和我的头像混淆」就是这个。现在图片盖在首字上，
///    加载期间看到的是首字，不会出现空白圆。
class AvatarImage extends StatefulWidget {
  const AvatarImage({
    super.key,
    required this.url,
    required this.size,
    this.name = '',
    this.border,
    this.backgroundColor = const Color(0xFFEDE9F9),
    this.gradient,
    this.textColor = const Color(0xFF7A6FA8),
  });

  final String url;
  final double size;

  /// 没有头像时拿昵称首字顶上。
  final String name;

  final BoxBorder? border;
  final Color backgroundColor;

  /// 渐变底。给了它就画在 [backgroundColor] 之上，首字建议配浅色 [textColor]
  /// （黑名单页的品牌渐变 + 白字就是这么用的）。
  final Gradient? gradient;
  final Color textColor;

  @override
  State<AvatarImage> createState() => _AvatarImageState();
}

class _AvatarImageState extends State<AvatarImage> {
  /// 已预热过的地址。同一个头像可能一屏出现十几次（评论区、会话列表），
  /// 不去重就是十几次重复入队。
  static final Set<String> _warmed = <String>{};

  @override
  void initState() {
    super.initState();
    _warm();
  }

  @override
  void didUpdateWidget(AvatarImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _warm();
  }

  void _warm() {
    if (widget.url.isEmpty) return;
    final cached = ImageUrl.avatar(widget.url);
    if (!_warmed.add(cached)) return;
    // fire-and-forget：显示不等它，失败就下次再试。
    unawaited(ImageDiskCache.instance.warm([cached]));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: widget.size,
      height: widget.size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.backgroundColor,
        gradient: widget.gradient,
        border: widget.border,
      ),
      alignment: Alignment.center,
      child: widget.url.isEmpty
          ? _initial()
          : Stack(
              fit: StackFit.expand,
              children: [
                // 底下这层是「加载中 / 失败」都能看到的兜底，
                // 也是这个组件不会再出现空白圆的原因。
                Center(child: _initial()),
                AppImage(
                  url: ImageUrl.avatar(widget.url),
                  width: widget.size,
                  height: widget.size,
                  fit: BoxFit.cover,
                  // 透明占位：让底下的昵称首字透出来。
                  placeholderColor: Colors.transparent,
                  errorIcon: null,
                ),
              ],
            ),
    );
  }

  Widget _initial() {
    if (widget.name.isEmpty) {
      return Icon(
        Icons.person_rounded,
        size: widget.size * 0.55,
        color: widget.textColor,
      );
    }
    return Text(
      String.fromCharCode(widget.name.runes.first),
      style: TextStyle(
        fontSize: widget.size * 0.42,
        fontWeight: FontWeight.w600,
        color: widget.textColor,
      ),
    );
  }
}
