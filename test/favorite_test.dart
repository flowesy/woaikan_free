import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/article/article_models.dart';

void main() {
  test('FavoriteState 解析：已收藏 + 总数', () {
    final st = FavoriteState.fromJson({'favorited': true, 'count': 12});
    expect(st.favorited, isTrue);
    expect(st.count, 12);
  });

  test('FavoriteState 解析：未登录时 favorited 为 false，数字照给', () {
    final st = FavoriteState.fromJson({'favorited': false, 'count': 7});
    expect(st.favorited, isFalse);
    expect(st.count, 7);
  });

  test('FavoriteState 解析：字段缺失一律当 0 / false，不抛', () {
    final a = FavoriteState.fromJson(const <String, dynamic>{});
    expect(a.favorited, isFalse);
    expect(a.count, 0);

    // count 是 num，服务端给 double 时也要能接住（JSON 数字没有整型保证）。
    final b = FavoriteState.fromJson({'count': 3.0});
    expect(b.count, 3);
  });
}
