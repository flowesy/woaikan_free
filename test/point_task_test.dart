import 'package:flutter_test/flutter_test.dart';

import 'package:woaikan/app/brand_config.dart';
import 'package:woaikan/features/point/point_api.dart';
import 'package:woaikan/features/point/point_task_catalog.dart';

/// 爱看点的纯逻辑测试：不碰网络、不渲染界面。
///
/// 界面那两块卡由 golden 覆盖（`screens_golden_test.dart`），这里只钉住
/// 三个容易出错的地方：任务完成判定、文案拼接、千分位格式。
void main() {
  group('千分位', () {
    test('三位以内原样返回', () {
      expect(BrandConfig.amount(0), '0');
      expect(BrandConfig.amount(7), '7');
      expect(BrandConfig.amount(999), '999');
    });

    test('四位起加逗号', () {
      expect(BrandConfig.amount(1000), '1,000');
      expect(BrandConfig.amount(1280), '1,280');
      expect(BrandConfig.amount(1234567), '1,234,567');
    });

    test('负数保留负号', () {
      expect(BrandConfig.amount(-1280), '-1,280');
    });

    test('带符号写法只给正数加 +', () {
      expect(BrandConfig.pointsSigned(10), '+10 看点');
      expect(BrandConfig.pointsSigned(-80), '-80 看点');
    });
  });

  group('任务完成判定', () {
    test('每日任务做满即完成', () {
      const t = PointTask(
        code: 'publish_comment',
        points: 2,
        dailyLimit: 3,
        onceOnly: false,
        doneToday: 3,
      );
      expect(t.finished, isTrue);
      expect(t.progressText, '已完成 3/3');
    });

    test('每日任务没做满不算完成', () {
      const t = PointTask(
        code: 'publish_comment',
        points: 2,
        dailyLimit: 3,
        onceOnly: false,
        doneToday: 2,
      );
      expect(t.finished, isFalse);
      expect(t.progressText, '已完成 2/3');
    });

    test('一次性任务做过一次就完成', () {
      const t = PointTask(
        code: 'set_avatar',
        points: 5,
        dailyLimit: 1,
        onceOnly: true,
        doneToday: 1,
      );
      expect(t.finished, isTrue);
      expect(t.noteText, '限一次');
      expect(t.progressText, '已完成');
    });

    test('不限次数的任务永远不算完成', () {
      const t = PointTask(
        code: 'publish_article',
        points: 10,
        dailyLimit: 0,
        onceOnly: false,
        doneToday: 99,
      );
      expect(t.finished, isFalse);
      expect(t.noteText, '不限次数');
      expect(t.progressText, '');
    });
  });

  group('任务名词表', () {
    test('已知 code 有中文名与图标', () {
      final meta = metaOf('publish_article');
      expect(meta, isNotNull);
      expect(meta!.name, '发布图文帖');
    });

    test('预留 code 也已翻译，将来开启不需要发版', () {
      expect(metaOf('invite_user')?.name, '邀请好友注册');
      expect(metaOf('set_avatar')?.name, '设置头像');
    });

    test('未知 code 返回 null，页面据此跳过', () {
      expect(metaOf('something_new_from_backend'), isNull);
    });
  });

  group('流水原因翻译', () {
    test('三种非任务原因有独立文案', () {
      expect(reasonText('sign_in'), '每日签到');
      expect(reasonText('exchange_item'), '兑换商品');
      expect(reasonText('admin_adjust'), '人工调整');
    });

    test('任务原因复用名词表', () {
      expect(reasonText('publish_video'), '发布视频');
    });

    test('未知原因给兜底文案，不显示英文 code', () {
      expect(reasonText('whatever'), '爱看点变动');
    });
  });
}
