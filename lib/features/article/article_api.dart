import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/api_client.dart';
import 'article_models.dart';

/// 内容域接口。
///
/// 上传走三条腿：服务端签票 → 客户端 PUT 到 COS → 回服务端确认。
/// 文件不经过 Go 服务器，与头像上传同一条链路。
class ArticleApi {
  ArticleApi._();

  /// 详情预取缓存（内存，最多 20 条）。
  ///
  /// 为什么要有：详情页原先要等接口回来才渲染，中间必然出现一个转圈/空白。
  /// 用户在列表上「点下去」到页面 push 完成有几十毫秒，足够把请求发出去；
  /// 详情页 `initState` 时多半已经命中，首帧直接是完整内容，**不需要任何加载态**。
  ///
  /// 只存详情，不存列表：列表量大、失效快，缓存收益远不如详情。
  static final Map<int, ArticleDetail> _cache = {};
  static final List<int> _order = [];
  static const int _cacheMax = 20;

  static ArticleDetail? cached(int id) => _cache[id];

  static void _put(int id, ArticleDetail d) {
    _cache[id] = d;
    _order.remove(id);
    _order.add(id);
    while (_order.length > _cacheMax) {
      _cache.remove(_order.removeAt(0));
    }
  }

  /// 提前取详情，不等待、不抛错。页面命中就省一跳，没命中也不影响原流程。
  static void prefetch(int id) {
    if (id <= 0 || _cache.containsKey(id)) return;
    detail(id).then((d) => _put(id, d)).catchError((_) {});
  }

  /// 某篇被删/被改后清掉，避免下次进详情看到旧内容。
  static void invalidate(int id) => _cache.remove(id);

  /// 首页图文流 / 广场视频流 / 圈内帖子流。
  ///
  /// 列表允许匿名访问：没登录也能刷，带令牌时服务端会顺带放行作者自己的「仅自己可见」。
  ///
  /// [circleId] 大于 0 时只看该小圈子。圈子详情页的「推荐」用的就是它，
  /// 游标、软删过滤、可见范围判定全部沿用同一套，没有第二条查询路径。
  /// [groupKey] 非空时只看某个分组下**所有可见小圈子**的帖子——首页一级
  /// 分组里的「全部」用它。两者都给时服务端以 [circleId] 为准。
  /// [authorId] 大于 0 时只看某个人发的帖子——个人主页的
  /// 「我的帖子 / 我的视频」用它。与 [circleId] 可以同时给。
  static Future<ArticleFeed> feed({
    required String type,
    int circleId = 0,
    String groupKey = '',
    int authorId = 0,
    String cursor = '',
    int limit = 20,
    String scope = '',
    bool includeOwnPending = false,
  }) async {
    final q = StringBuffer('/article/feed?type=$type&limit=$limit');
    // scope=following 是首页「关注」页：只看我关注的人发的帖子。
    // 空串是原来的全站/按圈/按分组口径，所有老调用方一个字都不用改。
    if (scope.isNotEmpty) {
      q.write('&scope=${Uri.encodeQueryComponent(scope)}');
    }
    if (circleId > 0) {
      q.write('&circleId=$circleId');
    } else if (groupKey.isNotEmpty) {
      // 互斥：传了具体圈子就不再带分组，免得服务端两个条件撞在一起。
      q.write('&groupKey=${Uri.encodeQueryComponent(groupKey)}');
    }
    if (authorId > 0) {
      q.write('&authorId=$authorId');
      // 只看自己主页时，把待审/驳回的稿子一起带回来。
      // 服务端会再校验一次「authorId == 当前用户」，别人传了也不生效。
      if (includeOwnPending) q.write('&includeOwnPending=1');
    }
    if (cursor.isNotEmpty) {
      q.write('&cursor=${Uri.encodeQueryComponent(cursor)}');
    }
    final data = await ApiClient.get(q.toString());
    final map = data ?? const <String, dynamic>{};
    // 第一页顺手留一份原始 JSON，给离屏快照用（见 core/feed_snapshot.dart）。
    // 翻页不带：快照只存一页，后面的存了也没处用。
    final raw = cursor.isEmpty ? jsonEncode(map) : '';
    return ArticleFeed.fromJson(map, raw: raw);
  }

  /// 收藏状态。**不需要登录**：未登录时 `favorited` 恒为 false，
  /// `count` 照样给——「多少人收藏了」是公开信息，登录与否都该看得见。
  static Future<FavoriteState> favoriteState(int articleId) async {
    final data = await ApiClient.get('/article/$articleId/favorite');
    return FavoriteState.fromJson(data ?? const <String, dynamic>{});
  }

  /// 收藏。服务端是 `INSERT ... ON DUPLICATE KEY UPDATE`，重复点不报错。
  static Future<FavoriteState> favorite(int articleId) async {
    final data = await ApiClient.post('/article/$articleId/favorite', const {});
    return FavoriteState.fromJson(data ?? const <String, dynamic>{});
  }

  /// 取消收藏。物理删行，没有「回收站」。
  static Future<FavoriteState> unfavorite(int articleId) async {
    final data = await ApiClient.delete('/article/$articleId/favorite');
    return FavoriteState.fromJson(data ?? const <String, dynamic>{});
  }

  /// 我的收藏。返回结构与 feed 完全一致——服务端两边用的是同一套文章投影，
  /// 所以卡片、分页、点击分流都能直接复用，不用第二套模型。
  ///
  /// 排序是**收藏时间**倒序（不是发布时间）：收藏一篇老帖，它就该在最前面。
  /// 与 feed 不同，这里不存离屏快照：收藏列表是自己的私有数据，
  /// 断网时看到一份过期名单反而容易误点。
  static Future<ArticleFeed> favorites({
    String cursor = '',
    int limit = 20,
  }) async {
    final q = StringBuffer('/usr/favorites?limit=$limit');
    if (cursor.isNotEmpty) {
      q.write('&cursor=${Uri.encodeQueryComponent(cursor)}');
    }
    final data = await ApiClient.get(q.toString());
    return ArticleFeed.fromJson(data ?? const <String, dynamic>{});
  }

  /// 文章详情。已删除 / 未完成一律 404。
  ///
  /// 命中预取缓存时**不发请求**，直接把详情给页面——这是首帧不出现加载态的前提。
  static Future<ArticleDetail> detail(int id) async {
    final hit = _cache[id];
    if (hit != null) return hit;
    final data = await ApiClient.get('/article/$id');
    final d = ArticleDetail.fromJson(data ?? const {});
    _put(id, d);
    return d;
  }

  /// 提交骨架，拿到文章编号与每块的块号。
  ///
  /// blocks 里只需说明「这块是文字还是图片」，媒体文件此时还没有。
  ///
  /// [circleId]：图文必传（服务端缺了会回 `400 CIRCLE_REQUIRED`）；
  /// 视频传了也会被服务端忽略，归属由它按 `kind='video'` 自动决定。
  static Future<DraftResult> createDraft({
    required String articleType,
    required String title,
    required List<Map<String, dynamic>> blocks,
    String visibility = 'public',
    List<String> topics = const [],
    int circleId = 0,
  }) async {
    final body = <String, dynamic>{
      'articleType': articleType,
      'title': title,
      'visibility': visibility,
      'blocks': blocks,
      'topics': topics,
    };
    if (circleId > 0) body['circleId'] = circleId;

    final data = await ApiClient.post('/article/draft', body);
    return DraftResult.fromJson(data ?? const {});
  }

  /// 为某一块（或封面）签上传票。
  static Future<MediaTicket> ticket({
    required int articleId,
    required String kind,
    required String ext,
    required int size,
    int blockId = 0,
  }) async {
    final data = await ApiClient.post('/article/media/ticket', {
      'articleId': articleId,
      'blockId': blockId,
      'kind': kind,
      'ext': ext,
      'size': size,
    });
    return MediaTicket.fromJson(data ?? const {});
  }

  /// 上传完成后回调，服务端会 HEAD 校验并回填真实大小。
  static Future<void> commit({
    required int articleId,
    required int mediaId,
    int width = 0,
    int height = 0,
    int durationMs = 0,
  }) async {
    await ApiClient.post('/article/media/commit', {
      'articleId': articleId,
      'mediaId': mediaId,
      'width': width,
      'height': height,
      'durationMs': durationMs,
    });
  }

  /// 正式发布。coverMediaId 为 0 时服务端自己挑封面。
  static Future<ArticleDetail> publish(
    int id, {
    int coverMediaId = 0,
  }) async {
    final data = await ApiClient.post('/article/$id/publish', {
      'coverMediaId': coverMediaId,
    });
    return ArticleDetail.fromJson(data ?? const {});
  }

  /// 驳回后修改重提：rejected → pending。
  ///
  /// 图片/视频块必须带 mediaId（详情接口会下发），只改文字时原样回传即可。
  static Future<ArticleDetail> revise(
    int id, {
    required String title,
    required List<Map<String, dynamic>> blocks,
    List<String> topics = const [],
    int circleId = 0,
    int coverMediaId = 0,
  }) async {
    final body = <String, dynamic>{
      'title': title,
      'blocks': blocks,
      'topics': topics,
      'coverMediaId': coverMediaId,
    };
    if (circleId > 0) body['circleId'] = circleId;
    final data = await ApiClient.post('/article/$id/revise', body);
    return ArticleDetail.fromJson(data ?? const {});
  }

  /// 放弃发布：文章转 abandoned，已传的媒体留着。
  static Future<void> abandon(int id) async {
    await ApiClient.post('/article/$id/abandon', const {});
  }

  /// 软删除：只改状态，COS 文件不动。
  static Future<void> delete(int id) async {
    await ApiClient.post('/article/$id/delete', const {});
  }

  /// 直传 COS，带回上传进度。
  ///
  /// 用 dart:io 的 HttpClient 而不是 http 包：只有它能边写流边统计已发字节，
  /// http 包要等整个 body 写完才返回，拿不到过程进度。
  ///
  /// 刻意不走 ApiClient：它会挂 `Authorization: Bearer`，
  /// 而 COS 校验的是 URL 里的 q-signature，多一个鉴权头只会添乱。
  static Future<void> putFile(
    MediaTicket ticket,
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.putUrl(Uri.parse(ticket.putUrl));
      ticket.headers.forEach(req.headers.set);

      final total = await file.length();
      req.contentLength = total;

      var sent = 0;
      final stream = file.openRead().transform(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (data, sink) {
            sent += data.length;
            if (total > 0) {
              onProgress?.call((sent / total).clamp(0.0, 1.0));
            }
            sink.add(data);
          },
        ),
      );

      await req.addStream(stream);
      final res = await req.close();

      if (res.statusCode != 200 && res.statusCode != 204) {
        await res.drain<void>();
        throw ApiException(
          'COS_PUT_FAILED',
          '文件上传失败（${res.statusCode}），请重试',
          res.statusCode,
        );
      }
      await res.drain<void>();
    } on SocketException {
      throw ApiException('NETWORK', '网络连接失败，请检查网络后重试', 0);
    } finally {
      client.close(force: true);
    }
  }
}
