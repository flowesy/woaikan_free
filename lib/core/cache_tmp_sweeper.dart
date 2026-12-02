import 'dart:io';

/// 缓存目录的 `.tmp` 残留清扫。
///
/// **问题**：`files/` 下六个缓存目录（img / chat_img / product / circle /
/// cover / feed，外加 avatar）都靠「先写 `.tmp` 再 rename」保证原子性，
/// 但进程恰好死在 write 与 rename 之间的 `.tmp` 会永久残留——
/// 各目录的 prune / 统计 / syncTo 全部只认正式后缀（.img / .bin / .json），
/// 没有任何机制回头看这些半成品。2026-11-28 审查发现的 Bug（M83）。
///
/// **规则**：mtime 超过 [maxAge] 的 `.tmp` 一律删除。正常写入的 `.tmp`
/// 生命周期只有几秒，1 小时是极保守的线——不会误删正在写的文件。
///
/// 接入点（每个缓存类在已有的维护路径上各调一行，不建后台任务）：
/// `ImageDiskCache.prune`（img/chat_img/product 三目录共用一次实现）、
/// `CircleAssetCache.syncTo`、`ProfileCoverCache.sync`、
/// `FeedSnapshot.write`、`AvatarCache._download`。
/// 存储空间页的「逐项清理」走 `_clearDir` 删全目录，本来就能带走 tmp。
class CacheTmpSweeper {
  CacheTmpSweeper._();

  static const Duration maxAge = Duration(hours: 1);

  /// 删 [dir] 下 mtime 超过 [maxAge] 的 `.tmp`，返回删除个数（只用于日志）。
  ///
  /// 任何异常都吞掉：清扫失败不应影响这次写入/淘汰的主流程。
  static Future<int> sweep(Directory dir) async {
    var n = 0;
    try {
      final cutoff = DateTime.now().subtract(maxAge);
      for (final e in dir.listSync()) {
        if (e is! File) continue;
        if (!e.path.endsWith('.tmp')) continue;
        try {
          if (e.lastModifiedSync().isAfter(cutoff)) continue;
          await e.delete();
          n++;
        } catch (_) {}
      }
    } catch (_) {}
    return n;
  }
}
