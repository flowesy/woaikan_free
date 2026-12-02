import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 全局色板。
///
/// 取值来自 `示例素材UI/APP首页六大件` 的逐像素采样（见
/// docs/04-设计规范/01-视觉基础-色彩.md）。页面里**只允许用这里的 token**，
/// 禁止直接写十六进制——否则改主色时要全项目搜色值。
class AppColors {
  AppColors._();

  /// 主色：紫。用于选中态、主按钮、强调标签。
  /// 不要大面积铺满当背景，紫色铺底会显得廉价。
  static const Color primary = Color(0xFF8A5AF6);
  static const Color primaryDark = Color(0xFF6B3FD4);

  /// 辅色：粉。用于渐变终点、点赞、次要强调。
  static const Color accent = Color(0xFFF67296);

  /// 页面底色与卡片色，两者必须有明度差，否则卡片没有层次。
  static const Color page = Color(0xFFF8F8F8);
  static const Color card = Colors.white;

  /// 视频沉浸页专用底色。不是纯黑，纯黑在 OLED 上边缘会发灰。
  static const Color videoBg = Color(0xFF080808);

  /// 语义色：价格、未读红点、错误。
  static const Color danger = Color(0xFFF6425A);

  /// 语义色：下载完成、成功。
  static const Color success = Color(0xFF36C65A);

  /// 语义色：链接、提示。
  static const Color info = Color(0xFF367EF6);

  /// 语义色：待处理、提醒。
  static const Color warning = Color(0xFFF6A206);

  static const Color textPrimary = Color(0xFF1A1A1A);
  static const Color textSecondary = Color(0xFF8A8A8A);
  static const Color textTertiary = Color(0xFFB4B4B4);

  /// 设置模块专用：纯白页面 + 浅灰卡片。
  ///
  /// 参考 MT 的「设置抽屉第三版」——白底上必须靠这点灰度分出层次，
  /// 卡片也做成纯白的话，就只剩描边能分块，整页会显得碎。
  static const Color settingsPage = Colors.white;
  static const Color settingsCard = Color(0xFFF7F7F8);

  /// 设置页图标的近黑色。
  ///
  /// 不用 textSecondary 的 #8A8A8A：那个灰压在纯白上对比度太低，
  /// 整个列表看起来"软弱无力"，换成近黑才立得住。
  static const Color iconStrong = Color(0xFF1A1A1A);

  static const Color divider = Color(0xFFEDEDED);

  // ---------------------------------------------------------------- 金色（爱看点）
  //
  // 只允许出现在积分相关的地方：签到页、我的页签到入口、靓号标识。
  // **不要拿它当通用强调色**——整页主色是紫，金一多两种颜色就打架。
  //
  // 浅色底上金色文字对比度不够，所以文字用 goldDeep、金色本身只做填充和描边。
  static const Color gold = Color(0xFFE8B44A);
  static const Color goldDeep = Color(0xFFB4842A);
  static const Color goldInk = Color(0xFF3A2600);
  static const Color goldSoft = Color(0xFFFDF4E1);
  static const Color goldLine = Color(0xFFF0DFB8);

  /// 浅金底上的正文与副标题。
  /// 比 goldInk 柔和（那是给金色实心块用的），比 goldDeep 清楚（那在浅金上偏弱）。
  static const Color goldOnSoft = Color(0xFF4A3208);
  static const Color goldOnSoftSub = Color(0xFF8A6116);

  /// 签到卡与明细页头部用的深棕底。
  /// 金色数字压在它上面才立得住：纯黑显生硬，浅色会把金色糊掉。
  static const Color goldDark = Color(0xFF2B2110);

  /// 深棕底上的次级块（未到达的日历格、不可点按钮）。
  static const Color goldDarkSoft = Color(0xFF3D3018);

  /// 品牌渐变：主色 → 辅色。用于头像环、会员标识、发布按钮。
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primary, accent],
  );

  // 邀请系统的珊瑚红（2026-11-25 新增）。
  //
  // 为什么是珊瑚红而不是金色：金色已经被签到占用（且只允许出现在积分场景），
  // 紫色是全局主色。邀请在电商类产品里通行的语感是暖橙红——「福利 / 送礼」。
  // 三档用法与金色同一套：实色做填充、Soft 做浅底、Ink 做浅底上的文字。
  //
  // **不要拿它当通用强调色**：它只服务邀请卡与邀请页，别的地方照旧用 primary。
  static const Color invite = Color(0xFFFF6B4A);
  static const Color inviteSoft = Color(0xFFFFF2EE);
  static const Color inviteLine = Color(0xFFF5C4B3);
  static const Color inviteInk = Color(0xFFC2410C);
  static const Color inviteInkSub = Color(0xFF993C1D);
}

/// 圆角、间距等尺寸常量。散落在各页写数字会让视觉不统一。
class AppSizes {
  AppSizes._();

  static const double pagePadding = 12;
  static const double cardRadius = 12;
  static const double chipRadius = 20;
  static const double gap = 8;
  static const double gapLarge = 16;

  /// 弹窗与面板专用。
  ///
  /// 弹窗比卡片圆得多（22 vs 12）：卡片是内容容器，弹窗是"浮起来的一张纸"，
  /// 圆角太小会显得像贴在屏幕上的方块。
  static const double dialogRadius = 22;
  static const double sheetRadius = 24;

  /// 弹窗里的通栏按钮高度。
  ///
  /// 46 而不是 Material 默认的 40：弹窗里通常只有一个主操作，
  /// 高度不够会让它看起来像次要按钮。
  static const double buttonHeight = 46;
}

/// 投影。只给浮层用，卡片一律不投影——页面上十几个卡片各带一层阴影会很脏。
class AppShadows {
  AppShadows._();

  static const List<BoxShadow> dialog = [
    BoxShadow(
      color: Color(0x1F1A1A1A),
      blurRadius: 40,
      offset: Offset(0, 12),
    ),
  ];
}

/// 全局主题。
///
/// 只定义一次，页面里不要各自写 TextStyle 的字号与颜色。
ThemeData buildTheme() {
  final base =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.primary,
        secondary: AppColors.accent,
        surface: AppColors.card,
        error: AppColors.danger,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: base,
    scaffoldBackgroundColor: AppColors.page,
    // 点击必须立刻有反馈，不能等数据回来才变色。
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.page,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: AppColors.textPrimary,
      titleTextStyle: TextStyle(
        color: AppColors.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        // 显式写 Roboto：Android 上它本来就是默认字体，真机视觉不变。
        // 但不写的话 golden 里 AppBar 标题会渲染成方块——基准图只把中文
        // 字体注册在 'Roboto' 这个名字下，而 titleTextStyle 的 fontFamily
        // 为空时走引擎默认字体，测试环境那个字体没有汉字。
        fontFamily: 'Roboto',
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xE6202020),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.chipRadius),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
    ),
    textTheme: const TextTheme(
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
      bodyMedium: TextStyle(fontSize: 14, color: AppColors.textPrimary),
      bodySmall: TextStyle(fontSize: 12, color: AppColors.textSecondary),
    ),
    // 动画统一 200–300ms + easeOut：太快显得僵硬，太慢显得卡。
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: CupertinoPageTransitionsBuilder()},
    ),
  );
}
