import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../widgets/app_toast.dart';
import '../point/point_api.dart';
import '../settings/settings_widgets.dart';
import 'market_api.dart';

/// 提现。
///
/// 100 爱看点 = 1 元，但**钱不是自动到账的**：提交后由管理员人工打款。
/// 页面必须把这件事说清楚，否则用户会以为是「点了就到账」然后在
/// 账上找不到钱，来问客服。
///
/// 申请时当场冻结：不然同一笔余额可以连点十次，后台审核看不出重复。
class WithdrawPage extends StatefulWidget {
  const WithdrawPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const WithdrawPage());

  @override
  State<WithdrawPage> createState() => _WithdrawPageState();
}

class _WithdrawPageState extends State<WithdrawPage> {
  final TextEditingController _points = TextEditingController();
  final TextEditingController _account = TextEditingController();
  int _balance = 0;
  int _min = 1000;
  int _perYuan = 100;
  List<MarketWithdrawal>? _rows;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _points.dispose();
    _account.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cfg = await MarketApi.config();
      final summary = await PointApi.summary();
      final rows = await MarketApi.withdrawals();
      if (!mounted) return;
      setState(() {
        _min = cfg.withdrawMinPoints;
        _perYuan = cfg.pointsPerYuan;
        _balance = summary.balance;
        _rows = rows;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _rows = const []);
    }
  }

  int get _yuanCents {
    final n = int.tryParse(_points.text.trim()) ?? 0;
    if (n <= 0) return 0;
    return n * 100 ~/ _perYuan;
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '提现',
      children: [
        SettingsCard(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('可提现余额',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('$_balance',
                        style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                            color: AppColors.goldOnSoft)),
                    const SizedBox(width: 4),
                    Text(BrandConfig.pointsName,
                        style: const TextStyle(fontSize: 12, color: AppColors.goldOnSoftSub)),
                  ],
                ),
                const SizedBox(height: 4),
                Text('$_perYuan 爱看点 = 1 元',
                    style: const TextStyle(fontSize: 11, color: AppColors.textTertiary)),
              ],
            ),
          ),
        ]),
        SettingsCard(children: [
          _input('提现数量', _points, '至少 $_min', keyboard: TextInputType.number),
          _input('收款账号', _account, '支付宝账号 / 微信号', maxLines: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(
              children: [
                Text('折合 ${(_yuanCents / 100).toStringAsFixed(2)} 元',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    if (_balance >= _min) {
                      _points.text = '$_balance';
                      setState(() {});
                    }
                  },
                  child: const Text('全部', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        ]),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(
            '提交后爱看点会先冻结，由管理员核对账号后人工打款。驳回会原路退回。'
            '同一时间只能有一笔在审核。',
            style: TextStyle(fontSize: 11.5, height: 1.6, color: AppColors.textSecondary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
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
              child: Text(_busy ? '提交中…' : '申请提现',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
        if (_rows != null && _rows!.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 6),
            child: Text('提现记录',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          SettingsCard(children: [
            for (final w in _rows!)
              ListTile(
                title: Text('${w.points} 爱看点 ≈ ${w.yuan} 元',
                    style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                  w.adminNote.isEmpty ? w.account : '${w.account} · ${w.adminNote}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Text(w.statusText,
                    style: TextStyle(
                        fontSize: 11.5,
                        color: w.status == 'rejected'
                            ? AppColors.danger
                            : (w.status == 'approved'
                                ? AppColors.success
                                : AppColors.textSecondary))),
              ),
          ]),
        ],
      ],
    );
  }

  Widget _input(String label, TextEditingController c, String hint,
      {int maxLines = 1, TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Text(label,
                style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
          ),
          Expanded(
            child: TextField(
              controller: c,
              maxLines: maxLines,
              keyboardType: keyboard,
              onChanged: (_) => setState(() {}),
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

  Future<void> _submit() async {
    final points = int.tryParse(_points.text.trim()) ?? 0;
    final account = _account.text.trim();
    if (points < _min) {
      AppToast.show(context, '单笔至少 $_min 爱看点');
      return;
    }
    if (points > _balance) {
      AppToast.show(context, '余额不够');
      return;
    }
    if (account.isEmpty) {
      AppToast.show(context, '请填写收款账号');
      return;
    }
    setState(() => _busy = true);
    try {
      await MarketApi.applyWithdraw(points, account);
      if (!mounted) return;
      _points.clear();
      setState(() => _busy = false);
      AppToast.show(context, '已提交，等待管理员打款');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final s = e.toString();
      if (s.contains('WITHDRAW_PENDING')) {
        AppToast.show(context, '有一笔提现正在审核');
      } else if (s.contains('POINT_NOT_ENOUGH')) {
        AppToast.show(context, '余额不够');
      } else {
        AppToast.show(context, '提交失败，请稍后再试');
      }
    }
  }
}
