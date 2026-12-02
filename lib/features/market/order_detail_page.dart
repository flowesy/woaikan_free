import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../widgets/app_toast.dart';
import '../auth/auth_store.dart';
import 'market_api.dart';

/// 订单详情。
///
/// 全程只有两个「钱会动」的按钮：买家点「确认收货」钱转卖家、
/// 卖家点「我已处理」开始 7 天倒计时。文案必须让用户看懂这一点，
/// 否则「我点了确认，钱怎么还没退」会变成客服的日常。
class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage({super.key, required this.id});

  final int id;

  static Route<void> route(int id) =>
      MaterialPageRoute<void>(builder: (_) => OrderDetailPage(id: id));

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  MarketOrder? _o;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final o = await MarketApi.order(widget.id);
      if (!mounted) return;
      setState(() => _o = o);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '订单不存在或无权查看');
    }
  }

  bool get _isSeller => AuthStore.instance.user?.id == _o?.sellerId;

  @override
  Widget build(BuildContext context) {
    final o = _o;
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text('订单详情', style: TextStyle(fontSize: 15)),
        centerTitle: true,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
        ),
      ),
      body: o == null
          ? Center(
              child: _error == null
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_error!,
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
              children: [
                _statusCard(o),
                _goods(o),
                _info(o),
                if (!o.isVirtual && o.addrDetail.isNotEmpty) _address(o),
                _actions(o),
              ],
            ),
    );
  }

  Widget _statusCard(MarketOrder o) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0EDF8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(o.statusText(_isSeller),
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryDark)),
          const SizedBox(height: 5),
          Text(_statusDesc(o),
              style: const TextStyle(
                  fontSize: 12, height: 1.55, color: AppColors.primaryDark)),
        ],
      ),
    );
  }

  String _statusDesc(MarketOrder o) {
    switch (o.status) {
      case 'paid':
        return _isSeller
            ? '买家已付 ${o.totalPoints} 爱看点，平台托管中。交付后点下面「我已处理」。'
            : '爱看点已由平台托管，等卖家处理。${o.isVirtual ? '卖家会通过私信发给你。' : '卖家会联系你发货。'}';
      case 'processing':
        return _isSeller
            ? '等买家确认收货，${_daysLeft(o)} 天后自动确认，届时 ${o.sellerPoints} 爱看点到账。'
            : '收到后点「确认收货」。确认后 ${o.totalPoints} 爱看点才会转给卖家。';
      case 'done':
        return '交易完成，${o.sellerPoints} 爱看点已转给卖家（已扣平台服务费）。';
      case 'cancelled':
        return '订单已取消，${o.totalPoints} 爱看点已原路退回买家。';
      case 'refunding':
        return '退款申请已提交，管理员处理中。爱看点仍在平台托管。';
      case 'refunded':
        return '退款完成，${o.totalPoints} 爱看点已原路退回买家。';
    }
    return '';
  }

  String _daysLeft(MarketOrder o) {
    if (o.autoConfirmAt.isEmpty) return '7';
    final at = DateTime.tryParse(o.autoConfirmAt);
    if (at == null) return '7';
    final d = at.difference(DateTime.now()).inDays + 1;
    return d < 1 ? '1' : '$d';
  }

  Widget _goods(MarketOrder o) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 62,
              height: 62,
              child: o.coverUrl.isEmpty
                  ? Container(color: AppColors.settingsCard)
                  : Image.network(o.coverUrl, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, height: 1.35)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('${o.unitPoints}',
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary)),
                    Text(' ${BrandConfig.pointsShort}',
                        style: const TextStyle(fontSize: 10, color: AppColors.goldOnSoftSub)),
                    const Spacer(),
                    Text('×${o.quantity}',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _info(MarketOrder o) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          _row('订单号', o.orderNo),
          _row('买家', o.buyerName.isEmpty ? '已注销' : o.buyerName),
          _row('卖家', o.sellerName.isEmpty ? '已注销' : o.sellerName),
          _row('商品合计', '${o.totalPoints} ${BrandConfig.pointsShort}'),
          if (_isSeller) _row('平台服务费', '${o.feePoints} ${BrandConfig.pointsShort}'),
          _row('资金', o.escrowText),
          _row('下单时间', _fmt(o.createdAt)),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }

  Widget _address(MarketOrder o) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${o.addrName}  ${o.addrPhone}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
          const SizedBox(height: 4),
          Text(o.addrDetail,
              style: const TextStyle(
                  fontSize: 12, height: 1.5, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  Widget _actions(MarketOrder o) {
    final buttons = <Widget>[];
    if (_isSeller) {
      if (o.status == 'paid') {
        buttons.add(_primary('我已处理', () => _run(() => MarketApi.handle(o.id))));
      }
    } else {
      if (o.status == 'processing') {
        buttons.add(_primary('确认收货', () {
          _confirmDialog(o);
        }));
      }
      if (o.status == 'paid') {
        buttons.add(_ghost('取消订单', () => _run(() => MarketApi.cancel(o.id))));
      }
      if (o.status == 'paid' || o.status == 'processing') {
        buttons.add(_ghost('申请退款', () => _refundDialog(o)));
      }
    }
    if (buttons.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 6, 20, 0),
        child: Text('遇到纠纷请联系管理员处理。',
            style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Column(children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: buttons[i]),
        ],
        const SizedBox(height: 8),
        const Text('遇到纠纷请联系管理员处理。',
            style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
      ]),
    );
  }

  Widget _primary(String label, VoidCallback onTap) {
    return ElevatedButton(
      onPressed: _busy ? null : onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        padding: const EdgeInsets.symmetric(vertical: 13),
      ),
      child: Text(label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
    );
  }

  Widget _ghost(String label, VoidCallback onTap) {
    return OutlinedButton(
      onPressed: _busy ? null : onTap,
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        padding: const EdgeInsets.symmetric(vertical: 12),
        side: const BorderSide(color: AppColors.divider),
      ),
      child: Text(label,
          style: const TextStyle(fontSize: 14, color: AppColors.textPrimary)),
    );
  }

  Future<void> _confirmDialog(MarketOrder o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('确认收货'),
        content: Text('确认后 ${o.totalPoints} 爱看点会立即转给卖家，且不能撤回。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('再等等')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认')),
        ],
      ),
    );
    if (ok == true) await _run(() => MarketApi.confirm(o.id));
  }

  Future<void> _refundDialog(MarketOrder o) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('申请退款'),
        content: TextField(
          controller: ctrl,
          maxLength: 100,
          decoration: const InputDecoration(hintText: '说明原因，便于管理员判断'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('提交')),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => MarketApi.applyRefund(o.id, ctrl.text.trim()));
    }
    ctrl.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
      if (!mounted) return;
      setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '操作失败，请稍后再试');
    }
  }

  String _fmt(String s) {
    if (s.isEmpty) return '—';
    return s.replaceFirst('T', ' ').substring(0, s.length >= 16 ? 16 : s.length);
  }
}
