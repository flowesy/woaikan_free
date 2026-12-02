import 'storage_page.dart';
import 'package:flutter/material.dart';

import '../../api_config.dart';
import '../../app/theme.dart';
import '../../core/app_update.dart';
import '../../core/circle_asset_cache.dart';
import '../../core/image_disk_cache.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/update_dot.dart';
import '../../widgets/user_avatar.dart';
import '../article/parse/parse_downloader.dart';
import '../auth/auth_models.dart';
import '../auth/auth_store.dart';
import '../market/address_page.dart';
import 'about_page.dart';
import 'blacklist_page.dart';
import 'edit_profile_page.dart';
import 'notify_page.dart';
import 'security_page.dart';
import 'settings_widgets.dart';
import '../profile/support_page.dart';

/// 设置 · 一级页。
///
/// 只放「大功能」入口，一屏 7 行放得下：
/// 账号卡 / 账号与安全 / 消息通知 / 黑名单 / 存储空间 / 清除解析缓存 /
/// 帮助与客服 / 关于我爱看 / 退出登录。
///
/// 任何小功能（手机号、邮箱、QQ、开关项）都不许直接摊在这一页——
/// 上一版把所有东西铺成一长条，用户要滑三屏才能找到「退出登录」。
///
/// 2026-11-26 删掉了「隐私设置」与「通用设置」两个整页：
/// 前者三项（私密账号 / 关闭评论区 / 已屏蔽列表）全无后端支持，
/// 后者四项（外观 / 自动播放 / 图片质量 / 清理缓存）三项是空壳、
/// 一项与「存储空间」重复。空壳入口比没有入口更糟：用户点进去以为坏了。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const SettingsPage());

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthStore.instance,
      builder: (context, _) {
        final user = AuthStore.instance.user;
        if (user == null) {
          // 退出登录或注销成功后的那一帧会走到这里，直接关掉页面
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).maybePop();
          });
          return const SizedBox.shrink();
        }
        return SettingsScaffold(
          title: '设置',
          children: [
            _accountCard(context, user),
            SettingsCard(
              children: [
                SettingsRow(
                  icon: Icons.shield_outlined,
                  label: '账号与安全',
                  onTap: () => Navigator.of(context).push(SecurityPage.route()),
                ),
                SettingsRow(
                  icon: Icons.notifications_none,
                  label: '消息通知',
                  onTap: () => Navigator.of(context).push(NotifyPage.route()),
                ),
                SettingsRow(
                  icon: Icons.block_outlined,
                  label: '黑名单',
                  onTap: () =>
                      Navigator.of(context).push(BlacklistPage.route()),
                ),
                SettingsRow(
                  icon: Icons.location_on_outlined,
                  label: '收货地址',
                  onTap: () =>
                      Navigator.of(context).push(AddressListPage.route()),
                ),
              ],
            ),
            SettingsCard(
              children: [
                const ClearCacheRow(),
                const ClearParseCacheRow(),
                SettingsRow(
                  icon: Icons.help_outline,
                  label: '帮助与客服',
                  // 内容不重做：我的页底部那一条进的是同一个页面。
                  // 设置页是「我想找客服」的第一直觉位置，删掉反而不合理。
                  onTap: () =>
                      Navigator.of(context).push(SupportPage.route()),
                ),
                // 这一行是「三处红点」的中间一级：有新版本就点一滴红，
                // 让用户不必点进关于页才知道后台发了新包。
                ValueListenableBuilder<String>(
                  valueListenable: AppUpdate.pending,
                  builder: (context, pending, _) => SettingsRow(
                    icon: Icons.info_outline,
                    label: '关于我爱看',
                    value: 'v${ApiConfig.versionLabel}',
                    trailing: pending.isEmpty ? null : const UpdateDot(),
                    onTap: () => Navigator.of(context).push(AboutPage.route()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SettingsTextButton(
              label: '退出登录',
              onTap: () => _confirmLogout(context),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                '我爱看 v${ApiConfig.versionLabel}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 账号卡：头像 + 昵称 + 会员码 + 编辑。
  ///
  /// 会员码原样显示（后台设定的数字不补零），靓号只根据 isVanity 加一个角标，
  /// 不做任何号码段判断。
  Widget _accountCard(BuildContext context, AppUser user) {
    final name = user.nickname.isEmpty ? '—' : user.nickname;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.settingsCard,
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(EditProfilePage.route()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            children: [
              UserAvatar(
                size: 44,
                url: user.avatarUrl,
                fallbackText: name.characters.first,
                gradient: AppColors.brandGradient,
                fontSize: 17,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (user.isVanity) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.gold,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '靓号',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.goldInk,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '会员码 ${user.memberCodeLabel}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Text(
                '编辑',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: Color(0xFFC4C4C4),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showAppConfirm(
      context,
      title: '退出登录',
      message: '退出后需要重新登录才能发帖、私信。',
      confirmText: '退出',
      icon: Icons.logout_rounded,
    );
    if (ok) {
      await AuthStore.instance.logout();
    }
  }
}

/// 「存储空间」这一行（入口）。
///
/// 行上只显示合计与张数，**逐项清理在跳转过去的存储空间页里**
/// （2026-11-21 起就是跳转，2026-11-28 统一了行上的统计口径：
/// 用 `StoragePage.imageGroupBytes()`，与目标页的图片组六项完全一致——
/// 此前这里只算 img/circle/feed 三个目录，两页数字对不上）。
///
/// 缓存都放在 `files/` 下（不是 cacheDir），**App 退出、系统清缓存
/// 都不会动它们** —— 这是「没网也能看上次的内容」的前提，
/// 代价就是必须有这个手动出口，否则缓存只进不出。
class ClearCacheRow extends StatefulWidget {
  const ClearCacheRow({super.key});

  @override
  State<ClearCacheRow> createState() => _ClearCacheRowState();
}

class _ClearCacheRowState extends State<ClearCacheRow> {
  int _imageBytes = -1;
  int _imageCount = 0;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    // 口径与存储空间页完全一致（StoragePage.imageGroupBytes）：图片组六项。
    // 2026-11-28 前这里只算 img/circle/feed 三个目录，与跳转目标页显示的
    // 合计对不上，用户会以为清错了地方。张数只算四个有 count 的图片缓存。
    final r = await Future.wait([
      StoragePage.imageGroupBytes(),
      ImageDiskCache.instance.count(),
      ImageDiskCache.chat.count(),
      ImageDiskCache.products.count(),
      CircleAssetCache.instance.count(),
    ]);
    if (!mounted) return;
    setState(() {
      _imageBytes = r[0];
      _imageCount = r[1] + r[2] + r[3] + r[4];
    });
  }

  String get _label {
    if (_imageBytes < 0) return '';
    final total = _imageBytes;
    if (total <= 0) return '空';
    // 张数只算图片：一眼能看出「预热有没有真的写进去」，
    // 光看体积的话几 KB 和没有缓存很难区分。
    return '${_fmtSize(total)} · $_imageCount 张';
  }

  Future<void> _clear() async {
    // 2026-11-21：原来是一个底部弹层只能「全部清除」，
    // 改成独立的存储空间页，可以逐项清理，也能单独清聊天记录。
    await Navigator.of(context).push(StoragePage.route());
    if (!mounted) return;
    await _measure();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: Icons.cleaning_services_outlined,
      // 2026-11-21：原来叫「清除缓存」，点进去页内标题却是「存储空间」，
      // 两处名字不一致，用户以为点错了。统一成「存储空间」。
      label: '存储空间',
      value: _label.isEmpty ? null : _label,
      onTap: _clear,
    );
  }
}

class ClearParseCacheRow extends StatefulWidget {
  const ClearParseCacheRow({super.key});

  @override
  State<ClearParseCacheRow> createState() => _ClearParseCacheRowState();
}

class _ClearParseCacheRowState extends State<ClearParseCacheRow> {
  bool _clearing = false;
  int _count = -1;
  int _bytes = 0;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final stats = await ParseDownloader.stats();
    if (!mounted) return;
    setState(() {
      _count = stats.$1;
      _bytes = stats.$2;
    });
  }

  String get _label {
    if (_clearing) return '清理中…';
    if (_count < 0) return '';
    if (_count == 0) return '空';
    final size = _bytes < 1024 * 1024
        ? '${(_bytes / 1024).ceil()} KB'
        : '${(_bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    return '$_count 个 · $size';
  }

  Future<void> _clear() async {
    if (_clearing) return;
    final count = _count;
    final size = _bytes;
    final ok = await showAppConfirm(
      context,
      title: '清除解析缓存',
      message: count <= 0
          ? '目前没有解析缓存。只会删除「发布解析」下载的文件，不影响手机里的其他内容。'
          : '会删除 $count 个「发布解析」下载的文件，共 ${_fmtSize(size)}。'
              '删除后需要重新解析才能再次发布，已保存到相册的不受影响。',
      confirmText: '清除',
      icon: Icons.cleaning_services_outlined,
    );
    if (!ok || !mounted) return;

    setState(() => _clearing = true);
    await ParseDownloader.clear();
    await _measure();
    if (!mounted) return;
    setState(() => _clearing = false);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: Icons.link_off_outlined,
      label: '清除解析缓存',
      value: _label.isEmpty ? null : _label,
      onTap: _clear,
    );
  }
}


/// 统一的体积显示。原来这段在已删掉的底部弹层里，现在提到文件级。
String _fmtSize(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
