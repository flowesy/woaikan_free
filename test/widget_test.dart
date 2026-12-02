import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/app/app.dart';
import 'package:woaikan/app/boot_splash.dart';
import 'package:woaikan/app/theme.dart';
import 'package:woaikan/features/auth/login_page.dart';
import 'package:woaikan/features/legal/legal_gate.dart';
import 'package:woaikan/features/legal/legal_store.dart';
import 'package:woaikan/widgets/user_avatar.dart';

void main() {
  setUpAll(() {
    // 首页启动第一步要读本地快照（files/feed/），它依赖 path_provider。
    // 测试环境没有平台实现，不 mock 的话这个 Future 永远不完成，
    // 首页会一直停在转圈上，pumpAndSettle 就再也等不到静止。
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
    // 首启协议闸门：这些用例测的是外壳与页面结构，全部放行。
    // 闸门本身的回归在 legal_gate_test.dart。
    PrivacyGate.enabled = false;
    // 开屏同理：这些用例测的是外壳，停 2 秒再断言没必要。
    BootSplash.enabled = false;
    LegalStore.debugForceAccepted = true;
  });

  testWidgets('外壳渲染出四个 Tab 与发布按钮', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('广场'), findsOneWidget);
    expect(find.text('消息'), findsWidgets);
    expect(find.text('我的'), findsOneWidget);
    // 中间的凸起发布按钮（2026-11-23 底栏改悬浮胶囊，图标换成 add_rounded）
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
  });

  testWidgets('首页头部渲染头像与搜索框占位，旧标题已删', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(UserAvatar), findsOneWidget);
    expect(find.text('搜索你感兴趣的内容'), findsOneWidget);
    expect(find.text('我爱看'), findsNothing);
  });

  testWidgets('未登录点头像进登录页', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byType(UserAvatar));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('点搜索框打开搜索页', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('搜索你感兴趣的内容'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 搜索页的输入框占位文案。空输入不发请求，所以这里不需要等网络。
    expect(find.text('搜帖子标题、昵称或会员码'), findsOneWidget);
  });

  testWidgets('切换到广场后出现两个子页签', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();
    // 首页一进来就请求列表；测试环境的 HttpClient 会返回 400，
    // 页面很快进错误态。给两帧让它落定，避免 pumpAndSettle 卡在转圈上。
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.text('广场'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.text('视频'), findsWidgets);
    expect(find.text('商城'), findsWidgets);
  });

  testWidgets('广场底色跟滑动进度连续插值，不等 tab 落定', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.text('广场'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    // 广场底色容器：Container + Stack(fit.expand) 是这一页独有的结构。
    Color bg() => tester
        .widget<Container>(
          find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.color != null &&
                w.child is Stack &&
                (w.child as Stack).fit == StackFit.expand,
          ),
        )
        .color!;

    // 默认停在圈子（进度 1.0）：白底。
    expect(bg(), Colors.white);

    // 直接把进度推到半程：颜色必须立刻跟着变灰，不等 index 落定 ——
    // 这正是方案 A 的跟手行为；旧实现用门闸后的 bool，这里必挂。
    // （手势动画在测试环境里 ticker 不推进，所以直接驱动 controller 的进度值。）
    final controller = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    (controller.animation as AnimationController).value = 1.5;
    await tester.pump();
    expect(bg(), isNot(Colors.white));
    expect(bg(), isNot(AppColors.videoBg));

    // 进度到视频（2.0）：纯视频黑。
    (controller.animation as AnimationController).value = 2.0;
    await tester.pump();
    expect(bg(), AppColors.videoBg);
  });

  testWidgets('未登录时消息页显示整页引导卡', (tester) async {
    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump();
    // 首页首帧是转圈（在等列表接口），而 IndexedStack 里的首页即使被切走
    // 也照跑动画。这里只验证「文案出没出来」，不追求整棵树静止 ——
    // 用固定几帧比 pumpAndSettle 稳，后者会被别处的动画拖到超时。
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('消息'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('登录后查看消息'), findsOneWidget);
    expect(find.text('登录 / 注册'), findsOneWidget);
  });
}
