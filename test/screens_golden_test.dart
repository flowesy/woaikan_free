import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:woaikan/app/app.dart';
import 'package:woaikan/app/boot_splash.dart';
import 'package:woaikan/app/theme.dart';
import 'package:woaikan/core/offline_prompt.dart';
import 'package:woaikan/features/article/publish/publish_page.dart';
import 'package:woaikan/features/auth/auth_models.dart';
import 'package:woaikan/features/auth/auth_store.dart';
import 'package:woaikan/features/auth/login_page.dart';
import 'package:woaikan/features/legal/legal_doc_page.dart';
import 'package:woaikan/features/legal/legal_gate.dart';
import 'package:woaikan/features/legal/legal_store.dart';
import 'package:woaikan/features/legal/legal_text.dart';
import 'package:woaikan/features/point/point_level_page.dart';
import 'package:woaikan/features/square/circle/circle_models.dart';
import 'package:woaikan/features/message/chat_alert.dart';
import 'package:woaikan/features/message/chat_ws.dart';
import 'package:woaikan/features/square/circle/circle_page.dart';

/// golden 用的假数据：与线上 12 个可见小圈子一一对应（名称、分组都是定稿的），
/// 帖子数取几个真实量级，好让「12 帖子 / 还没有帖子」两种文案都出现在图里。
CircleListData _demoCircleData({int bannerCount = 0}) {
  const rows = <(int, String, String, int)>[
    (1, '二次元', 'gallery', 128),
    (2, '清凉一夏', 'gallery', 66),
    (3, '头像壁纸', 'gallery', 542),
    (4, '素人自拍', 'gallery', 97),
    (5, '教程分享', 'tech', 67),
    (6, '源码交流', 'tech', 3),
    (7, 'AI 工具', 'tech', 41),
    (8, '软件推荐', 'tech', 18),
    (9, '美食分享', 'life', 22),
    (10, '旅行见闻', 'life', 9),
    (11, '更新公告', 'official', 5),
    (12, '官方活动', 'official', 0),
  ];
  return CircleListData(
    banners: <CircleBanner>[
      for (var i = 0; i < bannerCount; i++)
        CircleBanner(id: i + 1, imageUrl: '', linkType: 'none', linkId: 0),
    ],
    circles: <CircleInfo>[
      for (final r in rows)
        CircleInfo(
          id: r.$1,
          name: r.$2,
          iconUrl: '',
          coverUrl: '',
          intro: '',
          groupKey: r.$3,
          postCount: r.$4,
        ),
    ],
  );
}

/// 用 golden 机制把页面渲染成 PNG。
///
/// 目的不是回归比对，而是**在没有连接真机时也能看到真实布局**。
/// 字体必须换成系统中文字体，否则测试环境默认字体不含中文，全是方块。
///
/// 生成命令（要绕过本机代理，否则 flutter_tester 的 WebSocket 连不上）：
///   env -u HTTP_PROXY -u HTTPS_PROXY flutter test --update-goldens test/screens_golden_test.dart
void main() {
  // MaterialIcons 字体在 Flutter SDK 的缓存目录里，位置随安装路径变化。
  // 用 FLUTTER_ROOT 推导；取不到时传空串，下面的 existsSync() 会跳过加载，
  // 测试照常运行，只是图标位置会显示为方块。
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final iconFont = flutterRoot == null
      ? ''
      : '$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf';

  setUpAll(() async {
    // 外壳启动时会读偏好（邀请待认领、提示音开关）。测试环境没有平台实现，
    // 不 mock 会在 post-frame 回调里抛 MissingPluginException。
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // 测试环境没有真实网络：关掉私信长连接，否则重连定时器会让测试挂住。
    ChatWs.enabled = false;
    // 同理关掉离线探测：没有网络时探活必然失败，那张「连不上服务端」的卡
    // 会盖在所有截图上（2026-11-21 打崩了 广场-商城 的基准）。
    OfflinePrompt.enabled = false;
    // 提示音同理：测试环境没有 just_audio 的平台实现，建播放器会抛
    // MissingPluginException(disposeAllPlayers)。
    ChatAlert.audioEnabled = false;
    // 首启协议闸门：默认放行，否则每张截图都停在协议卡片上。
    // 唯一要拍卡片的那条用例会临时把 enabled 打开（见文件末尾）。
    PrivacyGate.enabled = false;
    // 开屏：截图基准不拍它，否则每张图都停在图标上。
    BootSplash.enabled = false;
    LegalStore.debugForceAccepted = true;
    // path_provider 在测试环境没有平台实现，不 mock 的话
    // FeedSnapshot / ImageDiskCache 会一直等目录，首页永远停在转圈，
    // pumpAndSettle 就再也等不到静止。
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );

    // 中文字体：不加载的话所有汉字渲染成方块
    final bytes = File('C:/Windows/Fonts/simhei.ttf').readAsBytesSync();
    final loader = FontLoader('Roboto')
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();

    // 图标字体：不加载的话所有 Icon 都是空心方块
    if (File(iconFont).existsSync()) {
      final iconBytes = File(iconFont).readAsBytesSync();
      final iconLoader = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(ByteData.view(iconBytes.buffer)));
      await iconLoader.load();
    }
  });

  /// 等页面静止，但**不强求静止**。
  ///
  /// 首页/广场里有些东西会持续调度帧（列表加载态的转圈、视频控件的
  /// 透明度过渡），只要有一条帧永远不停，pumpAndSettle 就会一直等到
  /// 超时再抛异常，整个用例失败。golden 要的是「布局稳定」而不是
  /// 「零帧调度」，所以超时之后补几帧、直接截图。
  Future<void> settle(WidgetTester tester) async {
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 80),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
    } catch (_) {
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  Future<void> shot(
    WidgetTester tester,
    String name, {
    Future<void> Function()? before,
  }) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const WoaiKanApp());
    await tester.pump(const Duration(milliseconds: 400));

    // 图片资源（QQ 图标）是真正的异步解码，pump 只推进动画帧、不等 IO。
    // 不借 runAsync 给一段真实时间，golden 里 Image.asset 会是一片空白
    // —— 那是截图假象，真机上不缺图。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();

    if (before != null) {
      await before();
      await settle(tester);
      // before 里可能已经 push 到更深的页面，那里才第一次请求企鹅图；
      // 所以这段真实时间必须放在 before 之后，不是之前。
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
    }

    await expectLater(
      find.byType(WoaiKanApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  /// 直接渲染一个独立页面（不进主壳）。
  ///
  /// 用于「与网络无关的静态页」——进主壳会连带初始化首页，
  /// 首页一上来就发请求，截图会取决于测试机有没有网。
  Future<void> shotWidget(WidgetTester tester, String name, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: page,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  // 首页与广场视频是网络列表：内容来自接口，截图会随时间和网络状态变化，
  // 不是一个可靠的基准。这两页改用 widget 测试验证结构（见 widget_test.dart），
  // golden 只保留不依赖网络的静态页。

  testWidgets('广场-商城', (tester) async {
    await shot(tester, '01-square-mall', before: () async {
      await tester.tap(find.text('广场'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('商城'));
    });
  });

  testWidgets('发布图文', (tester) async {
    // 发布页完全在本地（选图选视频才碰相册），适合做基准。
    await shotWidget(tester, '02-publish', const PublishPage());
  });

  // 圈子页：列表主体拆成了 CircleBoard（不请求、不持状态），
  // 所以可以把「12 个真实小圈子 + 两张轮播位」直接喂进去截图。
  // 图标 URL 留空是有意的——线上现在就是空图标，看到的是首字兜底块，
  // 这才是交付当天用户打开时真正的样子。
  testWidgets('广场-圈子', (tester) async {
    await shotWidget(
      tester,
      '34-square-circle',
      Scaffold(
        backgroundColor: AppColors.page,
        body: CircleBoard(
          top: CirclePage.topBarHeight,
          data: _demoCircleData(bannerCount: 2),
          onTapCircle: (_) {},
        ),
      ),
    );
  });

  testWidgets('消息-未登录', (tester) async {
    await shot(tester, '05-message-guest', before: () async {
      await tester.tap(find.text('消息'));
    });
  });

  testWidgets('我的-未登录', (tester) async {
    await shot(tester, '06-profile-guest', before: () async {
      await tester.tap(find.text('我的'));
    });
  });

  testWidgets('我的-已登录（靓号 + 超长昵称）', (tester) async {
    await shot(tester, '08-profile-vanity', before: () async {
      AuthStore.instance.debugSetSession(
        user: const AppUser(
          id: 10100,
          memberCode: 888,
          isVanity: true,
          nickname: '这是一个特别特别长的昵称用来验证是否会溢出或者撑破布局',
          bio: '简介也写得长一点，看看会不会把卡片顶高',
        ),
      );
      await tester.tap(find.text('我的'));
    });
  });

  testWidgets('我的-已登录（普通号 + 正常昵称）', (tester) async {
    await shot(tester, '09-profile-normal', before: () async {
      AuthStore.instance.debugSetSession(
        user: const AppUser(
          id: 10101,
          memberCode: 10101,
          nickname: '普通用户',
        ),
      );
      await tester.tap(find.text('我的'));
    });
  });

  testWidgets('设置页', (tester) async {
    await shot(tester, '10-settings', before: () async {
      AuthStore.instance.debugSetSession(
        user: const AppUser(
          id: 10101,
          memberCode: 10101,
          nickname: '普通用户',
          boundProviders: ['email', 'qq'],
        ),
      );
      await tester.tap(find.text('我的'));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.settings_outlined));
    });
  });

  testWidgets('账号与安全', (tester) async {
    await shot(tester, '11-security', before: () async {
      AuthStore.instance.debugSetSession(
        user: const AppUser(
          id: 10101,
          memberCode: 10101,
          nickname: '普通用户',
          boundProviders: ['email', 'qq'],
          identities: [
            BoundIdentity(provider: 'email', masked: 'f***@qq.com'),
            BoundIdentity(provider: 'qq', masked: '尾号 FFEE'),
          ],
        ),
      );
      await tester.tap(find.text('我的'));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await settle(tester);
      await tester.tap(find.text('账号与安全'));
    });
  });

  testWidgets('注销账号', (tester) async {
    await shot(tester, '12-deactivate', before: () async {
      AuthStore.instance.debugSetSession(
        user: const AppUser(
          id: 10101,
          memberCode: 10101,
          nickname: '普通用户',
          boundProviders: ['email', 'qq'],
          identities: [
            BoundIdentity(provider: 'email', masked: 'f***@qq.com'),
            BoundIdentity(provider: 'qq', masked: '尾号 FFEE'),
          ],
        ),
      );
      await tester.tap(find.text('我的'));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await settle(tester);
      await tester.tap(find.text('账号与安全'));
      await settle(tester);
      await tester.tap(find.text('注销账号'));
    });
  });

  testWidgets('绑定邮箱', (tester) async {
    await shot(tester, '13-bind-email', before: () async {
      // 只有 QQ 绑定，邮箱未绑定 → 那一行可点，点进去就是这个表单
      AuthStore.instance.debugSetSession(
        user: const AppUser(
          id: 10101,
          memberCode: 10101,
          nickname: '普通用户',
          boundProviders: ['qq'],
          identities: [BoundIdentity(provider: 'qq', masked: '尾号 FFEE')],
        ),
      );
      await tester.tap(find.text('我的'));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await settle(tester);
      await tester.tap(find.text('账号与安全'));
      await settle(tester);
      await tester.tap(find.text('邮箱'));
    });
  });

  testWidgets('登录页', (tester) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const LoginPage(),
        debugShowCheckedModeBanner: false,
      ),
    );
    await settle(tester);

    // 同 shot()：Image.asset 的解码是真异步，pumpAndSettle 不会等 IO，
    // 不给这段真实时间，QQ 图标在 golden 里就是空白圆。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();

    await expectLater(
      find.byType(LoginPage),
      matchesGoldenFile('goldens/07-login.png'),
    );
  });

  testWidgets('首启协议卡片', (tester) async {
    // 这条用例要看闸门本身，其它用例都关着它。
    PrivacyGate.enabled = true;
    LegalStore.debugForceAccepted = false;
    addTearDown(() {
      PrivacyGate.enabled = false;
      LegalStore.debugForceAccepted = true;
    });
    await shot(tester, '03-legal-gate');
  });

  testWidgets('隐私政策', (tester) async {
    await shotWidget(
      tester,
      '04-legal-privacy',
      const LegalDocPage(doc: kPrivacyDoc),
    );
  });

  testWidgets('等级中心', (tester) async {
    // 14900 分 = Lv.37，落在第 3 档（31-40，钢蓝）。
    // 一条用例同时盯住三件事：当前级在下数第二行、档位色跟等级走、
    // 顶部卡的三格数字对齐。
    await shotWidget(
      tester,
      '11-level-center',
      const PointLevelPage(earned: 14900),
    );
  });
}
