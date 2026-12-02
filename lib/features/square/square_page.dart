import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../article/video_page.dart';
import '../shell/shell_signals.dart';
import 'circle/circle_page.dart';
import '../market/market_page.dart';

/// 广场：商城 / 圈子 / 视频三个子页。
///
/// 顺序是「商城、圈子、视频」，**默认停在圈子**（`initialIndex: 1`）。
/// 圈子放中间不是随手排的：它是三个板块里唯一「需要被逛」的，
/// 中间位置的曝光最好；而视频是打开就想看的，放最右边靠手滑过去。
///
/// **视频这一页是全黑沉浸的**：页面底色直接是视频黑，视频铺满整屏，
/// 三个 Tab 做成浮层压在画面上。切到视频时底色跟着变黑，
/// 切走时变回白 —— 这一层过渡不能省，否则就是一个黑屏闪一下变白。
///
/// 自持 TabController 的原因不变：必须知道「现在停在视频还是别的」，
/// 才能让视频在切走时停下来、也才能让底色跟着切。
class SquarePage extends StatefulWidget {
  const SquarePage({super.key});

  @override
  State<SquarePage> createState() => _SquarePageState();
}

class _SquarePageState extends State<SquarePage>
    with SingleTickerProviderStateMixin {
  /// 三个板块：0 商城 / 1 圈子 / 2 视频。
  static const int _videoIndex = 2;
  static const int _circleIndex = 1;

  late final TabController _tab = TabController(
    length: 3,
    initialIndex: _circleIndex,
    vsync: this,
  );

  /// 滑动进度：0 商城 → 1 圈子 → 2 视频，手势中逐帧连续。
  /// TabController.animation 实测恒非空，类型却标可空，这里收口一次。
  late final Animation<double> _progress = _tab.animation!;

  /// 视频是否处于选中页，**只喂给视频启停**。
  ///
  /// 2026-11-18 修黑底残留：颜色和播放必须拆开——
  /// 颜色要跟手（逐帧插值），播放要防抖（落定才切）。
  /// 两者共用一个被门闸卡住的状态，正是"划回圈子黑底慢半拍"的根因。
  bool _videoActive = false;

  @override
  void initState() {
    super.initState();
    _videoActive = _tab.index == _videoIndex;
    squareVideoActive.value = _videoActive;
    // indexIsChanging 为 true 时是动画刚开始，等落定再切播放状态，
    // 否则两个子页会在滑动过程中各报一次，视频刚停又播。
    // 这里只动播放状态；底色/顶栏走 _tab.animation 逐帧跟手，不再等它。
    _tab.addListener(() {
      if (_tab.indexIsChanging) return;
      final next = _tab.index == _videoIndex;
      if (next == _videoActive) return;
      if (mounted) {
        setState(() => _videoActive = next);
        // 底栏胶囊以此切深色，视频页整屏是黑的，白色胶囊太刺眼。
        squareVideoActive.value = next;
      }
    });
  }

  @override
  void dispose() {
    _tab.dispose();
    squareVideoActive.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;

    return AnimatedBuilder(
      animation: _progress,
      // 三个子页只构建一次。滑动逐帧 rebuild 时不重新实例化视频页，
      // 避免干扰播放器；只有 _videoActive 落定变化时才更新这一块。
      child: TabBarView(
        controller: _tab,
        // 默认在 Android 上是 ClampingScrollPhysics：滑到头立刻停住，
        // 手感是「僵硬滑不动」。换成 PageScrollPhysics 套 Bouncing，
        // 既能翻页吸附，到头还能拉出一点回弹。
        physics: const PageScrollPhysics().applyTo(
          const BouncingScrollPhysics(),
        ),
        children: [
          _ShopTab(topInset: topInset),
          CirclePage(topInset: topInset),
          _VideoTab(active: _videoActive),
        ],
      ),
      builder: (context, pages) {
        // 颜色跟手：进度 1→2（圈子→视频）之间连续插值，划过半程颜色过半。
        // 0→1（商城→圈子）两边都是白底，clamp 到 0 即可。
        final darkness =
            (_progress.value - _circleIndex).clamp(0.0, 1.0).toDouble();
        return Container(
          // 视频页从白改回黑（对齐抖音）：页面底色直接是视频黑，
          // 视频 cover 铺满整屏，加载首帧才不会闪一圈白边。
          color: Color.lerp(Colors.white, AppColors.videoBg, darkness),
          child: Stack(
            fit: StackFit.expand,
            children: [
              pages!,
              // 浮层：白底深字 ↔ 黑底白字，和底色吃同一进度，不再慢半拍。
              _TopBar(tab: _tab, darkness: darkness),
            ],
          ),
        );
      },
    );
  }
}

class _VideoTab extends StatelessWidget {
  const _VideoTab({required this.active});

  /// 当前是否停在视频这一页。切走时 false，视频要停。
  final bool active;

  @override
  Widget build(BuildContext context) {
    // 不切圆角：视频和页面是同一块黑，中间不该有一道弧线。
    return VideoFeedPage(active: active);
  }
}

/// 顶部浮层：只有一行居中的三个 Tab。
///
/// 去掉了左侧「广场」大字。留着它，三个 Tab 只能「靠左偏中」，
/// 永远到不了屏幕正中；而且视频沉浸区会白白少一行。
/// 板块名已经写在 Tab 上，标题是重复信息。
class _TopBar extends StatelessWidget {
  const _TopBar({required this.tab, required this.darkness});

  final TabController tab;

  /// 黑化程度 0→1，跟滑动进度连续插值：0 白底深字，1 黑底白字。
  final double darkness;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      // 吃掉这一条的点击，别让滑动落到下面的内容上。
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Container(
          // 2026-11-22：由 videoBg 改为透明。
          // 这一层是不透明黑时，会把已经铺满整屏的视频顶部切掉一条
          // （高度=状态栏+42+8×2）。改透明后视频直接透上来，tabs 成为纯浮层。
          // 视频未出帧/画面不足整屏时，露出的仍是页面底色（videoBg 黑），所以不会闪白。
          color: Color.lerp(Colors.white, Colors.transparent, darkness),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TabBar(
                controller: tab,
                isScrollable: true,
                // 居中靠这个，不是靠 Center 包一层：
                // isScrollable 时 TabBar 自己按 tabAlignment 排，
                // 外面套 Center 只会让它量到 0 宽再溢出。
                tabAlignment: TabAlignment.center,
                labelColor: Color.lerp(
                  AppColors.textPrimary,
                  Colors.white,
                  darkness,
                ),
                unselectedLabelColor: Color.lerp(
                  AppColors.textSecondary,
                  Colors.white70,
                  darkness,
                ),
                labelStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                unselectedLabelStyle: const TextStyle(fontSize: 15),
                labelPadding: const EdgeInsets.symmetric(horizontal: 14),
                indicatorColor: AppColors.primary,
                indicatorSize: TabBarIndicatorSize.label,
                indicatorWeight: 3,
                indicatorPadding: const EdgeInsets.only(top: 7),
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(height: 42, text: '商城'),
                  Tab(height: 42, text: '圈子'),
                  Tab(height: 42, text: '视频'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopTab extends StatelessWidget {
  const _ShopTab({required this.topInset});

  /// 状态栏高度。TabBarView 是铺满整屏的（视频要沉浸），
  /// 所以商城页得自己把内容推到浮层下面。
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return MarketHomeView(topPadding: topInset + CirclePage.topBarHeight);
  }
}
