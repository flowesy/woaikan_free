import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/album_media.dart';
import 'album_picker_page.dart';
import 'avatar_crop_page.dart';
import 'widgets/permission_sheet.dart';

/// 选图 / 选视频的唯一入口：权限 → 页面 →（头像才）裁剪。
///
/// 调用方只跟这个类打交道，不需要知道权限三态、降级链、裁剪页的存在。
///
/// **2026-11-18 定案（需求方要求，已覆盖 11-15 的旧口径）**：
/// 发布图文和发布视频都**强制使用相册权限**。权限被系统拒绝时，
/// 只给「去设置里打开」这一条路，不再提供「用系统文件选择器」的绕道 ——
/// 那条路不弹任何权限，选出来的东西却和相册页完全不是一个体验。
///
/// 旧口径是「一次权限都不给，选图照样能用」。这个保证已经作废：
/// 现在的行为是「不给权限就用不了，但会明确告诉你去哪里打开」。
class AlbumPicker {
  AlbumPicker._();

  /// 换头像：选一张图 → 1:1 裁剪 → 返回 PNG 字节。
  static Future<PickedImage?> pickAvatar(BuildContext context) async {
    final access = await _ensureImageAccess(context);
    if (access == null || !context.mounted) return null;

    final picked = await Navigator.of(context)
        .push<PickedImage>(AlbumPickerPage.route(access: access));
    if (picked == null || !context.mounted) return null;
    return Navigator.of(context)
        .push<PickedImage>(AvatarCropPage.route(source: picked));
  }

  /// 单张正文图片 / 视频封面：选一张 → **原样返回，不进裁剪页**。
  ///
  /// 需求方定的：头像允许 App 侧裁剪，正文图片不允许裁剪。
  static Future<PickedImage?> pickImage(BuildContext context) async {
    final access = await _ensureImageAccess(context);
    if (access == null || !context.mounted) return null;
    return Navigator.of(context)
        .push<PickedImage>(AlbumPickerPage.route(access: access));
  }

  /// 正文图片（发图文用）：选 1~9 张 → **原样返回，不进裁剪页**。
  ///
  /// 返回的是 [ImageSource]（取件单）而不是字节 —— 9 张原图全读进内存会 OOM。
  static Future<List<ImageSource>> pickImages(
    BuildContext context, {
    int maxCount = 9,
  }) async {
    final access = await _ensureImageAccess(context);
    if (access == null || !context.mounted) return const [];
    final picked = await Navigator.of(context).push<List<ImageSource>>(
      AlbumPickerPage.multiRoute(access: access, maxCount: maxCount),
    );
    return picked ?? const [];
  }

  /// 选一段视频（发视频用）：权限 → 相册页（视频模式）→ `content://` 地址。
  ///
  /// 返回 uri 而不是字节：200MB 的视频读进内存会 OOM，
  /// uri 交给原生通道流式上传，和以前 SAF 拿到的东西是同一种地址。
  static Future<PickedVideoAsset?> pickVideo(BuildContext context) async {
    final access = await _ensureVideoAccess(context);
    if (access == null || !context.mounted) return null;

    final asset = await Navigator.of(context)
        .push<AssetEntity>(AlbumPickerPage.videoRoute(access: access));
    if (asset == null) return null;
    return AlbumMedia.fromVideoAsset(asset);
  }

  // ---- 权限三态到「可用 access」的收敛 ----

  static Future<AlbumAccess?> _ensureImageAccess(BuildContext context) async {
    final access = await AlbumMedia.currentAccess();
    if (!context.mounted) return null;
    if (access != AlbumAccess.denied) return access;
    return _requestAccess(context, video: false);
  }

  static Future<AlbumAccess?> _ensureVideoAccess(BuildContext context) async {
    final access =
        await AlbumMedia.currentAccess(kind: AssetType.video);
    if (!context.mounted) return null;
    if (access != AlbumAccess.denied) return access;
    return _requestAccess(context, video: true);
  }

  /// 没授权：先弹自己的说明 → 再弹系统框 → 还被拒就引导去设置。
  ///
  /// 返回可用的 access；返回 null 表示这次放弃（用户点了「算了」，
  /// 或者去了设置但还没回来）。调用方拿到 null 就安静地结束，不要 toast ——
  /// 用户刚刚自己做的选择，再弹一句话是多余的。
  static Future<AlbumAccess?> _requestAccess(
    BuildContext context, {
    required bool video,
  }) async {
    final choice = await showPermissionSheet(context, video: video);
    if (choice == null || !context.mounted) return null;

    final access = await AlbumMedia.requestAccess(
      kind: video ? AssetType.video : AssetType.image,
    );
    if (!context.mounted) return null;
    if (access != AlbumAccess.denied) return access;

    // 系统框只能弹一次，第二次必须用户自己去设置里改。
    final fallback = await showDeniedSheet(context, video: video);
    if (fallback == DeniedChoice.openSettings) {
      await AlbumMedia.openSettings();
    }
    return null;
  }
}
