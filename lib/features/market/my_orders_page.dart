import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import 'market_api.dart';
import 'order_detail_page.dart';

/// 我的订单：我买到的 / 我卖出的。
///
/// 两个列表同构，只换 role。合在一个页面里是为了让用户一眼看到
/// 「同一笔单在两边的样子」——退纠纷时这一点很省沟通。
class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key, this.asSeller = false});

  final bool asSeller;

  static Route<void> route({bool asSeller = false}) =>
      MaterialPageRoute<void>(builder: (_) => MyOrdersPage(asSeller: asSeller));

  @override
  State<MyOrdersPage> createState() => _MyOrdersPageState();
}

class _MyOrdersPageState extends State<MyOrdersPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab =
      TabController(length: 2, vsync: this, initialIndex: widget.asSeller ? 1 : 0);
  List<MarketOrder>? _buy;
  List<MarketOrder>? _sell;

  @override
  void initState() {
    super.initState();
    _load('buy');
    _load('sell');
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  Future<void> _load(String role) async {
    try {
      final list = await MarketApi.orders(role: role);
      if (!mounted) return;
      setState(() {
        if (role == 'buy') {
          _buy = list;
        } else {
          _sell = list;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (role == 'buy') {
          _buy = const [];
        } else {
          _sell = const [];
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text('我的订单', style: TextStyle(fontSize: 15)),
        centerTitle: true,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
        ),
        bottom: TabBar(
          controller: _tab,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          indicatorSize: TabBarIndicatorSize.label,
          labelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 13.5),
          tabs: const [Tab(text: '我买到的'), Tab(text: '我卖出的')],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _list(_buy, 'buy'),
          _list(_sell, 'sell'),
        ],
      ),
    );
  }

  Widget _list(List<MarketOrder>? rows, String role) {
    if (rows == null) {
      return const Center(
        child: SizedBox(
            width: 18, height: 18,
            child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (rows.isEmpty) {
      return Center(
        child: Text(role == 'buy' ? '还没有买过东西' : '还没有卖出过东西',
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(role),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
        itemCount: rows.length,
        itemBuilder: (context, i) => _card(rows[i], role == 'sell'),
      ),
    );
  }

  Widget _card(MarketOrder o, bool asSeller) {
    return GestureDetector(
      onTap: () async {
        await Navigator.of(context).push(OrderDetailPage.route(o.id));
        _load(asSeller ? 'sell' : 'buy');
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(o.orderNo,
                    style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
                const Spacer(),
                Text(o.statusText(asSeller),
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: o.status == 'done' || o.status == 'refunded'
                            ? AppColors.textSecondary
                            : AppColors.primary)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: o.coverUrl.isEmpty
                        ? Container(color: AppColors.settingsCard)
                        : Image.network(o.coverUrl, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(o.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13)),
                      const SizedBox(height: 5),
                      Text(
                        asSeller
                            ? '买家 ${o.buyerName.isEmpty ? '已注销' : o.buyerName}'
                            : '卖家 ${o.sellerName.isEmpty ? '已注销' : o.sellerName}',
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${asSeller ? o.sellerPoints : o.totalPoints}',
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary)),
                    Text(BrandConfig.pointsShort,
                        style: const TextStyle(fontSize: 9.5, color: AppColors.goldOnSoftSub)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
