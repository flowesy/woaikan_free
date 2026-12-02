import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/message/chat_models.dart';
import 'package:woaikan/features/settings/blacklist_page.dart';

void main() {
  test('ChatBlocked 解析：复用 ChatPeer 的四个字段 + 拉黑时间', () {
    final b = ChatBlocked.fromJson({
      'id': 231,
      'nickname': '七北',
      'avatarUrl': 'https://cdn/x.jpg',
      'memberCode': 10105,
      'blockedAt': '2026-11-26T10:30:00+08:00',
    });
    expect(b.peer.id, 231);
    expect(b.peer.nickname, '七北');
    expect(b.peer.memberCode, 10105);
    expect(b.blockedAt, isNotNull);
    expect(b.blockedAt!.year, 2026);
  });

  test('ChatBlocked 解析：时间缺失或非法时不抛，按 null 处理', () {
    for (final raw in ['', 'not-a-date']) {
      final b = ChatBlocked.fromJson({'id': 1, 'blockedAt': raw});
      expect(b.blockedAt, isNull);
    }
    final noKey = ChatBlocked.fromJson({'id': 2});
    expect(noKey.blockedAt, isNull);
    expect(noKey.peer.nickname, '');
  });

  testWidgets('黑名单页：标题在、请求失败也不崩', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: BlacklistPage()));
    await tester.pump();

    expect(find.text('黑名单'), findsOneWidget);

    // 测试环境没有后端：_load 会快速失败进入错误态。
    // 这条断言守的是「失败不能白屏、不能抛异常」，不是某个具体文案。
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
