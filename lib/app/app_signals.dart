import 'package:flutter/material.dart';

/// App 是否在前台。
///
/// 视频必须跟着它暂停：锁屏、切到微信、回到桌面，视频还在后台出声，
/// 是用户投诉最多的一类「这 App 有毛病」。
final ValueNotifier<bool> appForeground = ValueNotifier<bool>(true);

/// 登录 / 第三方授权进行中的计数。
///
/// 大于 0 时**全局弹窗一律不弹**（公告、更新）。原因：QQ 授权要跳到 QQ
/// 客户端，App 进后台；授权完成回到前台会收到 resumed，启动检查看到
/// 「距上次检查已超 60 秒」就补查并弹公告 —— 弹窗压在这张登录页上，
/// 用户看到的是「点了登录，什么也没发生」。
///
/// 用计数而不是 bool：并发或嵌套时不会因为一次 finally 把别人的标志抹掉。
final ValueNotifier<int> authInProgress = ValueNotifier<int>(0);

/// 当前是否有登录 / 授权在跑。启动检查用它做闸门。
bool get isAuthInProgress => authInProgress.value > 0;

/// 用户是否已同意当前版本的《服务协议》与《隐私政策》。
///
/// 首启闸门（`features/legal/legal_gate.dart`）在用户点「同意并继续」时置 true，
/// 下面两条链路监听它：
///   1. `app.dart` 的启动检查（探活 / 公告 / 更新）—— 未同意前一条都不许发
///   2. `app.dart` 的头像与背景图预热
///
/// 这是**合规硬要求**（见 `docs/06-合规与安全/02-隐私政策.md` 1.1 第 3 条）：
/// 弹框做了但请求照发，等于没做。冷启动抓包时，同意前不应出现任何请求。
final ValueNotifier<bool> legalAccepted = ValueNotifier<bool>(false);

/// 开屏（boot_splash.dart）是否已经结束。
///
/// 用户 2026-11-23 定：开屏固定停留 2 秒，**这 2 秒内任何弹窗都不许出现**
/// （公告、更新、离线提示），只有进了 App 才按老规矩来。
/// 启动检查等它变 true 之后再起 1 秒计时。
final ValueNotifier<bool> bootSplashDone = ValueNotifier<bool>(false);

/// 聊天本地缓存被清空的次数。
///
/// 存储空间页清完聊天记录后 +1，消息页监听它重新从服务器拉一遍。
/// 用计数器而不是 bool：清两次也要各触发一次，bool 第二次就没变化了。
final ValueNotifier<int> chatCacheCleared = ValueNotifier<int>(0);

/// 私信未读发生变化（读了一条 / 清空了缓存）时 +1。
/// 底栏红点监听它刷新——用计数器不用 bool，连着变两次也要各触发一次。
final ValueNotifier<int> chatUnreadTick = ValueNotifier<int>(0);

/// 「该重新同步私信数据了」的信号，+1 触发一次。
///
/// 三个来源：**App 回前台**、**切到消息 tab**、**WS 重连成功**。
///
/// 为什么必须有它：消息页挂在 IndexedStack 里常驻，切 tab 不会重建，
/// 也没有任何生命周期回调可用；WS 断线期间漏掉的消息更没有别的办法补回来
/// （重连只是把管道接上，不会自动补数据）。2026-11-21 之前这三条路一条都没接，
/// 表现就是「不主动刷新，必须退出再进才有新消息」。
final ValueNotifier<int> chatResyncTick = ValueNotifier<int>(0);

/// 互动提醒未读发生变化（进了某个格子、整格标记已读）时 +1。
///
/// 底栏小红点 = 私信未读 + 提醒未读之和，两个来源各有一个计数器，
/// `MainShell` 同时监听 [chatUnreadTick] 与它。
final ValueNotifier<int> notifyUnreadTick = ValueNotifier<int>(0);

/// 全局路由观察者。
///
/// 视频页要在「被别的页面盖住」的那一刻停掉播放 —— 比如从广场点进一条
/// 视频详情、或者弹出一个全屏页。`ModalRoute.of(context)!.isCurrent`
/// 只能读到某一帧的值，不会在路由变化时通知；RouteAware 才会。
final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// 挂在 `MaterialApp.builder` 上，把系统生命周期变化写进 [appForeground]。
///
/// 为什么不放在各个页面里各写一个 WidgetsBindingObserver：
/// 那样每个页面都要自己维护一份状态，最后一定会出现「首页以为在前台、
/// 广场以为在后台」的分裂。前台只有一个事实，就只存一份。
class AppLifecycleWatcher extends StatefulWidget {
  const AppLifecycleWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<AppLifecycleWatcher> createState() => _AppLifecycleWatcherState();
}

class _AppLifecycleWatcherState extends State<AppLifecycleWatcher>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 冷启动时先按「前台」算：此时还没收到任何生命周期回调，
    // 若默认 false，首屏的视频会一直不播，直到用户按一次主页再回来。
    appForeground.value = true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // inactive 也算「不在前台」：Android 上下拉通知栏、来电浮层都会进 inactive，
    // 这时候视频继续播是突兀的。resumed 才是真的回来了。
    appForeground.value = state == AppLifecycleState.resumed;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
