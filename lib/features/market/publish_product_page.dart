import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../widgets/app_toast.dart';
import '../article/publish/publish_media.dart';
import '../settings/settings_widgets.dart';
import 'market_api.dart';
import 'product_detail_page.dart';

/// 发布商品（发布面板第四格）。
///
/// 图最多 9 张，第一张当封面。不做规格：C2C 单件/少量货，
/// 一套 SKU 表带来的选择成本远大于它解决的问题。
class PublishProductPage extends StatefulWidget {
  const PublishProductPage({super.key});

  static Route<bool> route() =>
      MaterialPageRoute<bool>(builder: (_) => const PublishProductPage());

  @override
  State<PublishProductPage> createState() => _PublishProductPageState();
}

class _PublishProductPageState extends State<PublishProductPage> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _desc = TextEditingController();
  final TextEditingController _price = TextEditingController();
  final TextEditingController _stock = TextEditingController(text: '1');
  final List<LocalImage> _images = [];
  String _type = 'physical';
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _price.dispose();
    _stock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '发布商品',
      children: [
        SettingsCard(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _images.length; i++)
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(_images[i].path),
                          width: 76,
                          height: 76,
                          fit: BoxFit.cover,
                        ),
                      ),
                      if (i == 0)
                        Positioned(
                          left: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: const BoxDecoration(
                              color: Color(0xB3000000),
                              borderRadius:
                                  BorderRadius.only(bottomLeft: Radius.circular(8)),
                            ),
                            child: const Text('封面',
                                style: TextStyle(fontSize: 9, color: Colors.white)),
                          ),
                        ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: GestureDetector(
                          onTap: () => setState(() => _images.removeAt(i)),
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: const BoxDecoration(
                                color: Color(0x99000000), shape: BoxShape.circle),
                            child: const Icon(Icons.close, size: 12, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_images.length < 9)
                  GestureDetector(
                    onTap: _pick,
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: AppColors.settingsCard,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.add, size: 24, color: AppColors.textTertiary),
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Text('最多 9 张，第一张作封面',
                style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
          ),
        ]),
        SettingsCard(children: [
          _field('标题', _title, '上限 40 字', maxLines: 1, maxLength: 40),
          _field('描述', _desc, '成色、规格、交付方式', maxLines: 4, maxLength: 500),
        ]),
        SettingsCard(children: [
          _numField('价格', _price, '爱看点', suffix: _priceHint),
          _numField('数量', _stock, '件', suffix: '卖完自动下架'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: Row(
              children: [
                const SizedBox(
                  width: 60,
                  child: Text('类型',
                      style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
                ),
                _typeChip('physical', '实物'),
                const SizedBox(width: 8),
                _typeChip('virtual', '虚拟'),
              ],
            ),
          ),
        ]),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(
            '平台不经手物流。买家下单后你们自行联系交付，买家确认收货后爱看点才会到账（扣 10% 平台服务费）。',
            style: TextStyle(fontSize: 11.5, height: 1.6, color: AppColors.textSecondary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _busy ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: Text(_busy ? '发布中…' : '发布',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ],
    );
  }

  String get _priceHint {
    final n = int.tryParse(_price.text) ?? 0;
    if (n <= 0) return '';
    return '≈ ${(n / 100).toStringAsFixed(2)} 元';
  }

  Widget _field(String label, TextEditingController c, String hint,
      {int maxLines = 1, int? maxLength}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 60,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(label,
                  style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
            ),
          ),
          Expanded(
            child: TextField(
              controller: c,
              maxLines: maxLines,
              maxLength: maxLength,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
                border: InputBorder.none,
                isDense: true,
                counterText: '',
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _numField(String label, TextEditingController c, String unit, {String suffix = ''}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          SizedBox(
            width: 60,
            child: Text(label,
                style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
          ),
          Expanded(
            child: TextField(
              controller: c,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                hintText: unit,
                hintStyle: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          if (suffix.isNotEmpty)
            Text(suffix,
                style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
        ],
      ),
    );
  }

  Widget _typeChip(String value, String label) {
    final on = _type == value;
    return GestureDetector(
      onTap: () => setState(() => _type = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFF3EFFE) : AppColors.settingsCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: on ? AppColors.primary : Colors.transparent,
            width: 0.8,
          ),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 11.5,
                color: on ? AppColors.primaryDark : AppColors.textSecondary)),
      ),
    );
  }

  Future<void> _pick() async {
    final picked = await PublishMedia.pickImages(context, maxCount: 9 - _images.length);
    if (!mounted || picked.isEmpty) return;
    setState(() => _images.addAll(picked));
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    final price = int.tryParse(_price.text.trim()) ?? 0;
    final stock = int.tryParse(_stock.text.trim()) ?? 0;
    if (_images.isEmpty) {
      AppToast.show(context, '至少上传一张商品图');
      return;
    }
    if (title.isEmpty || title.runes.length > 40) {
      AppToast.show(context, '标题需在 40 字以内');
      return;
    }
    if (price < 1) {
      AppToast.show(context, '价格要大于 0');
      return;
    }
    if (stock < 1) {
      AppToast.show(context, '数量要大于 0');
      return;
    }

    setState(() => _busy = true);
    try {
      final imgs = <MarketImage>[];
      for (final f in _images) {
        final bytes = await File(f.path).readAsBytes();
        final key = await MarketApi.uploadImage(bytes, f.ext);
        imgs.add(MarketImage(url: key, width: f.width, height: f.height));
      }
      await MarketApi.publish(
        title: title,
        description: _desc.text.trim(),
        itemType: _type,
        pricePoints: price,
        stock: stock,
        images: imgs,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '发布失败，请检查网络后重试');
    }
  }
}

/// 我的商品：上下架、删除。
class MyProductsPage extends StatefulWidget {
  const MyProductsPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const MyProductsPage());

  @override
  State<MyProductsPage> createState() => _MyProductsPageState();
}

class _MyProductsPageState extends State<MyProductsPage> {
  List<MarketProduct>? _rows;
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await MarketApi.myProducts();
      if (!mounted) return;
      setState(() => _rows = list);
    } catch (_) {
      if (!mounted) return;
      setState(() => _rows = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return SettingsScaffold(
      title: '我的商品',
      children: [
        if (rows == null)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(
              child: SizedBox(
                  width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          )
        else if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(
              child: Text('还没有发布商品',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ),
          )
        else
          for (final p in rows)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: p.coverUrl.isEmpty
                            ? Container(color: AppColors.settingsCard)
                            : Image.network(p.coverUrl, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w500)),
                          const SizedBox(height: 4),
                          Text('${p.pricePoints} ${BrandConfig.pointsShort} · 库存 ${p.stock} · 已兑 ${p.soldCount}',
                              style: const TextStyle(
                                  fontSize: 11.5, color: AppColors.textSecondary)),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _mini(p.isOn ? '下架' : '上架', () => _toggle(p)),
                              const SizedBox(width: 8),
                              _mini('删除', () => _remove(p), danger: true),
                              const SizedBox(width: 8),
                              _mini('预览', () {
                                Navigator.of(context).push(ProductDetailPage.route(p.id));
                              }),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _mini(String label, VoidCallback onTap, {bool danger = false}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.divider),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 11.5,
                color: danger ? AppColors.danger : AppColors.textPrimary)),
      ),
    );
  }

  Future<void> _toggle(MarketProduct p) async {
    if (_busy.contains(p.id)) return;
    _busy.add(p.id);
    try {
      await MarketApi.setStatus(p.id, p.isOn ? 'off' : 'on');
      await _load();
    } catch (_) {
      if (mounted) AppToast.show(context, '操作失败，请稍后再试');
    } finally {
      _busy.remove(p.id);
    }
  }

  Future<void> _remove(MarketProduct p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('删除商品'),
        content: const Text('删除后商城列表和详情都不再显示，历史订单仍保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await MarketApi.remove(p.id);
      await _load();
    } catch (_) {
      if (mounted) AppToast.show(context, '删除失败，请稍后再试');
    }
  }
}
