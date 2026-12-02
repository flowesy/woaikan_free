import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/app_toast.dart';
import 'market_api.dart';

/// 驳回后的商品「修改重提」。
///
/// 只改文字类字段；图片保留原样（revise 不传 images 服务端就不动图）。
/// 换图要走发布时的签票链路，这一版刻意不做，文案里说清楚。
class ReviewEditProductPage extends StatefulWidget {
  const ReviewEditProductPage({super.key, required this.product});

  final MarketProduct product;

  static Route<bool> route(MarketProduct product) {
    return MaterialPageRoute<bool>(
      builder: (_) => ReviewEditProductPage(product: product),
    );
  }

  @override
  State<ReviewEditProductPage> createState() => _ReviewEditProductPageState();
}

class _ReviewEditProductPageState extends State<ReviewEditProductPage> {
  late final TextEditingController _title;
  late final TextEditingController _desc;
  late final TextEditingController _price;
  late final TextEditingController _stock;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _title = TextEditingController(text: p.title);
    _desc = TextEditingController(text: p.description);
    _price = TextEditingController(text: '${p.pricePoints}');
    _stock = TextEditingController(text: '${p.stock}');
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _price.dispose();
    _stock.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    final price = int.tryParse(_price.text.trim()) ?? 0;
    final stock = int.tryParse(_stock.text.trim()) ?? 0;
    if (title.isEmpty) {
      AppToast.show(context, '标题不能为空');
      return;
    }
    if (price < 1) {
      AppToast.show(context, '价格不合法');
      return;
    }
    if (stock < 1) {
      AppToast.show(context, '库存需大于 0');
      return;
    }
    setState(() => _busy = true);
    try {
      await MarketApi.revise(
        id: widget.product.id,
        title: title,
        description: _desc.text.trim(),
        itemType: widget.product.itemType,
        pricePoints: price,
        originPoints: widget.product.originPoints,
        stock: stock,
      );
      if (!mounted) return;
      AppToast.show(context, '已重新提交，等待审核');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: const Text(
          '修改商品',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
        children: [
          if (widget.product.reviewNote.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1F2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '驳回理由：${widget.product.reviewNote}',
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.6,
                  color: Color(0xFFB4283C),
                ),
              ),
            ),
          _field('标题（≤40 字）', _title, maxLength: 40),
          const SizedBox(height: 10),
          _field('描述', _desc, maxLines: 4, maxLength: 2000),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _field('价格（爱看点）', _price, numeric: true)),
              const SizedBox(width: 10),
              Expanded(child: _field('库存', _stock, numeric: true)),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '商品图会原样保留。如果违规的正是图片，请删除后重新发布。',
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(_busy ? '提交中…' : '重新提交审核'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController c, {
    int maxLines = 1,
    int? maxLength,
    bool numeric = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textTertiary,
            ),
          ),
          TextField(
            controller: c,
            maxLines: maxLines,
            maxLength: maxLength,
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            decoration: const InputDecoration(
              border: InputBorder.none,
              isDense: true,
              counterText: '',
            ),
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
