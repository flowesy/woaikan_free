import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_toast.dart';
import '../settings/settings_widgets.dart';
import 'market_api.dart';

/// 新增 / 编辑收货地址。
///
/// 不做省市区三级：C2C 的小交易，一个「详细地址」文本框就够，
/// 少三个下拉就少三次选择。服务端也是同一个口径。
class AddressEditPage extends StatefulWidget {
  const AddressEditPage({super.key, this.initial});

  final MarketAddress? initial;

  static Route<MarketAddress> route({MarketAddress? initial}) =>
      MaterialPageRoute<MarketAddress>(
          builder: (_) => AddressEditPage(initial: initial));

  @override
  State<AddressEditPage> createState() => _AddressEditPageState();
}

class _AddressEditPageState extends State<AddressEditPage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial?.name ?? '');
  late final TextEditingController _phone =
      TextEditingController(text: widget.initial?.phone ?? '');
  late final TextEditingController _detail =
      TextEditingController(text: widget.initial?.detail ?? '');
  late bool _default = widget.initial?.isDefault ?? false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    return SettingsScaffold(
      title: editing ? '编辑地址' : '新增地址',
      children: [
        SettingsCard(children: [
          _field('收货人', _name, '姓名', maxLines: 1),
          _field('手机号', _phone, '联系电话', maxLines: 1, keyboard: TextInputType.phone),
          _field('详细地址', _detail, '省市区 + 街道门牌', maxLines: 3),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text('设为默认地址',
                      style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
                ),
                Switch(
                  value: _default,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => setState(() => _default = v),
                ),
              ],
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _busy ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: Text(_busy ? '保存中…' : '保存',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _field(String label, TextEditingController c, String hint,
      {int maxLines = 1, TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 68,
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
              keyboardType: keyboard,
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final detail = _detail.text.trim();
    if (name.isEmpty || phone.isEmpty || detail.isEmpty) {
      AppToast.show(context, '三项都要填');
      return;
    }
    setState(() => _busy = true);
    try {
      final addr = MarketAddress(
        id: widget.initial?.id ?? 0,
        name: name,
        phone: phone,
        detail: detail,
        isDefault: _default,
      );
      final id = await MarketApi.saveAddress(addr);
      if (!mounted) return;
      Navigator.of(context).pop(MarketAddress(
        id: id == 0 ? addr.id : id,
        name: name,
        phone: phone,
        detail: detail,
        isDefault: _default,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '保存失败，请稍后再试');
    }
  }
}

/// 地址列表（从发布商品之外的入口进来时才用；下单弹层里是内嵌选择）。
class AddressListPage extends StatefulWidget {
  const AddressListPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const AddressListPage());

  @override
  State<AddressListPage> createState() => _AddressListPageState();
}

class _AddressListPageState extends State<AddressListPage> {
  List<MarketAddress>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await MarketApi.addresses();
      if (!mounted) return;
      setState(() => _rows = list);
    } catch (_) {
      if (!mounted) return;
      setState(() => _rows = const []);
    }
  }

  /// 删除只影响以后下单的地址选择；历史订单存的是地址快照，不受影响。
  Future<void> _confirmDelete(MarketAddress a) async {
    final ok = await showAppConfirm(
      context,
      title: '删除地址',
      message: '删除「${a.name} · ${a.detail}」？历史订单不受影响。',
      confirmText: '删除',
      tone: DialogTone.warning,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    try {
      await MarketApi.deleteAddress(a.id);
      if (!mounted) return;
      AppToast.show(context, '已删除');
      _load();
    } catch (_) {
      if (mounted) AppToast.show(context, '删除失败，请稍后再试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return SettingsScaffold(
      title: '收货地址',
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
              child: Text('还没有收货地址',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ),
          )
        else
          SettingsCard(
            children: [
              for (final a in rows)
                ListTile(
                  title: Text('${a.name}  ${a.phone}',
                      style: const TextStyle(fontSize: 13.5)),
                  subtitle: Text(a.detail,
                      style: const TextStyle(fontSize: 12, height: 1.5)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (a.isDefault)
                        const Text('默认',
                            style: TextStyle(
                                fontSize: 11, color: AppColors.primary)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            size: 18, color: AppColors.textTertiary),
                        tooltip: '删除地址',
                        onPressed: () => _confirmDelete(a),
                      ),
                    ],
                  ),
                  onTap: () async {
                    await Navigator.of(context)
                        .push(AddressEditPage.route(initial: a));
                    _load();
                  },
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () async {
                await Navigator.of(context).push(AddressEditPage.route());
                _load();
              },
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: const BorderSide(color: AppColors.divider),
              ),
              child: const Text('新增地址',
                  style: TextStyle(fontSize: 14, color: AppColors.textPrimary)),
            ),
          ),
        ),
      ],
    );
  }
}
