import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/comment_time.dart';
import '../../core/image_url.dart';
import '../../core/search_history.dart';
import '../../widgets/author_member_tag.dart';
import '../../widgets/avatar_image.dart';
import '../article/article_detail_page.dart';
import '../article/article_models.dart';
import '../article/video_page.dart';
import '../profile/profile_detail_page.dart';
import 'search_api.dart';

/// 搜索：帖子（只搜标题）与用户（昵称 / 会员码）。
///
/// 三种状态，一条链路：
///  1. 输入框空 → 显示本地搜索历史；
///  2. 正在搜 → 列表区转圈（**不整页转**，输入框与 tab 要留在原地）；
///  3. 有结果 → 两个 tab，各自带命中总数。
///
/// 为什么要两个 tab 而不是一页混排：帖子和用户的卡片形态完全没有共同点，
/// 混在一列会让用户每滚两行就要判断「这是什么」。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const SearchPage());

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _artScroll = ScrollController();
  final _userScroll = ScrollController();

  /// 防抖：输入停下 300ms 才发请求。每敲一个字发一次，中文输入法打一个词
  /// 就会打出三四个请求，而且前几个永远是废弃结果。
  Timer? _debounce;

  /// 已经提交搜索的关键词（不是输入框里的实时内容）。
  /// 用它判断「回来的响应是不是过期了」——边打字边回包时，
  /// 旧关键词的结果会把新结果盖掉。
  String _kw = '';

  int _tab = 0; // 0=帖子 1=用户
  bool _loading = false;
  String _error = '';

  List<ArticleItem> _articles = [];
  int _artTotal = 0;
  bool _artMore = false;
  bool _artLoadingMore = false;

  List<SearchUser> _users = [];
  int _userTotal = 0;
  bool _userMore = false;
  bool _userLoadingMore = false;

  List<String> _history = const [];

  @override
  void initState() {
    super.initState();
    _artScroll.addListener(_onArtScroll);
    _userScroll.addListener(_onUserScroll);
    SearchHistory.load().then((v) {
      if (mounted) setState(() => _history = v);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _focus.dispose();
    _artScroll.dispose();
    _userScroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ 搜索

  void _onChanged(String v) {
    _debounce?.cancel();
    final kw = v.trim();
    setState(() {}); // 只为了让输入框右侧的清除按钮跟着出现/消失

    if (kw.isEmpty) {
      setState(() {
        _kw = '';
        _articles = [];
        _users = [];
        _artTotal = 0;
        _userTotal = 0;
        _error = '';
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(kw));
  }

  Future<void> _search(String kw) async {
    setState(() {
      _kw = kw;
      _loading = true;
      _error = '';
      _articles = [];
      _users = [];
      _artTotal = 0;
      _userTotal = 0;
      _artMore = false;
      _userMore = false;
    });

    // 两个 tab 的数字都要显示，所以两条一起拉。互不依赖，串行就是白等一倍。
    try {
      final r = await Future.wait([
        SearchApi.articles(kw),
        SearchApi.users(kw),
      ]);
      if (!mounted || _kw != kw) return; // 过期响应直接丢
      final art = r[0] as ArticleSearchPage;
      final usr = r[1] as UserSearchPage;
      setState(() {
        _articles = art.items;
        _artTotal = art.total;
        _artMore = art.hasMore;
        _users = usr.items;
        _userTotal = usr.total;
        _userMore = usr.hasMore;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || _kw != kw) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _submit(String v) {
    final kw = v.trim();
    if (kw.isEmpty) return;
    _debounce?.cancel();
    _remember(kw);
    _focus.unfocus();
    _search(kw);
  }

  /// 记一条搜索历史。只在「真的用上了」的时候记：
  /// 按了键盘搜索键，或者点开了某条结果。边打字边记会把
  /// 「海」「海边」「海边日」三个半成品都存进去。
  void _remember(String kw) {
    SearchHistory.add(kw).then((v) {
      if (mounted) setState(() => _history = v);
    });
  }

  void _tapHistory(String kw) {
    _input.text = kw;
    _input.selection = TextSelection.collapsed(offset: kw.length);
    _submit(kw);
  }

  void _clearInput() {
    _debounce?.cancel();
    _input.clear();
    setState(() {
      _kw = '';
      _articles = [];
      _users = [];
      _artTotal = 0;
      _userTotal = 0;
      _error = '';
      _loading = false;
    });
    _focus.requestFocus();
  }

  // ------------------------------------------------------------ 分页

  void _onArtScroll() {
    if (!_artScroll.hasClients || _loading) return;
    if (_artScroll.position.pixels >= _artScroll.position.maxScrollExtent - 260) {
      _loadMoreArticles();
    }
  }

  void _onUserScroll() {
    if (!_userScroll.hasClients || _loading) return;
    if (_userScroll.position.pixels >=
        _userScroll.position.maxScrollExtent - 260) {
      _loadMoreUsers();
    }
  }

  Future<void> _loadMoreArticles() async {
    if (!_artMore || _artLoadingMore || _loading) return;
    setState(() => _artLoadingMore = true);
    try {
      final p = await SearchApi.articles(_kw, offset: _articles.length);
      if (!mounted || _kw.isEmpty) return;
      setState(() {
        _articles = [..._articles, ...p.items];
        _artTotal = p.total;
        // 返回空页说明到头了，别让「加载更多」无限打转。
        _artMore = p.items.isNotEmpty && p.hasMore;
        _artLoadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _artLoadingMore = false);
    }
  }

  Future<void> _loadMoreUsers() async {
    if (!_userMore || _userLoadingMore || _loading) return;
    setState(() => _userLoadingMore = true);
    try {
      final p = await SearchApi.users(_kw, offset: _users.length);
      if (!mounted || _kw.isEmpty) return;
      setState(() {
        _users = [..._users, ...p.items];
        _userTotal = p.total;
        _userMore = p.items.isNotEmpty && p.hasMore;
        _userLoadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _userLoadingMore = false);
    }
  }

  // ------------------------------------------------------------ 跳转

  void _openArticle(ArticleItem item) {
    _remember(_kw);
    // 视频直达播放页：经详情页中转会先闪一帧白底（与首页、主页同一处理）。
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => item.isVideo
            ? VideoPage(articleId: item.id)
            : ArticleDetailPage(id: item.id),
      ),
    );
  }

  void _openUser(SearchUser u) {
    _remember(_kw);
    Navigator.of(context).push(ProfileDetailPage.route(u.id));
  }

  // ------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          color: AppColors.textPrimary,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Container(
          height: 34,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F5F7),
            borderRadius: BorderRadius.circular(17),
          ),
          child: Row(
            children: [
              const Icon(Icons.search_rounded,
                  size: 17, color: AppColors.textTertiary),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: _input,
                  focusNode: _focus,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                  onSubmitted: _submit,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: '搜帖子标题、昵称或会员码',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ),
              ),
              if (_input.text.isNotEmpty)
                GestureDetector(
                  onTap: _clearInput,
                  behavior: HitTestBehavior.opaque,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: Icon(Icons.cancel,
                        size: 16, color: AppColors.textTertiary),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text(
              '取消',
              style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_kw.isEmpty) return _historyView();

    return Column(
      children: [
        _tabs(),
        const Divider(height: 1, color: AppColors.divider),
        Expanded(child: _results()),
      ],
    );
  }

  /// 两个 tab。数字是**命中总数**而不是已加载条数——用户关心的是
  /// 「这个词到底有多少东西」，滚到底才涨的数字会让人以为搜错了。
  Widget _tabs() {
    return Row(
      children: [
        _tabItem('帖子', _artTotal, 0),
        _tabItem('用户', _userTotal, 1),
      ],
    );
  }

  Widget _tabItem(String label, int count, int index) {
    final on = _tab == index;
    final text = _loading ? label : '$label $count';
    return GestureDetector(
      onTap: () => setState(() => _tab = index),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: Column(
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                color: on ? AppColors.textPrimary : AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: 18,
              height: 2.5,
              decoration: BoxDecoration(
                color: on ? AppColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 1.8),
        ),
      );
    }
    if (_error.isNotEmpty) return _message(Icons.wifi_off_rounded, _error);

    // IndexedStack 让两个列表都活着：切 tab 回来时滚动位置还在。
    return IndexedStack(
      index: _tab,
      children: [
        _articleList(),
        _userList(),
      ],
    );
  }

  Widget _articleList() {
    if (_articles.isEmpty) {
      return _message(Icons.search_off_rounded, '没有找到相关帖子');
    }
    return ListView.separated(
      controller: _artScroll,
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _articles.length + (_artMore ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(
        height: 1,
        indent: 92,
        color: AppColors.divider,
      ),
      itemBuilder: (context, i) {
        if (i >= _articles.length) return _moreSpinner();
        return _articleRow(_articles[i]);
      },
    );
  }

  Widget _userList() {
    if (_users.isEmpty) {
      return _message(Icons.person_search_outlined, '没有找到相关用户');
    }
    return ListView.separated(
      controller: _userScroll,
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _users.length + (_userMore ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(
        height: 1,
        indent: 72,
        color: AppColors.divider,
      ),
      itemBuilder: (context, i) {
        if (i >= _users.length) return _moreSpinner();
        return _userRow(_users[i]);
      },
    );
  }

  Widget _moreSpinner() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(strokeWidth: 1.6),
        ),
      ),
    );
  }

  /// 帖子行：单列而不是双列瀑布流。
  ///
  /// 搜索是「找特定的那一条」，标题要能读全；瀑布流只留得下封面，
  /// 用户得点进去才知道是不是自己要的，反而更慢。
  Widget _articleRow(ArticleItem a) {
    final meta = [
      if (a.circleName.isNotEmpty) a.circleName,
      if (a.authorName.isNotEmpty) a.authorName,
      _timeOf(a.publishedAt),
    ].where((e) => e.isNotEmpty).join(' · ');

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openArticle(a),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _thumb(a),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    _highlight(
                      a.title.isEmpty ? '无标题' : a.title,
                      _kw,
                      const TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      if (a.isVideo) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            '视频',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumb(ArticleItem a) {
    const size = 64.0;
    Widget placeholder() => Container(
          width: size,
          height: size,
          color: const Color(0xFFF5F5F7),
          child: const Icon(Icons.article_outlined,
              size: 22, color: AppColors.textTertiary),
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: a.coverUrl.isEmpty
          ? placeholder()
          : Image.network(
              ImageUrl.feed(a.coverUrl),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder(),
            ),
    );
  }

  Widget _userRow(SearchUser u) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openUser(u),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: [
            AvatarImage(url: u.avatarUrl, size: 44, name: u.nickname),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text.rich(
                          _highlight(
                            u.nickname.isEmpty ? '用户' : u.nickname,
                            _kw,
                            const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (u.memberCode != null) ...[
                        const SizedBox(width: 6),
                        AuthorMemberTag(
                          label: '会员码 ${u.memberCode}',
                          isVanity: u.isVanity,
                        ),
                      ],
                    ],
                  ),
                  if (u.bio.isNotEmpty) ...[
                    const SizedBox(height: 3),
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
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 历史

  Widget _historyView() {
    if (_history.isEmpty) {
      return _message(
        Icons.search_rounded,
        '搜帖子标题、用户昵称或会员码',
        hint: '搜索只匹配标题，不搜正文',
      );
    }
    return ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 2),
          child: Row(
            children: [
              const Text(
                '搜索历史',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textTertiary,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () async {
                  await SearchHistory.clear();
                  if (mounted) setState(() => _history = const []);
                },
                child: const Text(
                  '清空',
                  style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                ),
              ),
            ],
          ),
        ),
        for (final kw in _history)
          InkWell(
            onTap: () => _tapHistory(kw),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 9, 8, 9),
              child: Row(
                children: [
                  const Icon(Icons.history_rounded,
                      size: 17, color: AppColors.textTertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      kw,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        size: 15, color: AppColors.textTertiary),
                    splashRadius: 16,
                    onPressed: () async {
                      final v = await SearchHistory.remove(kw);
                      if (mounted) setState(() => _history = v);
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------------ 通用小件

  Widget _message(IconData icon, String text, {String hint = ''}) {
    return ListView(
      // 用 ListView 包一层：键盘弹出时能滚，不会被顶到看不见。
      padding: const EdgeInsets.only(top: 90),
      children: [
        Icon(icon, size: 36, color: AppColors.textTertiary),
        const SizedBox(height: 12),
        Center(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        if (hint.isNotEmpty) ...[
          const SizedBox(height: 5),
          Center(
            child: Text(
              hint,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textTertiary,
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _timeOf(String raw) {
    if (raw.isEmpty) return '';
    final t = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (t == null) return '';
    return commentTime(t);
  }

  /// 把关键词在文本里标成主题色。大小写不敏感（英文昵称用得上），
  /// 中文没有大小写，走同一条路径。
  TextSpan _highlight(String text, String kw, TextStyle base) {
    if (kw.isEmpty) return TextSpan(text: text, style: base);
    final lower = text.toLowerCase();
    final k = kw.toLowerCase();
    if (!lower.contains(k)) return TextSpan(text: text, style: base);

    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final i = lower.indexOf(k, start);
      if (i < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start)));
        }
        break;
      }
      if (i > start) spans.add(TextSpan(text: text.substring(start, i)));
      spans.add(TextSpan(
        text: text.substring(i, i + k.length),
        style: base.copyWith(
          color: AppColors.primary,
          fontWeight: FontWeight.w600,
        ),
      ));
      start = i + k.length;
      if (start >= text.length) break;
    }
    return TextSpan(style: base, children: spans);
  }
}
