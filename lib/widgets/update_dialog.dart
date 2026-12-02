import 'package:flutter/material.dart';

import '../api_config.dart';
import '../app/theme.dart';
import '../core/app_update.dart';
import 'app_dialog.dart';

/// 弹出更新对话框。关于页手动检查、启动静默检查共用这一处。
Future<void> showUpdateDialog(
  BuildContext context,
  UpdateInfo info, {
  bool forced = false,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !forced,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => UpdateDialog(info: info, forced: forced),
  );
}

enum _Stage { idle, needPermission, downloading, installing, failed }

/// 更新弹窗的五个阶段。
///
/// 权限状态在 initState 就查好，避免「先画一个按钮、再闪成两个」。
/// 从系统设置页返回时会重新查一次：安装未知应用是 AppOps 开关，
/// 系统不给任何回调，只能靠 resumed 生命周期复查。
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.info, this.forced = false});

  final UpdateInfo info;
  final bool forced;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog>
    with WidgetsBindingObserver {
  _Stage _stage = _Stage.idle;

  /// null 表示还在查。查到之前按钮显示为「正在准备」，不去猜。
  bool? _canInstall;
  double _progress = 0;
  int _received = 0;
  int _total = 0;
  String _error = '';

  DateTime _startAt = DateTime.now();
  DateTime _lastTick = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkInstallPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _stage == _Stage.needPermission) {
      _recheckPermission();
    }
  }

  Future<void> _checkInstallPermission() async {
    var ok = false;
    try {
      ok = await AppUpdate.canInstall();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _canInstall = ok);
  }

  Future<void> _recheckPermission() async {
    final ok = await AppUpdate.canInstall();
    if (!mounted) return;
    setState(() => _canInstall = ok);
    if (ok) {
      await _download();
    }
  }

  Future<void> _start() async {
    // 再查一次：用户可能在这期间把开关关掉了。
    var ok = _canInstall ?? false;
    try {
      ok = await AppUpdate.canInstall();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _canInstall = ok);
    if (!ok) {
      setState(() => _stage = _Stage.needPermission);
      return;
    }
    await _download();
  }

  Future<void> _download() async {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.downloading;
      _progress = 0;
      _received = 0;
      _total = widget.info.sizeBytes;
      _error = '';
      _startAt = DateTime.now();
      _lastTick = DateTime.now();
    });
    try {
      final file = await AppUpdate.download(widget.info, (received, total) {
        if (!mounted || total <= 0) return;
        final now = DateTime.now();
        final pct = received / total;
        // 21 MB 会有两千多次回调，每次都 setState 会卡。
        // 进度变化不足 1% 且距上次刷新不到 120ms 就丢掉。
        if ((pct - _progress).abs() < 0.01 &&
            now.difference(_lastTick).inMilliseconds < 120) {
          return;
        }
        _lastTick = now;
        setState(() {
          _progress = pct;
          _received = received;
          _total = total;
        });
      });
      if (!mounted) return;
      setState(() => _stage = _Stage.installing);
      await AppUpdate.install(file.path);
      // 系统安装器已在前台，弹窗留着反而会在返回时挡住页面。
      if (mounted) Navigator.of(context).pop();
    } on UpdateException catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.failed;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _stage = _Stage.failed;
          _error = '下载或安装失败，请重试';
        });
      }
    }
  }

  Future<void> _openBrowser() async {
    try {
      await AppUpdate.openInBrowser(widget.info.url);
    } catch (_) {
      if (mounted) {
        setState(() {
          _stage = _Stage.failed;
          _error = '无法打开浏览器';
        });
      }
    }
  }

  /// 剩余时间。前 0.5 秒样本太少，算出来会跳，直接不显示。
  String _etaText() {
    if (_received <= 0 || _total <= 0) return '';
    final ms = DateTime.now().difference(_startAt).inMilliseconds;
    if (ms < 500) return '';
    final speed = _received / (ms / 1000);
    if (speed <= 0) return '';
    final rest = (_total - _received) / speed;
    if (rest < 1) return '即将完成';
    if (rest < 60) return '约 ${rest.ceil()} 秒';
    return '约 ${(rest / 60).ceil()} 分钟';
  }

  @override
  Widget build(BuildContext context) {
    final busy = _stage == _Stage.downloading || _stage == _Stage.installing;
    return PopScope(
      canPop: !widget.forced && !busy,
      // 入场的缩放淡入是「提示更强」的一部分：系统默认的 Dialog
      // 只有 150ms 淡入，快了就像自己冒出来，用户容易直接忽略。
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Transform.scale(
          scale: 0.94 + 0.06 * t,
          child: Opacity(opacity: t, child: child),
        ),
        child: AppDialogShell(
          maxWidth: 336,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _header(compact: busy),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: _body(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 点「稍后」：记下版本号，但不打扰。
  ///
  /// 记这一笔是为了让「关于」页的检查更新行留一个「有新版本」标记 ——
  /// 之前点了稍后就完全没有痕迹，用户过两天再进设置，
  /// 看到的还是「点击检查」，等于这次提示白弹了。
  void _later() {
    AppUpdate.markPending(widget.info.versionName);
    Navigator.of(context).pop();
  }

  /// 轻量标题行（2026-11-16）。
  ///
  /// 之前是 96 高的渐变头图 + 柔光圆 + 56 的圆形下载图标 + 版本号胶囊，
  /// 装饰比信息还多，用户说「有点丑」。现在只留一行：
  /// 小图标 + 发现新版本 + 版本号，下面一条细分隔线。
  ///
  /// 2026-11-18 又调了一次：用户反馈「发现新版本的提示不强」。
  /// 装饰没加回来（那正是上次被否掉的），只把**信息本身**加重 ——
  /// 标题 15/w500 → 18/w700，版本号从浅紫小字改成实心紫底白字。
  /// 醒目不靠堆装饰，靠层级差。
  Widget _header({required bool compact}) {
    return Container(
      height: compact ? 52 : 66,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFEFEAF8), width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.system_update_alt_rounded,
              size: 17,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            '发现新版本',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'v${widget.info.versionName}',
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    switch (_stage) {
      case _Stage.idle:
        return _idle();
      case _Stage.needPermission:
        return _needPermission();
      case _Stage.downloading:
        return _downloading();
      case _Stage.installing:
        return _installing();
      case _Stage.failed:
        return _failed();
    }
  }

  Widget _idle() {
    final date = widget.info.publishedAt.length >= 10
        ? widget.info.publishedAt.substring(5, 10)
        : '';
    final meta = [
      '当前 v${ApiConfig.versionLabel}',
      widget.info.sizeLabel,
      if (date.isNotEmpty) date,
    ].join(' · ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 18),
        // 大标题和 23px 版本号已经挪到 header 那一行，这里不再重复。
        // 只留一条「更新内容」标签，右边放体积和日期，信息密度高但不吵。
        Row(
          children: [
            const Text(
              '更新内容',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            Expanded(
              child: Text(
                meta,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.info.notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F4FE),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final n in widget.info.notes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 4,
                          height: 4,
                          margin: const EdgeInsets.only(top: 7),
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            n,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.55,
                              color: Color(0xFF3A3A3A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ] else ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(
              '修复了若干问题，体验更稳定。',
              style: TextStyle(fontSize: 12, color: Color(0xFF3A3A3A)),
            ),
          ),
        ],
        if (widget.forced) ...[
          const SizedBox(height: 12),
          const Text(
            '当前版本已停止使用，更新后才能继续。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.danger),
          ),
        ],
        const SizedBox(height: 16),
        _idleActions(),
      ],
    );
  }

  Widget _idleActions() {
    // 还没查到权限状态：给一个中性的等待态，别先画死一种形态再改。
    if (_canInstall == null) {
      return const AppDialogButton(label: '正在准备…', onTap: null);
    }

    // 未授权：两种安装方式各占一张卡，点哪张走哪条路。
    if (_canInstall == false && !widget.forced) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppActionTile(
            primary: true,
            icon: Icons.system_update_alt_rounded,
            title: 'App 内更新',
            subtitle: '下完直接装，需先在系统里允许一次',
            onTap: () => setState(() => _stage = _Stage.needPermission),
          ),
          const SizedBox(height: 9),
          AppActionTile(
            icon: Icons.public_rounded,
            title: '浏览器下载',
            subtitle: '不用改设置，下完点通知栏就能装',
            onTap: _openBrowser,
          ),
          const SizedBox(height: 10),
          _textAction('稍后', () => _later(), 13),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppDialogButton(
          label: '立即更新',
          gradient: AppColors.brandGradient,
          textColor: Colors.white,
          bold: true,
          onTap: _start,
        ),
        if (!widget.forced) ...[
          const SizedBox(height: 8),
          _textAction('稍后', () => _later(), 13),
        ],
        const SizedBox(height: 2),
        _textAction(
          '用浏览器下载',
          _openBrowser,
          11.5,
          color: AppColors.textTertiary,
        ),
      ],
    );
  }

  Widget _needPermission() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 18),
        const Text(
          '还差一步',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '系统里要先允许一次「安装未知应用」',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        _step(1, '点下面的「去开启」'),
        _step(2, '在打开的设置页里允许本应用安装'),
        _step(3, '返回后会自动继续下载'),
        const SizedBox(height: 6),
        const Text(
          '部分手机会再弹一次风险提示，勾选「我已知晓」再确定即可。这是一次性开关，之后更新不再询问。',
          style: TextStyle(
            fontSize: 11,
            height: 1.6,
            color: AppColors.textTertiary,
          ),
        ),
        const SizedBox(height: 16),
        AppDialogButton(
          label: '去开启',
          color: AppColors.primary,
          textColor: Colors.white,
          onTap: () => AppUpdate.openInstallSettings(),
        ),
        const SizedBox(height: 9),
        AppDialogButton(label: '改用浏览器下载', onTap: _openBrowser),
      ],
    );
  }

  Widget _step(int index, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFF3EEFE),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$index',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _downloading() {
    final pct = (_progress * 100).clamp(0, 100).toStringAsFixed(0);
    final gotMB = (_received / 1048576).toStringAsFixed(1);
    final totalMB = (_total / 1048576).toStringAsFixed(1);
    final eta = _etaText();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 16),
        const Text(
          '正在下载新版本',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          '$pct%',
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: AppColors.primary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 8,
            child: Stack(
              children: [
                Container(color: const Color(0xFFEFEAF8)),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: _progress.clamp(0.0, 1.0),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            Text(
              '$gotMB / $totalMB MB',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textTertiary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const Spacer(),
            if (eta.isNotEmpty)
              Text(
                eta,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textTertiary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        // 下载是不可中断的 Future，这里给「取消」等于骗人：
        // 点了按钮下载仍在后台跑，白费流量。所以只提示，不放假按钮。
        const Text(
          '请保持页面打开，下载完成后会自动调起安装',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            height: 1.6,
            color: AppColors.textTertiary,
          ),
        ),
      ],
    );
  }

  Widget _installing() {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: 26),
        SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.primary,
          ),
        ),
        SizedBox(height: 16),
        Text(
          '正在唤起系统安装…',
          style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
        ),
        SizedBox(height: 6),
        Text(
          '若没有反应，回到桌面看一眼是否被系统拦下',
          style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
        ),
        SizedBox(height: 26),
      ],
    );
  }

  Widget _failed() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 18),
        Container(
          width: 48,
          height: 48,
          decoration: const BoxDecoration(
            color: Color(0xFFFFF1F2),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.error_outline_rounded,
            size: 24,
            color: AppColors.danger,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          '这次没成功',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _error,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12.5,
            height: 1.6,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 16),
        AppDialogButton(
          label: '重试',
          color: AppColors.primary,
          textColor: Colors.white,
          onTap: _download,
        ),
        const SizedBox(height: 9),
        AppDialogButton(label: '浏览器下载', onTap: _openBrowser),
        if (!widget.forced) ...[
          const SizedBox(height: 4),
          _textAction('稍后', () => Navigator.of(context).pop(), 13),
        ],
      ],
    );
  }

  Widget _textAction(
    String label,
    VoidCallback onTap,
    double fontSize, {
    Color color = AppColors.textSecondary,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Text(label, style: TextStyle(fontSize: fontSize, color: color)),
      ),
    );
  }
}
