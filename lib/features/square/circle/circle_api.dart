import 'dart:convert';

import '../../../core/api_client.dart';
import 'circle_models.dart';

/// 圈子列表快照的 key。
///
/// 首页分组与发布页的选圈面板要的是**同一个** `/circle/list` 响应，
/// 所以共用一份快照：首页先拉到，选圈面板打开时就能直接铺满，不用转圈。
const String kCircleSnapshotKey = 'circles';

/// 圈子域接口。两个都是公开读，不需要令牌。
class CircleApi {
  CircleApi._();

  /// 内存里留一份最近的结果，避免「首页刚拉过、选圈面板又拉一次」。
  static CircleListData? _memo;
  static DateTime? _memoAt;

  /// 最近一次成功拉到的列表；没有则 null。选圈面板先用它铺内容。
  static CircleListData? get memo => _memo;

  /// 圈子页首屏：顶部大图 + 全部可见小圈子，一个请求。
  ///
  /// 不拆成两个请求的理由：圈子页是「一进去就要铺满」的页面，
  /// 拆开会让大图比网格晚到几百毫秒，视觉上就是先出现一片灰块再补一张图，
  /// 比整体晚一点还难看。
  ///
  /// [force] 为 false 时 30 秒内复用内存结果：选圈面板与首页会连续调用，
  /// 没必要每次都打网络。要保证拿到最新（比如刚在后台建了圈子）就传 true。
  static Future<CircleListData> list({bool force = false}) async {
    if (!force) {
      final at = _memoAt;
      if (_memo != null &&
          at != null &&
          DateTime.now().difference(at) < const Duration(seconds: 30)) {
        return _memo!;
      }
    }
    final data = await ApiClient.get('/circle/list');
    final map = data ?? const <String, dynamic>{};
    if (map.isEmpty) {
      return const CircleListData(banners: [], circles: []);
    }
    // raw 原样带给首页做分组快照：存原始串，后端加字段也不会失配。
    final parsed = CircleListData.fromJson(map, raw: jsonEncode(map));
    _memo = parsed;
    _memoAt = DateTime.now();
    return parsed;
  }

  /// 单个小圈子详情。
  ///
  /// 详情页进入时先用列表传过来的对象直接渲染，再静默调这个刷新，
  /// 所以正常情况下用户不会看到二次转圈。
  static Future<CircleInfo> detail(int id) async {
    final data = await ApiClient.get('/circle/$id');
    return CircleInfo.fromJson(data ?? const <String, dynamic>{});
  }
}
