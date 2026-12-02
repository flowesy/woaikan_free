import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:woaikan/core/search_history.dart';
import 'package:woaikan/features/search/search_api.dart';

/// 搜索的纯逻辑部分：分页判定、模型解析、历史记录的去重与上限。
///
/// 界面（输入框、tab、高亮）没法用单测守住，但「还有没有下一页」算错
/// 会表现为「滚到底再也加载不出来」或「无限转圈」，这两种都很难一眼看出
/// 是算错了还是网络慢，所以把算术钉死。
void main() {
  group('ArticleSearchPage.hasMore', () {
    test('还有剩余时返回 true', () {
      const p = ArticleSearchPage(items: [], total: 25, offset: 0);
      expect(p.hasMore, isTrue);
    });

    test('已加载数追平总数时返回 false', () {
      const p = ArticleSearchPage(items: [], total: 20, offset: 20);
      expect(p.hasMore, isFalse);
    });

    test('一条都没有时返回 false', () {
      const p = ArticleSearchPage(items: [], total: 0, offset: 0);
      expect(p.hasMore, isFalse);
    });
  });

  group('UserSearchPage.hasMore', () {
    test('总数大于已加载', () {
      const p = UserSearchPage(items: [], total: 3, offset: 0);
      expect(p.hasMore, isTrue);
    });

    test('没有下一页', () {
      const p = UserSearchPage(items: [], total: 3, offset: 3);
      expect(p.hasMore, isFalse);
    });
  });

  group('SearchUser.fromJson', () {
    test('完整字段', () {
      final u = SearchUser.fromJson(const {
        'id': 2,
        'nickname': '七北',
        'avatarUrl': 'https://cdn/a.png',
        'bio': '一个简介',
        'memberCode': 10102,
        'isVanity': true,
      });
      expect(u.id, 2);
      expect(u.nickname, '七北');
      expect(u.memberCode, 10102);
      expect(u.isVanity, isTrue);
      expect(u.bio, '一个简介');
    });

    test('后台没设过会员码时 memberCode 为 null，不画胶囊', () {
      final u = SearchUser.fromJson(const {'id': 5, 'nickname': '阿茶'});
      expect(u.memberCode, isNull);
      expect(u.isVanity, isFalse);
      expect(u.bio, isEmpty);
    });
  });

  group('SearchHistory', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
    });

    test('最新的在最前，重复词提到最前而不是新增', () async {
      await SearchHistory.add('海');
      await SearchHistory.add('猫');
      final list = await SearchHistory.add('海');
      expect(list, ['海', '猫']);
    });

    test('最多保留 10 条', () async {
      for (var i = 0; i < 14; i++) {
        await SearchHistory.add('词$i');
      }
      final list = await SearchHistory.load();
      expect(list.length, SearchHistory.maxItems);
      expect(list.first, '词13');
      expect(list.last, '词4');
    });

    test('空关键词不记录', () async {
      final list = await SearchHistory.add('   ');
      expect(list, isEmpty);
    });

    test('删除单条与清空', () async {
      await SearchHistory.add('海');
      await SearchHistory.add('猫');
      var list = await SearchHistory.remove('海');
      expect(list, ['猫']);
      await SearchHistory.clear();
      list = await SearchHistory.load();
      expect(list, isEmpty);
    });
  });
}
