import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/point/point_api.dart';
import 'package:woaikan/features/point/point_sign_page.dart';

/// 签到日历的算数与取值。
///
/// 这两种逻辑只能靠数字验证：连签 9 天时日历该封顶在第 7 格，
/// 未签时今天那格不能算成「已签」——画出来看是看不出对错的，
/// 必须把边界一条条钉住。
void main() {
  group('七天日历进度', () {
    test('从未签过：一格没签，今天在第一格', () {
      final p = signProgress(PointSummary.empty, 7);
      expect(p.signedCount, 0);
      expect(p.todayIndex, 1);
    });

    test('连签 3 天且今天未签：前 3 格已签，今天落在第 4 格', () {
      final p = signProgress(const PointSummary(streakDay: 3), 7);
      expect(p.signedCount, 3);
      expect(p.todayIndex, 4);
    });

    test('连签 3 天且今天已签：前 3 格已签，今天就在第 3 格', () {
      final p = signProgress(
        const PointSummary(streakDay: 3, signedToday: true),
        7,
      );
      expect(p.signedCount, 3);
      expect(p.todayIndex, 3);
    });

    test('连签 9 天且今天未签：封顶 6 格已签，今天压在第 7 格', () {
      final p = signProgress(const PointSummary(streakDay: 9), 7);
      expect(p.signedCount, 6);
      expect(p.todayIndex, 7);
    });

    test('连签 9 天且今天已签：整排 7 格全亮，不越界', () {
      final p = signProgress(
        const PointSummary(streakDay: 9, signedToday: true),
        7,
      );
      expect(p.signedCount, 7);
      expect(p.todayIndex, 7);
    });

    test('档位数为 0 时不出今天格，避免索引越界', () {
      final p = signProgress(PointSummary.empty, 0);
      expect(p.signedCount, 0);
      expect(p.todayIndex, 0);
    });
  });

  group('各档分值取值', () {
    const s = PointSummary(signRules: [5, 6, 7, 8, 10, 12, 15]);

    test('第 1 天取第一档', () => expect(s.pointsOfDay(1), 5));
    test('第 7 天取最后一档', () => expect(s.pointsOfDay(7), 15));
    test('超过档位按最后档给，与服务端 clamp 口径一致', () {
      expect(s.pointsOfDay(9), 15);
    });
    test('规则为空时返回 0，不崩', () {
      expect(PointSummary.empty.pointsOfDay(3), 0);
    });
  });

  group('解析 signRules', () {
    test('接口下发数组能解析成 List<int>', () {
      final s = PointSummary.fromJson(const {
        'balance': 1280,
        'signedToday': false,
        'streakDay': 3,
        'signRules': [5, 6, 7, 8, 10, 12, 15],
      });
      expect(s.signRules.length, 7);
      expect(s.signRules.last, 15);
      expect(s.pointsOfDay(4), 8);
    });

    test('老服务端不下发 signRules 时给空数组，不抛异常', () {
      final s = PointSummary.fromJson(const {'balance': 10});
      expect(s.signRules, isEmpty);
      expect(s.pointsOfDay(1), 0);
    });
  });
}
