import 'package:flutter/foundation.dart';

/// 当前底部 Tab 下标。
///
/// 0 首页 / 1 广场 / 2 消息 / 3 我的
///
/// 为什么要全局暴露一个下标：四个 Tab 在 `IndexedStack` 里常驻，
/// 切 Tab 不销毁页面、也不触发任何生命周期回调。广场里的视频如果不看这个值，
/// 用户切到「我的」以后它还在后台播 —— 这就是「视频播放后去别的页面不自动暂停」
/// 那个问题的根。
///
/// 由 MainShell 写、由需要知道「我是不是当前 Tab」的页面读，别的地方不要写。
final ValueNotifier<int> currentTabIndex = ValueNotifier<int>(0);

/// 广场 Tab 的固定下标。写死是为了让读的地方不必再猜。
const int kSquareTabIndex = 1;

/// 广场里的「视频」子页是否在前台。
///
/// 2026-11-23 底栏改悬浮胶囊后多出来的需求：视频子页整页是黑的，
/// 白色胶囊浮在上面对比过强。底栏读这个值切深色版。
/// 由 `square_page` 写，别的地方只读。
final ValueNotifier<bool> squareVideoActive = ValueNotifier<bool>(false);
