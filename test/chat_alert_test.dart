import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/app/app_signals.dart';
import 'package:woaikan/features/message/chat_alert.dart';

/// 新消息横幅的最小可用性验证。
///
/// 真机出过「红点会变、横幅不弹」的问题，所以这里直接把一帧真实的
/// 推送结构喂给 [ChatAlert.handleFrame]，断言横幅确实出现过。
/// 另外覆盖 2026-11-21 晚改的口径：后台也要提醒（横幅等回前台再计时），
/// 只有「可见且正停在该会话」才不打扰。
void main() {
  setUpAll(() {
    // 测试环境没有 just_audio / sqflite 的平台实现
    ChatAlert.audioEnabled = false;
  });

  setUp(() {
    ChatAlert.instance.activeConversationId = null;
    ChatAlert.instance.bannerEnabled = true;
    ChatAlert.instance.soundEnabled = false;
    ChatAlert.instance.dismiss();
    // 横幅有 3.5 秒自动收起的定时器，测试结束前必须取消，否则会报 pending timer
    addTearDown(ChatAlert.instance.dismiss);
    appForeground.value = true;
  });

  testWidgets('收到别人的 msg 帧后横幅出现', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFF5F5F9))),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ChatAlertBanner(onOpen: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );

    await ChatAlert.instance.handleFrame({
      'type': 'msg',
      'message': {
        'id': 101,
        'conversationId': 7,
        'senderId': 2,
        'msgType': 'text',
        'content': '在吗',
        'status': 'normal',
        'createdAt': '2026-11-21T14:40:00+08:00',
      },
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));

    expect(find.text('在吗'), findsOneWidget);
    expect(find.text('新消息'), findsOneWidget);

    // 收掉 3.5 秒自动隐藏的定时器，否则用例结束时会报 pending timer
    ChatAlert.instance.dismiss();
    await tester.pump();
  });

  testWidgets('正停在该会话里不弹', (tester) async {
    ChatAlert.instance.activeConversationId = 8;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFF5F5F9))),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ChatAlertBanner(onOpen: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );

    await ChatAlert.instance.handleFrame({
      'type': 'msg',
      'message': {
        'id': 102,
        'conversationId': 8,
        'senderId': 2,
        'msgType': 'text',
        'content': '正在看这条',
        'status': 'normal',
        'createdAt': '2026-11-21T14:40:00+08:00',
      },
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));

    expect(find.text('正在看这条'), findsNothing);
  });

  testWidgets('后台收到不自动收起，回前台才开始计时', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFF5F5F9))),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ChatAlertBanner(onOpen: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );

    appForeground.value = false;
    await ChatAlert.instance.handleFrame({
      'type': 'msg',
      'message': {
        'id': 201,
        'conversationId': 9,
        'senderId': 3,
        'msgType': 'text',
        'content': '后台来的',
        'status': 'normal',
        'createdAt': '2026-11-21T15:00:00+08:00',
      },
    });
    await tester.pump();
    // 后台：提醒已挂上，但**不能**开始 3.5 秒倒计时
    expect(ChatAlert.instance.current.value, isNotNull);
    await tester.pump(const Duration(seconds: 6));
    expect(ChatAlert.instance.current.value, isNotNull, reason: '后台不该自动收起');

    // 回到前台：现在才开始计时
    appForeground.value = true;
    await tester.pump();
    expect(ChatAlert.instance.current.value, isNotNull);
    await tester.pump(const Duration(seconds: 4));
    expect(ChatAlert.instance.current.value, isNull);
  });

  testWidgets('后台且仍停在旧会话也要提醒', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFF5F5F9))),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ChatAlertBanner(onOpen: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );

    // App 在后台时，上次停在哪个会话不该成为拦截理由
    ChatAlert.instance.activeConversationId = 10;
    appForeground.value = false;
    await ChatAlert.instance.handleFrame({
      'type': 'msg',
      'message': {
        'id': 202,
        'conversationId': 10,
        'senderId': 3,
        'msgType': 'text',
        'content': '后台同会话',
        'status': 'normal',
        'createdAt': '2026-11-21T15:00:00+08:00',
      },
    });
    await tester.pump();

    expect(ChatAlert.instance.current.value, isNotNull);
    appForeground.value = true;
    ChatAlert.instance.dismiss();
    await tester.pump();
  });

  testWidgets('试一下提醒：能立刻弹一条', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFF5F5F9))),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ChatAlertBanner(onOpen: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );

    expect(ChatAlert.instance.preview(), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));

    expect(find.text('小爱看'), findsOneWidget);
    expect(find.textContaining('测试提醒'), findsOneWidget);

    ChatAlert.instance.dismiss();
    await tester.pump();
  });

  test('两个开关都关时，试一下提醒不弹', () {
    ChatAlert.instance.bannerEnabled = false;
    ChatAlert.instance.soundEnabled = false;
    expect(ChatAlert.instance.preview(), isFalse);
    expect(ChatAlert.instance.current.value, isNull);
  });
}
