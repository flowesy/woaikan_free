import 'package:flutter/foundation.dart';

/// 信息流的「有新内容了」信号，按内容类型分成两条。
///
/// 为什么需要它：首页和广场视频页都在 `IndexedStack` 里，切 tab 不销毁、
/// 压上发布页也不销毁，它们只在 `initState` 里拉一次数据。
/// 而发布页是从**主框架**的「+」打开的，主框架拿不到这些页面的 State，
/// 页面也收不到「发完了」这个事实 —— 于是发完回去看到的是旧列表，
/// 必须大退重进才刷新（2026-11-16 的问题，图文和视频都中过）。
///
/// 为什么分成两条而不是一条：首页只看图文、广场只看视频。
/// 合成一条的话，发一条视频会让首页白白重拉一次（还滚回顶部），
/// 用户正看到一半的图文流被莫名打断。
final ValueNotifier<int> homeFeedTick = ValueNotifier<int>(0);
final ValueNotifier<int> videoFeedTick = ValueNotifier<int>(0);

/// 通知某一条流重新拉一次第一页。
///
/// [type] 用 `article_type` 的值：`image_text` / `video`。
void pokeFeed(String type) {
  if (type == 'video') {
    videoFeedTick.value++;
  } else {
    homeFeedTick.value++;
  }
}

/// 只刷首页。保留这个名字是因为它读起来就是「戳一下首页」，
/// 调用处一看就知道影响面。
void pokeHomeFeed() => homeFeedTick.value++;
