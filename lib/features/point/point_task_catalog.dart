import 'package:flutter/material.dart';

/// 任务 code → 客户端显示名与图标。
///
/// 为什么名称不跟接口下发：后端一旦存中文，换品牌或换语言就得改库、改接口。
/// 现在的分工是「后端只给 code，客户端查表翻译」，加一条新任务只需在这里
/// 补一行，后端把 code 打开即可。
///
/// **查不到就跳过**：后端上线了新任务、App 还是旧版时，`metaOf` 返回 null，
/// 那条任务不显示，但页面照常工作，不会因为一个陌生 code 崩掉。
class PointTaskMeta {
  const PointTaskMeta({required this.name, required this.icon});

  final String name;
  final IconData icon;
}

const Map<String, PointTaskMeta> kPointTaskCatalog = {
  'publish_article': PointTaskMeta(
    name: '发布图文帖',
    icon: Icons.article_outlined,
  ),
  'publish_video': PointTaskMeta(
    name: '发布视频',
    icon: Icons.smart_display_outlined,
  ),
  'publish_comment': PointTaskMeta(
    name: '评论互动',
    icon: Icons.mode_comment_outlined,
  ),
  'follow_user': PointTaskMeta(
    name: '关注新朋友',
    icon: Icons.person_add_alt_1_outlined,
  ),

  // 以下为服务端已预留、默认未开启的任务。补在这里是为了将来打开开关时
  // 老版本 App 也能正确显示，不必等发版。
  'share_article': PointTaskMeta(
    name: '分享帖子',
    icon: Icons.share_outlined,
  ),
  'like_article': PointTaskMeta(
    name: '点赞帖子',
    icon: Icons.favorite_border,
  ),
  'watch_video': PointTaskMeta(
    name: '观看视频',
    icon: Icons.play_circle_outline,
  ),
  'complete_profile': PointTaskMeta(
    name: '完善个人资料',
    icon: Icons.badge_outlined,
  ),
  'set_avatar': PointTaskMeta(
    name: '设置头像',
    icon: Icons.account_circle_outlined,
  ),
  'invite_user': PointTaskMeta(
    name: '邀请好友注册',
    icon: Icons.group_add_outlined,
  ),
};

/// 查一条任务的显示信息。未知 code 返回 null，调用方跳过即可。
PointTaskMeta? metaOf(String code) => kPointTaskCatalog[code];

/// 流水原因 → 中文说明。同样由客户端翻译，服务端只存 code。
String reasonText(String code) {
  switch (code) {
    case 'sign_in':
      return '每日签到';
    case 'exchange_item':
      return '兑换商品';
    case 'admin_adjust':
      return '人工调整';
    // 商城：订单号在 note 里（服务端写入时定型），这里只负责原因名。
    case 'order_income':
      return '售卖商品';
    case 'refund_order':
      return '订单退款';
    case 'withdraw':
      return '提现申请';
    case 'withdraw_reject':
      return '提现退回';
  }
  final meta = kPointTaskCatalog[code];
  if (meta != null) return meta.name;
  return '爱看点变动';
}

/// 流水行的图标。签到单独一个，因为它不在任务表里。
IconData reasonIcon(String code) {
  if (code == 'sign_in') return Icons.event_available_outlined;
  if (code == 'exchange_item') return Icons.redeem_outlined;
  if (code == 'admin_adjust') return Icons.tune_outlined;
  if (code == 'order_income') return Icons.storefront_outlined;
  if (code == 'refund_order') return Icons.assignment_return_outlined;
  if (code == 'withdraw' || code == 'withdraw_reject') {
    return Icons.account_balance_wallet_outlined;
  }
  return kPointTaskCatalog[code]?.icon ?? Icons.circle_outlined;
}
