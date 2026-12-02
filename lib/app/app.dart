import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/app_update.dart';
import '../core/avatar_cache.dart';
import '../core/notice.dart';
import '../core/offline_prompt.dart';
import '../core/profile_cover_cache.dart';
import '../features/auth/auth_store.dart';
import '../features/legal/legal_gate.dart';
import '../features/legal/legal_store.dart';
import '../features/shell/main_shell.dart';
import '../widgets/notice_dialog.dart';
import '../widgets/update_dialog.dart';
import 'app_signals.dart';
import 'boot_splash.dart';
import 'theme.dart';

/// 应用根组件。
///
/// 三件事：装主题、设中文环境、挂外壳；外加启动 3 秒后的一次
/// 「公告 + 更新检查」。两条请求**并行发出、弹窗串行**：先弹公告，
/// 用户关掉后再弹更新。冷启动和回到前台（60 秒节流）走的是同一套。
/// 路由保持极简：本期只有外壳与登录页（登录页是 push 进来的），
/// 其余页面一律走占位提示，不进路由表。
class WoaiKanApp extends StatefulWidget {
  const WoaiKanApp({super.key});

  @override
  State<WoaiKanApp> createState() => _WoaiKanAppState();
}

class _WoaiKanAppState extends State<WoaiKanApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  Timer? _timer;

  /// 上一次静默检查的时间，用于「回到前台」这条路径的节流。
  DateTime? _lastCheck;

  /// 公告正在弹。冷启动和回前台可能同时触发，加个闸避免弹两张。
  bool _noticeShowing = false;

  /// 回前台复检的最小间隔。
  ///
  /// 用户要的是「每次打开 App 都查一遍」。冷启动已经查了，缺的是
  /// 从后台切回来这一下 —— 但切出去回个微信就查一次太浪费，
  /// 60 秒足够覆盖「真的走了又回来」，也不会把开关当刷新用。
  static const Duration _foregroundThrottle = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    appForeground.addListener(_onForeground);
    // 首启闸门：用户同意之前，一条网络请求都不发（合规硬要求）。
    // 已同意走的是原来的口径 —— 首帧画完再等 1 秒，2026-11-18 从「固定 3 秒」
    // 改成这样，两个理由：
    //   1. 用户要求「不超过 1 秒」，那就不能再固定等 3 秒；
    //   2. 从首帧之后开始计时，才不会出现「App 刚出来就被全屏遮罩盖住」。
    // 登录态在 main() 里 runApp 之前就恢复了，所以 1 秒时 isLoggedIn 已经准确。
    legalAccepted.addListener(_onLegalAccepted);
    if (LegalStore.accepted) _scheduleChecks();
  }

  @override
  void dispose() {
    _timer?.cancel();
    appForeground.removeListener(_onForeground);
    legalAccepted.removeListener(_onLegalAccepted);
    super.dispose();
  }

  /// 首帧之后 1 秒起一轮检查。冷启动与「刚同意协议」共用这一条路径。
  ///
  /// 2026-11-23：加开屏之后，计时起点从「首帧」改成「**开屏结束**」。
  /// 用户要求开屏那 2 秒内任何弹窗都不许出现，所以先等 [bootSplashDone]，
  /// 再起 1 秒 —— 不会出现「开屏还没走，公告已经盖在上面」。
  void _scheduleChecks() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _waitSplash();
      if (!mounted) return;
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 1), _startupChecks);
    });
  }

  /// 等开屏结束。已经结束（或测试里关掉开屏）就立刻返回。
  Future<void> _waitSplash() {
    if (bootSplashDone.value) return Future<void>.value();
    final done = Completer<void>();
    void listener() {
      if (!bootSplashDone.value) return;
      bootSplashDone.removeListener(listener);
      if (!done.isCompleted) done.complete();
    }

    bootSplashDone.addListener(listener);
    return done.future;
  }

  /// 用户点了「同意并继续」。
  ///
  /// 两件事：补上被推迟的启动检查、补预热头像与背景图。
  /// 未同意时这两件都被跳过（见 `legalAccepted` 的注释）。
  void _onLegalAccepted() {
    if (!legalAccepted.value) return;
    _scheduleChecks();
    _warmProfileMedia();
  }

  /// 补一次头像 / 背景图预热。
  ///
  /// 正常冷启动时 `main()` 已经做过；这里只覆盖「已登录的老用户升级到
  /// 带闸门的版本」这一种：启动时未同意 → 没预热 → 同意后立刻补上。
  void _warmProfileMedia() {
    final user = AuthStore.instance.user;
    if (user == null) return;
    unawaited(AvatarCache.instance.warm(user.avatarUrl));
    if (user.coverUrl.isNotEmpty) {
      unawaited(ProfileCoverCache.instance.sync(user.coverUrl));
    }
  }

  /// 回到前台时补一次检查，按 [_foregroundThrottle] 节流。
  ///
  /// **公告也在这里补查**（2026-11-18 修）：之前只有更新走这条路，公告只在
  /// 冷启动那一次查。冷启动第 3 秒网络没就绪、或请求超时，公告就被永久错过，
  /// 只能等下一次冷启动 —— 表现就是「后台设了公告，打开 App 什么都不弹」。
  void _onForeground() {
    if (!appForeground.value) return;
    // 登录 / 第三方授权进行中：**不查也不弹**。
    // QQ 授权要跳到 QQ 客户端，回来这一下必然触发 resumed；如果这里补查
    // 并弹公告，弹窗会压住登录页，用户以为登录没成功。见 app_signals.dart。
    if (isAuthInProgress) return;
    final last = _lastCheck;
    if (last != null && DateTime.now().difference(last) < _foregroundThrottle) {
      return;
    }
    unawaited(_startupChecks());
  }

  /// 启动自动检查：每次冷启动都查，但**同一个版本号只弹一次**。
  ///
  /// 之前有 24 小时节流，用户装完当天检查过就再也收不到提示，
  /// 反馈「打开 App 默认检测」没生效。现在改成按版本号去重：
  /// 后台一发新版，下次打开必然弹；同一版不会每次打开都烦人。
  ///
  /// **没有任何前置条件**（2026-11-18 定）：原来卡在「已同意隐私政策」这个键上，
  /// 而那个键默认 false、只有设置页的开关能改，等于把公告和更新一起掐死了 ——
  /// 用户看到的就是「后台设了公告，打开 App 什么都不弹」。
  /// 现在口径是「能登录就说明同意过；未登录也默认接受弹窗」，两端都不再判断。
  ///
  /// **网络并行、弹窗串行**（2026-11-18 改）：公告和更新两条请求同时发出，
  /// 但弹窗仍然一前一后 —— 先公告，用户关掉后再弹更新。
  /// 改之前是「先 await 公告、再查更新」，公告请求卡满超时时更新提示
  /// 要等更久才出现，用户早退出了，两个都看不到。
  Future<void> _startupChecks() async {
    // 授权中直接跳过，而且**不更新 _lastCheck** —— 这样授权结束后的下一次
    // 回前台仍会补上这一轮，不会因为「刚记过账」被 60 秒节流吞掉。
    if (isAuthInProgress) return;
    // 开屏还没结束：这 2 秒内不查也不弹（用户 2026-11-23 定）。
    // 不记 _lastCheck，所以开屏结束后那一轮仍会照常跑。
    if (!bootSplashDone.value) return;
    _lastCheck = DateTime.now();

    // 三条并行：探活、公告、更新。探活最快失败就能立刻出结论，
    // 不必让用户先等公告和更新各超时一次（它们离线时注定返回 null）。
    final offlineTask = OfflinePrompt.unreachable();
    final noticeTask = _fetchNotice();
    final updateTask = _prepareUpdate();

    if (await offlineTask) {
      final ctx = _navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        await OfflinePrompt.showIfNeeded(ctx, confirmed: true);
      }
      // 连不上就只弹这一张卡。公告与更新这一轮注定拿不到，
      // 等它们只会让用户多盯几秒空白；下一轮检查会自然补上。
      return;
    }

    // 先等公告并把框弹完，再轮到更新 —— 两个框叠在一起比晚几秒更糟。
    await _showNotice(await noticeTask);
    await _showUpdate(await updateTask);
  }

  /// 只拉数据，不碰界面。异常一律吞掉返回 null。
  Future<AppNotice?> _fetchNotice() async {
    try {
      return await NoticeCenter.fetchNext(
        loggedIn: AuthStore.instance.isLoggedIn,
      );
    } catch (_) {
      // 公告是锦上添花，任何异常都不该冒到启动流程里
      return null;
    }
  }

  /// 拉公告并弹出来。没有就是没有，一声不响。
  Future<void> _showNotice(AppNotice? notice) async {
    if (notice == null || _noticeShowing) return;
    // 网络回来时可能已经在授权了（请求途中用户点了 QQ 登录），
    // 这里再挡一次，别让一个已经拿到手的公告压上去。
    if (isAuthInProgress) return;
    final ctx = _navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    _noticeShowing = true;
    try {
      await showNoticeDialog(ctx, notice);
    } catch (_) {
      // 同上：弹不出来就算了，下次再说
    } finally {
      _noticeShowing = false;
    }
  }

  /// 查版本并做完所有记账，返回「这一版该不该弹」。不碰界面。
  ///
  /// 拆出来是为了让网络请求能和公告并行跑，同时保证弹窗顺序不变。
  Future<UpdateInfo?> _prepareUpdate() async {
    try {
      final info = await AppUpdate.checkLatest();
      if (info == null) {
        // 还没发过版 / 只是查不到：等同于「已是最新」。
        await AppUpdate.clearPending();
        return null;
      }
      await AppUpdate.markChecked();
      if (!AppUpdate.hasUpdate(info)) {
        // 已经装上最新版了，把「稍后」留下的标记清掉。
        await AppUpdate.clearPending();
        return null;
      }
      // 查到新版本就落标记：即使这一版已经自动提示过、或者用户点了稍后，
      // 「关于」页的检查更新行也会一直显示「有新版本」，直到真的装上。
      await AppUpdate.markPending(info.versionName);
      // 这一版已经自动提示过了，不再打扰（手动检查不受此限制）。
      if (await AppUpdate.hasShownFor(info.versionName)) return null;

      // 先记账再返回：markShown 是 await，放在取 context 之前才不会让
      // lint 认为 context 跨了异步间隔。记账先做也不会漏 —— 弹窗失败最多下次再提示。
      await AppUpdate.markShown(info.versionName);
      return info;
    } catch (_) {
      // 静默失败：手动检查（关于页）才会把错误提示给用户
      return null;
    }
  }

  Future<void> _showUpdate(UpdateInfo? info) async {
    if (info == null) return;
    // 与公告同理：授权期间不弹，否则会盖住登录页。
    if (isAuthInProgress) return;
    final ctx = _navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    try {
      await showUpdateDialog(ctx, info, forced: AppUpdate.isForced(info));
    } catch (_) {
      // 同上：弹不出来就算了
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '我爱看',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: buildTheme(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // 视频页靠它知道「有别的页面盖到我上面了」，见 app_signals.dart。
      navigatorObservers: [appRouteObserver],
      // 前台状态只有一个事实来源：整个 App 套一层生命周期观察者，
      // 而不是让每个要暂停播放的页面各写一遍。
      // 首启闸门在 builder 里 —— 它在 Navigator **外面**，这是唯一能保证
      // 「返回键退不掉、deep link 绕不过」的位置；未同意时 child 不进树，
      // 首页的 initState 压根不会执行。
      //
      // 开屏（2026-11-23）挂在闸门**外面**：首启时它必须先出现，
      // 放在里层会被协议卡直接盖掉、根本不显示。
      builder: (context, child) => AppLifecycleWatcher(
        child: BootSplash(
          child: PrivacyGate(child: child ?? const SizedBox.shrink()),
        ),
      ),
      home: const MainShell(),
    );
  }
}
