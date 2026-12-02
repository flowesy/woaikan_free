import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/image_url.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/disk_image.dart';
import '../article/article_api.dart';
import '../article/article_models.dart';
import '../article/review_edit_page.dart';
import '../auth/auth_store.dart';
import '../market/market_api.dart';
import '../market/review_edit_product_page.dart';

/// 「我的发布」（M84 前叫「我的审核」）：把图文、视频、商品三条线的
/// 待审/驳回内容收在一页。
///
/// 旧名的毛病：「审核」会被读成动词（我去审核别人），加图标是核对清单，
/// 整个像管理员工作台——其实这是「我发的内容的审核状态」。改名换图标，
/// 入口也并进资产卡四格（原占位「我的应用」删除）。页内逻辑零改动。
///
/// 三个 tab 可左右滑；每个 tab 里 pending 与 rejected 混排，靠状态标签区分。
/// 从个人主页也能看到驳回稿（feed 带 includeOwnPending），这里额外提供
/// 「聚合 + 直接编辑」，不用先点进详情再找更多菜单。
class MyReviewPage extends StatefulWidget {
  const MyReviewPage({super.key});

  static Route<void> route() {
    return MaterialPageRoute<void>(builder: (_) => const MyReviewPage());
  }

  @override
  State<MyReviewPage> createState() => _MyReviewPageState();
}

class _MyReviewPageState extends State<MyReviewPage> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: AppColors.page,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          title: const Text(
            '我的发布',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          bottom: const TabBar(
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.primary,
            indicatorSize: TabBarIndicatorSize.label,
            tabs: [Tab(text: '图文'), Tab(text: '视频'), Tab(text: '商品')],
          ),
        ),
        body: const TabBarView(
          children: [
            _ArticleReviewTab(type: 'image_text'),
            _ArticleReviewTab(type: 'video'),
            _ProductReviewTab(),
          ],
        ),
      ),
    );
  }
}

class _ArticleReviewTab extends StatefulWidget {
  const _ArticleReviewTab({required this.type});

  final String type;

  @override
  State<_ArticleReviewTab> createState() => _ArticleReviewTabState();
}

class _ArticleReviewTabState extends State<_ArticleReviewTab>
    with AutomaticKeepAliveClientMixin {
  List<ArticleItem> _items = const [];
  bool _loading = true;
  String _error = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = AuthStore.instance.user;
    if (me == null) {
      setState(() {
        _loading = false;
        _error = '登录后才能查看';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final feed = await ArticleApi.feed(
        type: widget.type,
        authorId: me.id,
        includeOwnPending: true,
        limit: 30,
      );
      if (!mounted) return;
      setState(() {
        _items = feed.items
            .where((e) => e.status == 'pending' || e.status == 'rejected')
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _edit(ArticleItem item) async {
    try {
      final d = await ArticleApi.detail(item.id);
      if (!mounted) return;
      final changed = await Navigator.of(context).push(
        ReviewEditPage.route(d),
      );
      if (changed == true) {
        ArticleApi.invalidate(item.id);
        await _load();
      }
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.toString());
    }
  }

  Future<void> _delete(ArticleItem item) async {
    final ok = await showAppConfirm(
      context,
      title: '删除这条内容？',
      message: '删除后别人看不到，也无法恢复。文件会保留一份，但不再展示。',
      confirmText: '删除',
      tone: DialogTone.danger,
    );
    if (ok != true || !mounted) return;
    try {
      await ArticleApi.delete(item.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_error.isNotEmpty) {
      return _hint(_error);
    }
    if (_items.isEmpty) {
      return _hint('没有待审或已驳回的内容');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final a = _items[i];
          return _ReviewCard(
            coverUrl: a.coverUrl,
            title: a.title,
            status: a.status,
            note: a.reviewNote,
            extra: a.isVideo ? '视频' : '图文',
            onEdit: a.status == 'rejected' ? () => _edit(a) : null,
            onDelete: () => _delete(a),
          );
        },
      ),
    );
  }

  Widget _hint(String text) {
    return Center(
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
      ),
    );
  }
}

class _ProductReviewTab extends StatefulWidget {
  const _ProductReviewTab();

  @override
  State<_ProductReviewTab> createState() => _ProductReviewTabState();
}

class _ProductReviewTabState extends State<_ProductReviewTab>
    with AutomaticKeepAliveClientMixin {
  List<MarketProduct> _items = const [];
  bool _loading = true;
  String _error = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final list = await MarketApi.myProducts(status: 'pending,rejected');
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _edit(MarketProduct p) async {
    final changed = await Navigator.of(context).push(
      ReviewEditProductPage.route(p),
    );
    if (changed == true) await _load();
  }

  Future<void> _delete(MarketProduct p) async {
    final ok = await showAppConfirm(
      context,
      title: '删除这件商品？',
      message: '删除后商城列表不再显示，历史订单仍可追溯。',
      confirmText: '删除',
      tone: DialogTone.danger,
    );
    if (ok != true || !mounted) return;
    try {
      await MarketApi.remove(p.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Text(
          _error,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(
        child: Text(
          '没有待审或已驳回的商品',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final p = _items[i];
          return _ReviewCard(
            coverUrl: p.coverUrl,
            title: p.title,
            status: p.status,
            note: p.reviewNote,
            extra: '${p.pricePoints} 爱看点 · 库存 ${p.stock}',
            onEdit: p.status == 'rejected' ? () => _edit(p) : null,
            onDelete: () => _delete(p),
          );
        },
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.coverUrl,
    required this.title,
    required this.status,
    required this.note,
    required this.extra,
    required this.onEdit,
    required this.onDelete,
  });

  final String coverUrl;
  final String title;
  final String status;
  final String note;
  final String extra;
  final VoidCallback? onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final pending = status == 'pending';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: coverUrl.isEmpty
                      ? Container(color: AppColors.settingsCard)
                      : AppImage(
                          url: ImageUrl.feed(coverUrl),
                          fit: BoxFit.cover,
                          placeholderColor: AppColors.settingsCard,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? '（无标题）' : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      extra,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: pending
                            ? const Color(0xFFFFF4E5)
                            : const Color(0xFFFFECEF),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        pending ? '审核中' : '已驳回',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: pending
                              ? const Color(0xFFB26A00)
                              : const Color(0xFFB4283C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '驳回理由：$note',
              style: const TextStyle(
                fontSize: 12,
                height: 1.6,
                color: Color(0xFFB4283C),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (onEdit != null)
                TextButton(
                  onPressed: onEdit,
                  child: const Text('修改重提',
                      style: TextStyle(fontSize: 12.5)),
                ),
              TextButton(
                onPressed: onDelete,
                child: const Text(
                  '删除',
                  style: TextStyle(fontSize: 12.5, color: AppColors.danger),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
