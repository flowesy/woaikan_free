import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/point/point_level.dart';

/// 等级换算的边界。
///
/// 这些数字只能靠算验证：Lv.9 与 Lv.10 的分界是 195、满级是 100000、
/// 超了不能变 101 级——界面上看一眼看不出对错，必须把边界钉死。
/// 阈值表改了之后，这组用例就是第一道报警。
void main() {
  group('门槛表自身', () {
    test('100 级，首尾锁死', () {
      expect(kLevelMins.length, kMaxLevel);
      expect(kLevelMins.first, 0);
      expect(kLevelMins.last, 100000);
    });

    test('严格递增，没有并列或倒挂', () {
      for (var i = 1; i < kLevelMins.length; i++) {
        expect(kLevelMins[i], greaterThan(kLevelMins[i - 1]),
            reason: 'Lv.${i + 1} 的门槛必须大于 Lv.$i');
      }
    });
  });

  group('levelOf 边界', () {
    test('0 分也是 1 级，不出现 Lv.0', () {
      expect(levelOf(0), 1);
      expect(levelOf(-5), 1);
    });

    test('刚好踩线进下一级', () {
      expect(levelOf(0), 1); // Lv1 = 0
      expect(levelOf(1), 2); // Lv2 = 1
      expect(levelOf(4), 3); // Lv3 = 4
      expect(levelOf(195), 10); // Lv10 = 195
      expect(levelOf(194), 9); // 差 1 分还是 Lv9
    });

    test('满级与越界都停在 100', () {
      expect(levelOf(97393), 99);
      expect(levelOf(99999), 99);
      expect(levelOf(100000), 100);
      expect(levelOf(200000), 100);
      expect(levelOf(1 << 30), 100);
    });
  });

  group('下一级与进度', () {
    test('满级没有下一级', () {
      expect(nextLevelAt(100), 0);
      expect(pointsToNextLevel(100000), 0);
      expect(levelProgress(100000), 1.0);
      expect(levelProgress(200000), 1.0);
    });

    test('1 级刚起步，进度为 0，还差下一级全部分数', () {
      expect(nextLevelAt(1), 1); // Lv2 门槛是 1
      expect(pointsToNextLevel(0), 1);
      expect(levelProgress(0), 0.0);
    });

    test('本级中点大约一半', () {
      // Lv2 区间 [1, 4)，3 分正好在中间
      expect(levelProgress(3), closeTo(0.6667, 0.01));
    });

    test('进度永远在 0~1 之间', () {
      for (final v in [0, 1, 50, 1000, 50000, 99999, 100000, 999999]) {
        final p = levelProgress(v);
        expect(p, inInclusiveRange(0.0, 1.0));
      }
    });

    test('levelMin 越界会夹住，不抛异常', () {
      expect(levelMin(0), 0);
      expect(levelMin(1), 0);
      expect(levelMin(100), 100000);
      expect(levelMin(999), 100000);
    });
  });

  group('配色档位', () {
    test('每 10 级一档，1-10 是第 0 档', () {
      expect(tierOf(1), 0);
      expect(tierOf(10), 0);
      expect(tierOf(11), 1);
      expect(tierOf(20), 1);
      expect(tierOf(91), 9);
      expect(tierOf(100), 9);
    });

    test('越界被夹住，永远落在 0~9', () {
      expect(tierOf(0), 0);
      expect(tierOf(-5), 0);
      expect(tierOf(101), 9);
      expect(tierOf(9999), 9);
    });
  });

  group('等级一览的 5 行窗口', () {
    test('当前级固定落在下数第二行', () {
      expect(levelWindow(37), [35, 36, 37, 38, 39]);
      expect(levelWindow(37).indexOf(37), 2);
    });

    test('起始段向高等级侧补满', () {
      expect(levelWindow(1), [1, 2, 3, 4, 5]);
      expect(levelWindow(2), [1, 2, 3, 4, 5]);
      expect(levelWindow(3), [1, 2, 3, 4, 5]);
    });

    test('末段向低等级侧补满，不越界', () {
      expect(levelWindow(98), [96, 97, 98, 99, 100]);
      expect(levelWindow(99), [96, 97, 98, 99, 100]);
      expect(levelWindow(100), [96, 97, 98, 99, 100]);
    });

    test('任意等级都是 5 行、连续、不越界且含当前级', () {
      for (var lv = 1; lv <= 100; lv++) {
        final w = levelWindow(lv);
        expect(w.length, 5, reason: 'Lv.$lv 必须正好 5 行');
        expect(w.first, greaterThanOrEqualTo(1), reason: 'Lv.$lv 不能出现 Lv.0');
        expect(w.last, lessThanOrEqualTo(100), reason: 'Lv.$lv 不能超过满级');
        expect(w.contains(lv), isTrue, reason: 'Lv.$lv 必须出现在窗口里');
        for (var i = 1; i < w.length; i++) {
          expect(w[i], w[i - 1] + 1, reason: 'Lv.$lv 必须连续');
        }
      }
    });
  });
}
