import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'legal_models.dart';
import 'legal_text.dart';

/// 正文的墨色。
///
/// 不用 `AppColors.textPrimary`（#1A1A1A）：那是标题色，几千字压上去太重；
/// 也不用 `textSecondary`（#8A8A8A），长文会灰得看不清。这是中间那一档。
const Color _ink = Color(0xFF3A3A3A);

/// 协议正文视图。
///
/// 拆成「视图」而不是直接做页面，是因为首启弹框要用**同层切换**的方式
/// 打开全文（不能建路由 —— 路由能被返回键 pop 掉，等于给了绕过的口子）。
/// 关于页和登录页则需要一个真正的页面，见 [LegalDocPage]。
class LegalDocView extends StatelessWidget {
  const LegalDocView({
    super.key,
    required this.doc,
    required this.onBack,
    this.onAgree,
  });

  final LegalDoc doc;

  /// 返回上一屏：页面模式是 pop，卡片模式是切回卡片。
  final VoidCallback onBack;

  /// 非空时底部出现「已阅读并同意」按钮（首启流程专用）。
  final VoidCallback? onAgree;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
          child: Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                color: AppColors.textPrimary,
                tooltip: '返回',
              ),
              Text(
                doc.title,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 2, 20, 12),
          child: Align(
            alignment: Alignment.centerLeft,
            // 「日期」两个字省掉：360dp 宽的屏上写全「更新日期 … · 生效日期 …」
            // 会折成两行，第二行只剩一个「1 日」，很难看。
            child: Text(
              '更新 $kLegalUpdatedAt · 生效 $kLegalEffectiveAt',
              style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            itemCount: doc.blocks.length,
            itemBuilder: (_, i) => _block(doc.blocks[i], i == 0),
          ),
        ),
        if (onAgree != null)
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFEFEFF2))),
            ),
            padding: EdgeInsets.fromLTRB(20, 10, 20, 10 + bottomInset),
            child: SizedBox(
              width: double.infinity,
              height: AppSizes.buttonHeight,
              child: FilledButton(
                onPressed: onAgree,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '已阅读并同意',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _block(LegalBlock b, bool first) {
    switch (b.kind) {
      case LegalBlockKind.heading:
        return Padding(
          padding: EdgeInsets.only(top: first ? 4 : 22, bottom: 8),
          child: Text(
            b.text,
            style: const TextStyle(
              fontSize: 15.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        );
      case LegalBlockKind.para:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            b.text,
            style: const TextStyle(fontSize: 13.5, height: 1.9, color: _ink),
          ),
        );
      case LegalBlockKind.numbered:
        // 序号已经在文本里（「3. 你应妥善保管…」），再加圆点就成双标记了。
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            b.text,
            style: const TextStyle(fontSize: 13.5, height: 1.9, color: _ink),
          ),
        );
      case LegalBlockKind.bullet:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1, right: 8),
                child: Text(
                  '·',
                  style: TextStyle(fontSize: 13.5, height: 1.9, color: _ink),
                ),
              ),
              Expanded(
                child: Text(
                  b.text,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.9,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }
}

/// 独立的协议页：关于我爱看的三个条目、登录页的《服务协议》《隐私政策》。
///
/// 首启流程不走这里，走 `PrivacyGate` 的同层切换。
class LegalDocPage extends StatelessWidget {
  const LegalDocPage({super.key, required this.doc});

  final LegalDoc doc;

  static Route<void> route(LegalDoc doc) =>
      MaterialPageRoute<void>(builder: (_) => LegalDocPage(doc: doc));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.settingsPage,
      body: SafeArea(
        bottom: false,
        child: LegalDocView(
          doc: doc,
          onBack: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}
