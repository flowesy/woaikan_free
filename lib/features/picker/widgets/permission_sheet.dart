import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// 权限说明框的结果。
///
/// 2026-11-18 起只剩「去授权」一条路：需求方要求发布图文与视频
/// **强制使用相册权限**，被拒就引导去设置，不允许出现
/// 「不弹权限也能选」的绕道 —— 系统文件选择器那条已从所有入口摘掉。
enum PermissionChoice { grant }

/// 申请读相册权限前，先弹我们自己的说明。
///
/// 为什么不直接怼系统框：一进页面就弹权限、说不清要干什么，
/// 用户十有八九点拒绝，而且拒绝过一次之后系统框不会再弹。
/// 先讲清用途，通过率反而高。
///
/// 形状是**居中卡片**而不是底部抽屉：底部抽屉太像系统弹窗，
/// 用户会下意识当成「必须同意」。
///
/// [video] 只影响文案与图标：选图说「照片」，选视频说「视频」，
/// 这样系统弹出来的那条权限也正好对得上用户在做什么。
Future<PermissionChoice?> showPermissionSheet(
  BuildContext context, {
  bool video = false,
}) {
  return showDialog<PermissionChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                video
                    ? Icons.video_library_outlined
                    : Icons.photo_library_outlined,
                size: 25,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              video ? '读取本机视频' : '按相册找照片',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              video
                  ? '发布视频需要读取本机视频，这样你才能按文件夹挑片子。'
                      '视频只在你选中后才会读取，不会上传你没有选中的任何内容。'
                  : '为了让你按文件夹快速找到图片，需要读取本机相册。'
                      '图片只在本机读取，不会上传你没有选中的任何照片。',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.7,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(PermissionChoice.grant),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '去授权',
                  style: TextStyle(fontSize: 14, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 36,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  '算了',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 权限被系统拒绝之后的兜底：只有「去设置」和「算了」两个出口。
///
/// 系统权限只能弹一次，第二次必须用户自己去设置里改。
/// 所以这里不再给「换个方式选」的选项 —— 换了就绕开了权限，
/// 而这条产品线要求必须拿到权限。
enum DeniedChoice { openSettings }

Future<DeniedChoice?> showDeniedSheet(
  BuildContext context, {
  bool video = false,
}) {
  return showDialog<DeniedChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '没有相册权限',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              video
                  ? '发布视频需要读取本机视频。请到系统设置里允许'
                      '「照片和视频」权限，回来就能按文件夹挑片子。'
                  : '发布图文需要读取本机相册。请到系统设置里允许'
                      '「照片和视频」权限，回来就能按文件夹选图。',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.7,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(DeniedChoice.openSettings),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '去设置',
                  style: TextStyle(fontSize: 14, color: Colors.white),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                '算了',
                style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
