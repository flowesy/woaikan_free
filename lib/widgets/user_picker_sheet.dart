import 'dart:async';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/api_client.dart';
import '../features/auth/auth_store.dart';
import '../features/auth/login_page.dart';
import '../features/profile/follow_api.dart';
import 'avatar_image.dart';

/// 「我关注的人」选人面板。
///
/// @ 只能叫自己关注的人（用户 2026-11-23 定），所以数据源就一个：
/// 我的关注列表。搜索也在这份本地列表里过滤，不开新的搜人接口——
/// 面板里本来就只有几十上百条，本地过滤比往返一次快。
///
/// 返回选中的人；用户直接关掉返回 null。
class UserPickerSheet extends StatefulWidget {
  const UserPickerSheet({super.key});

  static Future<FollowUser?> show(BuildContext context) {
    return showModalBottomSheet<FollowUser>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const UserPickerSheet(),
    );
  }

  @override
  State<UserPickerSheet> createState() => _UserPickerSheetState();
}

class _UserPickerSheetState extends State<UserPickerSheet> {
  final _scroll = ScrollController();
  final _keywordCtrl = TextEditingController();

  final List<FollowUser> _all = [];
  String _cursor = '';
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(refresh: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _keywordCtrl.dispose();
    super.dispose();
  }

  int get _uid => AuthStore.instance.user?.id ?? 0;

  Future<void> _load({required bool refresh}) async {
    if (_uid <= 0) {
      setState(() => _loading = false);
      return;
    }
    if (refresh) {
      setState(() {
        _loading = _all.isEmpty;
        _error = '';
      });
    }
    try {
      final page = await FollowApi.list(
        _uid,
        followers: false,
        cursor: refresh ? '' : _cursor,
      );
      if (!mounted) return;
      setState(() {
        if (refresh) _all.clear();
        _all.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
        _error = '';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (_all.isEmpty) _error = e.message;
      });
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_loadingMore || !_hasMore || _loading) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      setState(() => _loadingMore = true);
      unawaited(_load(refresh: false));
    }
  }

  List<FollowUser> get _shown {
    final k = _keywordCtrl.text.trim().toLowerCase();
    if (k.isEmpty) return _all;
    return _all.where((u) => u.nickname.toLowerCase().contains(k)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        height: h * 0.72,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            _grabber(),
            _title(),
            if (_uid > 0) _searchBox(),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _grabber() {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: const Color(0x1A000000),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _title() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 10, 6),
      child: Row(
        children: [
          const Text(
            '选择要 @ 的人',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.close_rounded,
                  size: 20, color: AppColors.textTertiary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchBox() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(19),
        ),
        child: Row(
          children: [
            const Icon(Icons.search_rounded,
                size: 17, color: AppColors.textTertiary),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _keywordCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                    fontSize: 13.5, color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '搜索关注的人',
                  hintStyle: TextStyle(
                      fontSize: 13.5, color: AppColors.textTertiary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_uid <= 0) {
      return _hint(
        icon: Icons.lock_outline_rounded,
        title: '登录后才能 @ 人',
        action: '去登录',
        onTap: () async {
          final ok = await Navigator.of(context).push(LoginPage.route());
          if (ok == true && mounted) _load(refresh: true);
        },
      );
    }
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 1.8),
        ),
      );
    }
    if (_all.isEmpty) {
      return _hint(
        icon: _error.isEmpty
            ? Icons.person_add_alt_1_outlined
            : Icons.wifi_off_rounded,
        title: _error.isEmpty ? '你还没有关注任何人' : _error,
        action: _error.isEmpty ? null : '重试',
        onTap: _error.isEmpty ? null : () => _load(refresh: true),
      );
    }

    final shown = _shown;
    if (shown.isEmpty) {
      return _hint(
        icon: Icons.search_off_rounded,
        title: '没有找到「${_keywordCtrl.text.trim()}」',
        action: null,
        onTap: null,
      );
    }

    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: shown.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= shown.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              ),
            ),
          );
        }
        return _row(shown[i]);
      },
    );
  }

  Widget _row(FollowUser u) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(u),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            AvatarImage(url: u.avatarUrl, size: 38, name: u.nickname),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    u.nickname.isEmpty ? '用户' : u.nickname,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (u.bio.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      u.bio,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.alternate_email_rounded,
                size: 17, color: AppColors.primary),
          ],
        ),
      ),
    );
  }

  Widget _hint({
    required IconData icon,
    required String title,
    String? action,
    VoidCallback? onTap,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: AppColors.textTertiary),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 13.5, color: AppColors.textSecondary),
          ),
          if (action != null && onTap != null) ...[
            const SizedBox(height: 10),
            TextButton(
              onPressed: onTap,
              child: Text(action,
                  style: const TextStyle(color: AppColors.primary)),
            ),
          ],
        ],
      ),
    );
  }
}
