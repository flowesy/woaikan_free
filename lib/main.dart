import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/app_signals.dart';
import 'core/app_update.dart';
import 'core/avatar_cache.dart';
import 'core/circle_asset_cache.dart';
import 'core/deep_links.dart';
import 'core/image_disk_cache.dart';
import 'core/profile_cover_cache.dart';
import 'features/auth/auth_store.dart';
import 'features/legal/legal_store.dart';

/// 启动流程：定缓存目录 → 恢复登录态 → 首帧前读盘 → 建 UI。
///
/// 顺序不能反。先建 UI 再恢复的话，已登录用户会先看到「未登录」闪一下；
/// 头像也一样，loadFromDisk 必须在 runApp 之前完成，首帧就有图。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 目录放 files/avatar/ 而不是 cacheDir：用户清缓存是第一反应，
  // 头像不该跟着一起没（详见 04-设计规范/02-头像缓存策略.md）。
  await AvatarCache.instance.prepare();
  // 图片缓存目录也要在首帧前建好，否则离线冷启动读不到盘上的封面。
  await ImageDiskCache.instance.prepare();
  // 商品图单独一个目录，首帧前建好，离线时列表能直接读盘上的封面。
  await ImageDiskCache.products.prepare();
  // 圈子图标走独立目录（files/circle/），同理：进广场前要能同步查到盘上的图，
  // 否则第一帧会先画一排首字色块再换成真图标，就是「闪一下」。
  await CircleAssetCache.instance.prepare();
  // 个人主页背景图同样独立目录（files/cover/）：首帧前建好目录，
  // 进个人主页时才能同步查到盘上的图，不先闪一下网络图。
  await ProfileCoverCache.instance.prepare();

  await AuthStore.instance.bootstrap();

  // 协议同意状态必须**在首帧之前**读到：晚一步就会先渲染首页再弹卡片，
  // 出现一帧「没同意也能看到内容」的空窗。读不到时按未同意处理。
  await LegalStore.bootstrap();
  legalAccepted.value = LegalStore.accepted;

  // 深链：`aikan://invite/{code}` / `https://share.example.com/i/{code}`。
  // 只把码落盘，不发请求；未同意协议也不影响（本地读写）。
  await DeepLinks.init();

  // 待更新版本号要在首帧前灌进全局信号：晚一步，「我的」齿轮和
  // 设置页的「关于我爱看」会先画成没有红点，等 IO 回来再亮，像闪了一下。
  await AppUpdate.bootstrap();

  final user = AuthStore.instance.user;
  if (user != null) {
    AvatarCache.instance.bind(user.id);
    await AvatarCache.instance.loadFromDisk(user.avatarUrl);
    // warm / sync 会发 HTTPS 请求，未同意协议前一条都不许发（合规硬要求）。
    // 同意之后由 app.dart 的 _onLegalAccepted 补上这一次预热，
    // 覆盖「已登录的老用户升级到带闸门的版本」这种情况。
    if (LegalStore.accepted) {
      // 冷启动属于「每次新登录重新取链接」的口径：URL 没变 warm 会同步短路，
      // 不发请求；链接变了才去下载，且不等它，不拖慢启动。
      unawaited(AvatarCache.instance.warm(user.avatarUrl));
      // 背景图：URL 没变就是本地文件，sync 会立刻返回；变了才去下。
      if (user.coverUrl.isNotEmpty) {
        unawaited(ProfileCoverCache.instance.sync(user.coverUrl));
      }
    }
  }

  runApp(const WoaiKanApp());
}
