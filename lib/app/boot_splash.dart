import 'dart:async';

import 'package:flutter/material.dart';

import 'app_signals.dart';

/// 冷启动开屏：图标 + slogan，固定停留 2 秒后淡出。
///
/// 用户 2026-11-23 定：
///   · 只在**冷启动**出现。热启动 / 从后台切回来不显示 —— 这一点是天然的：
///     开屏是 root widget 的一部分，进程没死就不会重建。
///   · 定位 = 图标 120dp，**图标中心在屏高 37%**，slogan 在其下 14dp。
///   · 停留 **2000ms**，不是「至少」，不看网络脸色，到点就走。
///   · 这 2 秒内**任何弹窗都不许出现**（公告 / 更新 / 离线提示），
///     由 [bootSplashDone] 通知 `app.dart` 把启动检查往后推。
///   · 退场：200ms 淡出，不位移、不加转场。
///
/// 与 `PrivacyGate` 的关系：开屏必须挂在它**外面**。闸门的铁律是
/// 「未同意时 child 不进树」，若开屏在里层，首启时它根本不会被创建。
class BootSplash extends StatefulWidget {
  const BootSplash({super.key, required this.child});

  final Widget child;

  /// 测试开关：golden / widget 测试里置 false 直接放行。
  /// 没有它，所有基准图都会停在开屏上（与 `PrivacyGate.enabled` 同一套做法）。
  static bool enabled = true;

  @override
  State<BootSplash> createState() => _BootSplashState();
}

class _BootSplashState extends State<BootSplash> {
  /// 停留时长。用户明确要 2 秒，写死，不做自适应。
  static const Duration _hold = Duration(milliseconds: 2000);

  /// 淡出时长。与停留分开，避免「2 秒」被理解成含淡出。
  static const Duration _fade = Duration(milliseconds: 200);

  /// 到点了，开始淡出。
  bool _done = false;

  /// 淡出结束，整块移除。
  bool _gone = false;

  Timer? _holdTimer;
  Timer? _fadeTimer;

  @override
  void initState() {
    super.initState();
    if (!BootSplash.enabled) {
      _done = true;
      _gone = true;
      bootSplashDone.value = true;
      return;
    }
    // 关掉时同步置位，async 里的等待者下一帧就能继续。
    _holdTimer = Timer(_hold, () {
      if (!mounted) return;
      setState(() => _done = true);
      // 先放行（此时首页已在开屏底下构建完成，弹窗落上去不会盖在开屏上），
      // 再等淡出结束把整块移除。
      bootSplashDone.value = true;
      _fadeTimer = Timer(_fade, () {
        if (mounted) setState(() => _gone = true);
      });
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _fadeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return widget.child;

    return Stack(
      children: [
        widget.child,
        // 停留期间挡住底下的一切点击；淡出期间放行，避免多一层拦截。
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _done,
            child: AbsorbPointer(
              absorbing: !_done,
              child: AnimatedOpacity(
                opacity: _done ? 0 : 1,
                duration: _fade,
                curve: Curves.easeOut,
                child: const _SplashBody(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 开屏的静态外观。抽出来是为了单独可测，也免得 build 里堆样式。
class _SplashBody extends StatelessWidget {
  const _SplashBody();

  /// 图标边长。用户定 120dp。
  ///
  /// 不用 88dp：这张图标里「我爱看」三个字占了大半面积，缩到 88 就糊成一团。
  static const double _iconSize = 120;

  /// 图标中心所在的屏高比例。用户定 37%（照小红书的位置）。
  static const double _centerRatio = 0.37;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // 图标左上角 = 中心点 - 半个边长，这样 37% 指的是中心，不是上沿。
    final top = size.height * _centerRatio - _iconSize / 2;

    return ColoredBox(
      // 与原生 launch_background 同色，Flutter 首帧接上时看不出换层。
      color: const Color(0xFFFAFAFA),
      child: Stack(
        children: [
          Positioned(
            top: top < 0 ? 0 : top,
            left: 0,
            right: 0,
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Image.asset(
                    'assets/branding/app_icon.png',
                    width: _iconSize,
                    height: _iconSize,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '看见你想看的',
                  style: TextStyle(
                    fontSize: 15,
                    letterSpacing: 3,
                    color: Color(0xFF9A9AA0),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
