import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../app/brand_config.dart';
import '../../core/image_disk_cache.dart';
import '../../widgets/disk_image.dart';
import 'market_api.dart';
import 'product_detail_page.dart';
import 'publish_product_page.dart';

/// 商城列表（广场的「商城」子页）。
///
/// 没有自己的 Scaffold：它嵌在广场的 TabBarView 里，顶栏由广场画。
/// 双列方形卡：封面 1:1 裁切，`mainAxisExtent` 固定，滑动时不会因为图片
/// 加载先后而跳版——这是首页瀑布花了很久才调稳的东西，这里不重复踩。
class MarketHomeView extends StatefulWidget {
  const MarketHomeView({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  State<MarketHomeView> createState() => _MarketHomeViewState();
}

class _MarketHomeViewState extends State<MarketHomeView> {
  final List<MarketProduct> _items = [];
  final ScrollController _scroll = ScrollController();
  bool _loading = true;
  bool _more = true;
  String? _error;
  String _type = '';

  @override
  void initState() {
    super.initState();
    _load(reset: true);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || !_more) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 320) {
      _load();
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    setState(() {
      _loading = true;
      if (reset) _error = null;
    });
    try {
      final list = await MarketApi.list(
        type: _type,
        cursor: reset || _items.isEmpty ? 0 : _items.last.id,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(list);
        _more = list.length >= 20;
        _loading = false;
      });
      // 首屏图静默预热：显示仍走 Image.network，离线时才查盘上的副本。
      unawaited(ImageDiskCache.products
          .warm(list.map((e) => e.coverUrl).take(20)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (reset) _error = '加载失败，请下拉重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: widget.topPadding),
      child: Column(
        children: [
          // 页头与正文之间的分界：1 物理像素、通栏、极淡的 #EDEDED。
          //
          // 位置正好落在广场浮层顶栏的下沿（`topPadding` = 状态栏 + 58），
          // 也就是「商城/圈子/视频」那一行和下面筛选胶囊之间那条缝。
          // 只商城页有——圈子顶上紧贴 2.35:1 横幅，加线等于给横幅描边；
          // 视频页是纯黑沉浸，白线会变成一条亮条。
          //
          // 高度必须写 1/dpr 而不是 0.5：0.5 逻辑像素在 3x 屏上是 1.5 个
          // 物理像素，抗锯齿后发虚发灰，看起来像一条脏边。
          //
          // `width: double.infinity` 不能省：Column 给的是宽松宽度约束，
          // ColoredBox 没有子节点时会缩成 0 宽——线存在但一个像素都不画。
          SizedBox(
            height: 1 / MediaQuery.devicePixelRatioOf(context),
            width: double.infinity,
            child: const ColoredBox(color: AppColors.divider),
          ),
          SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 12),
                _chip('全部', ''),
                const SizedBox(width: 8),
                _chip('实物', 'physical'),
                const SizedBox(width: 8),
                _chip('虚拟', 'virtual'),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _chip('我的商品', 'mine', onTap: _openMine, standalone: true),
                ),
              ],
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  /// 筛选胶囊。原来是一行 40px 里的纯文字 + 2.5px 下划线，
  /// 实测不好点；现在统一成 40px 高、左右 14px 内边距的浅底胶囊。
  /// [standalone] 的「我的商品」不是筛选条件，只是同款按钮。
  Widget _chip(String label, String value,
      {VoidCallback? onTap, bool standalone = false}) {
    final on = !standalone && _type == value;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap ?? () {
        if (_type == value) return;
        setState(() {
          _type = value;
          _items.clear();
          _more = true;
        });
        _load(reset: true);
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFF3EFFE) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            color: on ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 10),
            TextButton(onPressed: () => _load(reset: true), child: const Text('重新加载')),
          ],
        ),
      );
    }
    if (_items.isEmpty && !_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.storefront_outlined, size: 40, color: AppColors.textTertiary),
            const SizedBox(height: 10),
            const Text('还没有人发布商品',
                style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            const Text('底部「+」可以发布自己的商品',
                style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: GridView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
        physics: const AlwaysScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
          mainAxisExtent: 236,
        ),
        itemCount: _items.length + (_more ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= _items.length) {
            return const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          return _ProductCard(
            product: _items[i],
            onTap: () => _open(_items[i]),
          );
        },
      ),
    );
  }

  Future<void> _open(MarketProduct p) async {
    await Navigator.of(context).push(ProductDetailPage.route(p.id));
    if (!mounted) return;
    _load(reset: true);
  }

  Future<void> _openMine() async {
    await Navigator.of(context).push(MyProductsPage.route());
    if (!mounted) return;
    _load(reset: true);
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.onTap});

  final MarketProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: product.coverUrl.isEmpty
                  ? Container(color: AppColors.settingsCard)
                  : AppImage(
                      url: product.coverUrl,
                      fit: BoxFit.cover,
                      placeholderColor: AppColors.settingsCard,
                      diskCache: ImageDiskCache.products.cachedFileSync,
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 0),
              child: Text(
                product.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${product.pricePoints}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Text(
                    BrandConfig.pointsShort,
                    style: const TextStyle(fontSize: 10, color: AppColors.goldOnSoftSub),
                  ),
                  const Spacer(),
                  Text(
                    product.soldOut ? '已售完' : '已兑 ${product.soldCount}',
                    style: const TextStyle(fontSize: 10, color: AppColors.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
