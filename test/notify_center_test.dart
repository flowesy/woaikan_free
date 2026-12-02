import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/message/notify_api.dart';

/// 未读数与系统通知解析。
///
/// 底栏红点 = 四路之和。少算一路的表现是「有新通知但底栏不亮」，
/// 界面上很难一眼看出是漏了哪一路，所以把加法钉在这里。
void main() {
  group('NotifyUnread', () {
    test('底栏总数包含系统通知', () {
      const u = NotifyUnread(mention: 1, comment: 2, follow: 3, system: 4);
      expect(u.total, 10);
    });

    test('老后端不下发 system 时按 0，不崩', () {
      final u = NotifyUnread.fromJson(const {'mention': 2, 'comment': 1});
      expect(u.system, 0);
      expect(u.total, 3);
    });

    test('system 单独下发也能读到', () {
      final u = NotifyUnread.fromJson(const {'system': 5});
      expect(u.system, 5);
      expect(u.total, 5);
    });
  });

  group('SysNotifyItem', () {
    test('解析字段并保留未读', () {
      final n = SysNotifyItem.fromJson(const {
        'id': 12,
        'code': 'point_adjust',
        'title': '爱看点已调整',
        'body': '管理员为你调整了 +100 爱看点。',
        'refType': 'point_log',
        'refId': 99,
        'isRead': false,
        'createdAt': '2026-11-25T16:23:15+08:00',
      });
      expect(n.id, 12);
      expect(n.code, 'point_adjust');
      expect(n.refType, 'point_log');
      expect(n.refId, 99);
      expect(n.isRead, isFalse);
      expect(n.createdAt.year, 2026);
    });

    test('缺 title/body 时有兜底，不会渲染空行', () {
      final n = SysNotifyItem.fromJson(const {'id': 3});
      expect(n.title, isNotEmpty);
      expect(n.body, isEmpty);
    });

    test('copyWith 只改已读，其余字段不动', () {
      final n = SysNotifyItem.fromJson(const {
        'id': 7,
        'code': 'account_unbanned',
        'title': '账号限制已解除',
        'body': '正文',
        'isRead': false,
        'createdAt': '2026-11-25T10:00:00+08:00',
      });
      final read = n.copyWith(isRead: true);
      expect(read.isRead, isTrue);
      expect(read.id, 7);
      expect(read.title, '账号限制已解除');
      expect(read.body, '正文');
    });
  });

  group('SysNotifyPage', () {
    test('nextCursor 非空才算还有下一页', () {
      expect(SysNotifyPage.fromJson(const {'items': []}).hasMore, isFalse);
      expect(
        SysNotifyPage.fromJson(const {'items': [], 'nextCursor': '12'}).hasMore,
        isTrue,
      );
    });
  });
}
