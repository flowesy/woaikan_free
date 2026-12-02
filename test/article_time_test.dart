import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/article/article_models.dart';

void main() {
  group('formatArticleTime', () {
    test('完整时间截到分钟，保留年份', () {
      expect(formatArticleTime('2026-11-16 14:20:03'), '2026-11-16 14:20');
    });

    test('跨年不被截掉年份', () {
      expect(formatArticleTime('2023-01-02 09:05:11'), '2023-01-02 09:05');
    });

    test('短串原样返回，不越界', () {
      expect(formatArticleTime(''), '');
      expect(formatArticleTime('2026-11-16'), '2026-11-16');
      expect(formatArticleTime('11-16 14:20'), '11-16 14:20');
    });
  });
}
