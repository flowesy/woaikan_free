import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../core/image_disk_cache.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../../widgets/disk_image.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';
import '../point/point_api.dart';
import '../profile/profile_detail_page.dart';
import '../profile/support_page.dart';
import 'address_page.dart';
import 'market_api.dart';
import 'order_detail_page.dart';

/// 商品详情 + 下单。
///
/// 下单不做购物车：一次一件，选数量、确认地址、扣爱看点就结束。
/// 钱在买家点「确认收货」前由平台托管，所以这里只说「兑换」，
/// 不说「支付」——没有第三方收银台，说支付会让用户以为要跳出去付钱。
class ProductDetailPage extends StatefulWidget {
  const ProductDetailPage({super.key, required this.id});

  final int id;

  static Route<void> route(int id) =>
      MaterialPageRoute<void>(builder: (_) => ProductDetailPage(id: id));

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  MarketProduct? _p;
  bool _loading = true;
  String? _error;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await MarketApi.detail(widget.id);
      if (!mounted) return;
      setState(() {
        _p = p;
        _loading = false;
      });
      final urls = p.images.isEmpty
          ? [p.coverUrl]
          : p.images.map((e) => e.url).toList();
      unawaited(ImageDiskCache.products.warm(urls));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '商品不存在或已下架';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      backgroundColor: AppColors.page,
      body: p == null ? _placeholder() : _content(p),
      bottomNavigationBar: p == null ? null : _bottomBar(p),
    );
  }

  Widget _placeholder() {
    return SafeArea(
      child: Stack(
        children: [
          Positioned(
            left: 4,
            top: 4,
            child: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            ),
          ),
          Center(
            child: _loading
                ? const SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_error ?? '',
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ),
        ],
      ),
    );
  }

  Widget _content(MarketProduct p) {
    final imgs = p.images.isEmpty
        ? [MarketImage(url: p.coverUrl, width: p.coverWidth, height: p.coverHeight)]
        : p.images;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Stack(
            children: [
              SizedBox(
                height: MediaQuery.of(context).size.width,
                child: PageView.builder(
                  itemCount: imgs.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (_, i) => imgs[i].url.isEmpty
                      ? Container(color: AppColors.settingsCard)
                      : AppImage(
                          url: imgs[i].url,
                          fit: BoxFit.cover,
                          diskCache: ImageDiskCache.products.cachedFileSync,
                        ),
                ),
              ),
              Positioned(
                left: 4,
                top: MediaQuery.of(context).padding.top + 4,
                child: _circleButton(Icons.arrow_back_ios_new, () {
                  Navigator.of(context).maybePop();
                }),
              ),
              if (imgs.length > 1)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('${_page + 1}/${imgs.length}',
                        style: const TextStyle(fontSize: 11, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(child: _priceBlock(p)),
        SliverToBoxAdapter(child: _sellerRow(p)),
        SliverToBoxAdapter(child: _facts(p)),
        if (p.description.isNotEmpty)
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('商品描述',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 8),
                  Text(p.description,
                      style: const TextStyle(
                          fontSize: 13, height: 1.7, color: AppColors.textPrimary)),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
            child: Text(
              p.isVirtual
                  ? '虚拟商品：卖家下单后通过私信发给你，不需要地址。'
                  : '平台不经手物流：下单后卖家会通过私信联系你发货。收到后点「确认收货」，爱看点才会转给卖家。',
              style: const TextStyle(
                  fontSize: 12, height: 1.6, color: AppColors.textSecondary),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 20)),
      ],
    );
  }

  Widget _circleButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 15, color: AppColors.textPrimary),
      ),
    );
  }

  Widget _priceBlock(MarketProduct p) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${p.pricePoints}',
                  style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary)),
              const SizedBox(width: 3),
              Text(BrandConfig.pointsName,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.goldOnSoftSub)),
              if (p.originPoints > p.pricePoints) ...[
                const SizedBox(width: 8),
                Text('${p.originPoints}',
                    style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textTertiary,
                        decoration: TextDecoration.lineThrough)),
              ],
              const Spacer(),
              Text('已兑 ${p.soldCount}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          Text(p.title,
              style: const TextStyle(
                  fontSize: 15.5, height: 1.45, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _sellerRow(MarketProduct p) {
    return GestureDetector(
      onTap: () => Navigator.of(context).push(ProfileDetailPage.route(p.sellerId)),
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Row(
          children: [
            // 同客服页/黑名单：卖家头像走 AvatarImage，不占「我的头像」单例。
            AvatarImage(
              size: 34,
              url: p.sellerAvatar,
              name: p.sellerName.isEmpty ? '?' : p.sellerName.substring(0, 1),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(p.sellerName.isEmpty ? '已注销用户' : p.sellerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            ),
            Text(p.isVirtual ? '虚拟商品' : '实物',
                style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }

  Widget _facts(MarketProduct p) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Column(
        children: [
          _factRow('库存', p.soldOut ? '已售完' : '${p.stock} 件'),
          _factRow('保障', '积分全额原路退回 · 7 天无理由'),
        ],
      ),
    );
  }

  Widget _factRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(label,
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(MarketProduct p) {
    final disabled = p.soldOut || !p.isOn;
    return Container(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
          ),
          child: Row(
            children: [
              _bottomIcon(Icons.headset_mic_outlined, '客服', () {
                Navigator.of(context).push(SupportPage.route());
              }),
              const SizedBox(width: 6),
              const Spacer(),
              SizedBox(
                width: 168,
                child: ElevatedButton(
                  onPressed: disabled ? null : () => _checkout(p),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: Text(p.soldOut ? '已售完' : '立即兑换',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomIcon(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: AppColors.textPrimary),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }

  Future<void> _checkout(MarketProduct p) async {
    if (!AuthStore.instance.isLoggedIn) {
      await Navigator.of(context).push(LoginPage.route());
      return;
    }
    // 余额与地址是下单的前置，先并行拿到，避免弹层里再转圈。
    int balance = 0;
    List<MarketAddress> addrs = const [];
    try {
      final results = await Future.wait([
        PointApi.summary(),
        p.isVirtual ? Future.value(<MarketAddress>[]) : MarketApi.addresses(),
      ]);
      balance = (results[0] as PointSummary).balance;
      addrs = results[1] as List<MarketAddress>;
    } catch (_) {
      // 拉不到余额也让用户进弹层：真正的余额校验在服务端，
      // 这里只是提示，不该因为一次读失败就挡住下单入口。
    }
    if (!mounted) return;

    final order = await showModalBottomSheet<MarketOrder>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CheckoutSheet(
        product: p,
        balance: balance,
        addresses: addrs,
      ),
    );
    if (order == null || !mounted) return;
    AppToast.show(context, '兑换成功');
    await _load();
    if (!mounted) return;
    await Navigator.of(context).push(OrderDetailPage.route(order.id));
  }
}

/// 确认下单弹层。成功时 pop 出订单。
class CheckoutSheet extends StatefulWidget {
  const CheckoutSheet({
    super.key,
    required this.product,
    required this.balance,
    required this.addresses,
  });

  final MarketProduct product;
  final int balance;
  final List<MarketAddress> addresses;

  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  late List<MarketAddress> _addrs = widget.addresses;
  int? _addrId;
  int _qty = 1;
  bool _busy = false;

  MarketAddress? get _selected {
    if (_addrs.isEmpty) return null;
    final id = _addrId ?? _addrs.first.id;
    for (final a in _addrs) {
      if (a.id == id) return a;
    }
    return _addrs.first;
  }

  @override
  void initState() {
    super.initState();
    if (_addrs.isNotEmpty) _addrId = _addrs.first.id;
  }

  int get _total => widget.product.pricePoints * _qty;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final needAddr = !p.isVirtual;
    final enough = widget.balance >= _total;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
              child: Row(
                children: [
                  const Text('确认兑换',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 62,
                      height: 62,
                      child: p.coverUrl.isEmpty
                          ? Container(color: AppColors.settingsCard)
                          : AppImage(
                              url: p.coverUrl,
                              fit: BoxFit.cover,
                              diskCache: ImageDiskCache.products.cachedFileSync,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, height: 1.35)),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text('${p.pricePoints}',
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary)),
                            const SizedBox(width: 3),
                            Text(BrandConfig.pointsName,
                                style: const TextStyle(
                                    fontSize: 10.5, color: AppColors.goldOnSoftSub)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (needAddr) ...[
              const SizedBox(height: 14),
              GestureDetector(
                onTap: _pickAddress,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.settingsCard,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          size: 18, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _selected == null
                            ? const Text('添加收货地址',
                                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary))
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${_selected!.name}  ${_selected!.phone}',
                                      style: const TextStyle(
                                          fontSize: 12.5, fontWeight: FontWeight.w500)),
                                  const SizedBox(height: 3),
                                  Text(_selected!.detail,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          height: 1.5,
                                          color: AppColors.textSecondary)),
                                ],
                              ),
                      ),
                      const Icon(Icons.chevron_right, size: 18, color: AppColors.textTertiary),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text('数量', style: TextStyle(fontSize: 12.5)),
                  const Spacer(),
                  _stepper(),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text('余额 ${widget.balance}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  const Spacer(),
                  Text('合计 $_total',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary)),
                  Text(' ${BrandConfig.pointsShort}',
                      style: const TextStyle(fontSize: 10.5, color: AppColors.goldOnSoftSub)),
                ],
              ),
            ),
            if (!enough)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('还差 ${_total - widget.balance}，完成每日任务可以赚到',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.warning)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _busy ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  child: Text(_busy ? '提交中…' : '确认兑换',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepper() {
    final max = widget.product.stock < 5 ? widget.product.stock : 5;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.divider),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _stepBtn(Icons.remove, _qty > 1 ? () => setState(() => _qty--) : null),
          Container(
            width: 36,
            alignment: Alignment.center,
            child: Text('$_qty', style: const TextStyle(fontSize: 12.5)),
          ),
          _stepBtn(Icons.add, _qty < max ? () => setState(() => _qty++) : null),
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 28,
        height: 26,
        child: Icon(icon,
            size: 14,
            color: onTap == null ? AppColors.textTertiary : AppColors.textPrimary),
      ),
    );
  }

  Future<void> _pickAddress() async {
    final all = await MarketApi.addresses();
    if (!mounted) return;
    if (all.isEmpty) {
      final created = await Navigator.of(context).push<MarketAddress>(AddressEditPage.route());
      if (created != null) {
        setState(() {
          _addrs = [created];
          _addrId = created.id;
        });
      }
      return;
    }
    final picked = await showModalBottomSheet<MarketAddress>(
      context: context,
      backgroundColor: Colors.white,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text('选择收货地址',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
            for (final a in all)
              ListTile(
                title: Text('${a.name}  ${a.phone}',
                    style: const TextStyle(fontSize: 13)),
                subtitle: Text(a.detail, style: const TextStyle(fontSize: 11.5)),
                trailing: a.id == _addrId
                    ? const Icon(Icons.check, size: 18, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(a),
              ),
            ListTile(
              leading: const Icon(Icons.add, size: 18),
              title: const Text('新增地址', style: TextStyle(fontSize: 13)),
              onTap: () async {
                final created =
                    await Navigator.of(context).push<MarketAddress>(AddressEditPage.route());
                if (created != null && mounted) {
                  Navigator.of(context).pop(created);
                }
              },
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (!_addrs.any((x) => x.id == picked.id)) _addrs = [..._addrs, picked];
      _addrId = picked.id;
    });
  }

  Future<void> _submit() async {
    final needAddr = !widget.product.isVirtual;
    if (needAddr && _selected == null) {
      AppToast.show(context, '请先添加收货地址');
      return;
    }
    setState(() => _busy = true);
    try {
      final order = await MarketApi.placeOrder(
        productId: widget.product.id,
        quantity: _qty,
        addressId: _selected?.id ?? 0,
      );
      if (!mounted) return;
      Navigator.of(context).pop(order);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, _msg(e));
    }
  }

  String _msg(Object e) {
    final s = e.toString();
    if (s.contains('POINT_NOT_ENOUGH')) return '爱看点不够';
    if (s.contains('OUT_OF_STOCK')) return '库存不足';
    if (s.contains('OWN_PRODUCT')) return '不能买自己的商品';
    if (s.contains('ADDRESS_REQUIRED')) return '请先添加收货地址';
    return '下单失败，请稍后再试';
  }
}
