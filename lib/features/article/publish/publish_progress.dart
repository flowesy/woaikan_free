import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// 上传进度界面。
///
/// 两种形态刻意做得不一样，因为它们要解决的问题不同：
///
///  - **图文**：9 张图，用户关心的是「哪张传上去了、哪张卡住了」。
///    所以要看得见每一格的状态，用贴底的卡片，不遮挡上面的正文。
///  - **视频**：只有一个大文件，用户唯一想知道的是「还要多久」。
///    所以全屏、一个大数字、一条剩余时间，其他一律不显示。
class UploadSpeedometer {
  DateTime? _last;
  int _lastSent = 0;
  double _bytesPerSec = 0;

  /// 指数平滑系数。取 0.35 是折中：
  /// 太大（跟得慢）在弱网掉速时剩余时间会一路偏乐观；
  /// 太小（跟得快）数字会来回跳，看起来像在抽风。
  static const double _alpha = 0.35;

  double get bytesPerSec => _bytesPerSec;

  /// 重新开始测速（重试时会换一批字节，旧的速率没有参考价值）。
  void reset() {
    _last = null;
    _lastSent = 0;
    _bytesPerSec = 0;
  }

  void tick(int sent) {
    final now = DateTime.now();
    final last = _last;
    if (last == null) {
      _last = now;
      _lastSent = sent;
      return;
    }
    final ms = now.difference(last).inMilliseconds;
    // 间隔太短算出来的速度噪声极大，直接忽略这一次采样。
    if (ms < 120) return;
    final deltaBytes = sent - _lastSent;
    if (deltaBytes <= 0) return;

    final instant = deltaBytes * 1000 / ms;
    _bytesPerSec = _bytesPerSec <= 0
        ? instant
        : _bytesPerSec * (1 - _alpha) + instant * _alpha;
    _last = now;
    _lastSent = sent;
  }

  /// 剩余时间。速度还没测出来（刚开始那 100 毫秒）时返回 null，
  /// 界面就别显示「剩余 0 秒」这种一眼假的数字。
  Duration? remaining(int total, int sent) {
    if (_bytesPerSec <= 0 || total <= 0) return null;
    final left = (total - sent).clamp(0, total);
    final secs = left / _bytesPerSec;
    if (secs <= 0) return Duration.zero;
    if (secs > 3600) return null;
    return Duration(seconds: secs.round());
  }
}

/// 把字节数写成「12.4 MB」这种人话。
String humanBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(2)} GB';
}

/// 把剩余时间写成「38 秒」/「2 分 10 秒」。超过一小时就只写「1 小时以上」。
String humanRemaining(Duration d) {
  if (d.inSeconds <= 1) return '马上就好';
  if (d.inSeconds < 60) return '约 ${d.inSeconds} 秒';
  if (d.inMinutes < 60) {
    final s = d.inSeconds % 60;
    return s == 0 ? '约 ${d.inMinutes} 分钟' : '约 ${d.inMinutes} 分 $s 秒';
  }
  return '1 小时以上';
}

/// 图文上传时贴在底部的卡片。
///
/// 为什么不做成居中弹窗：图片还在传的时候，用户往往想再看一眼正文写得对不对。
/// 卡片贴底、只占三分之一屏，上面照样能滚。
class ImageTextUploadCard extends StatelessWidget {
  const ImageTextUploadCard({
    super.key,
    required this.slots,
    required this.progress,
    required this.sentBytes,
    required this.totalBytes,
    required this.phase,
    this.remaining,
  });

  final List<UploadSlot> slots;
  final double progress;
  final int sentBytes;
  final int totalBytes;
  final String phase;
  final Duration? remaining;

  @override
  Widget build(BuildContext context) {
    final doneCount = slots.where((s) => s.done).length;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 24,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    phase,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 1),
                    child: Text(
                      slots.isEmpty ? '' : '$doneCount / ${slots.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${(progress * 100).clamp(0, 100).toStringAsFixed(0)}%',
                    style: const TextStyle(
                      fontSize: 22,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 渐变进度条：比默认的 Material 进度条细一半，颜色是品牌紫。
              _GradientBar(value: progress),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    '${humanBytes(sentBytes)} / ${humanBytes(totalBytes)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textTertiary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    remaining == null ? '正在估算…' : '剩余 ${humanRemaining(remaining!)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
              ),
              if (slots.isNotEmpty) ...[
                const SizedBox(height: 14),
                // 9 格：每格 60，一行放 5 个、两行放完。
                // 比 3×3 的九宫格矮一半，但每张图都看得清状态。
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < slots.length; i++)
                      _SlotTile(index: i + 1, slot: slots[i]),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 一格的上传状态。
class UploadSlot {
  const UploadSlot({
    this.thumbPath = '',
    this.progress = 0,
    this.done = false,
    this.failed = false,
  });

  final String thumbPath;
  final double progress;
  final bool done;
  final bool failed;
}

class _SlotTile extends StatelessWidget {
  const _SlotTile({required this.index, required this.slot});

  final int index;
  final UploadSlot slot;

  @override
  Widget build(BuildContext context) {
    final size = 60.0;
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (slot.thumbPath.isNotEmpty)
              Image.file(
                File(slot.thumbPath),
                fit: BoxFit.cover,
                // 60 逻辑像素的格子，按 3 倍屏解码 180 就够了。
                // 不限制的话，9 张原图会各按原尺寸解码，涨几十兆内存。
                cacheWidth: 180,
                errorBuilder: (context, e, s) =>
                    Container(color: const Color(0xFFF3F1F9)),
              )
            else
              Container(color: const Color(0xFFF3F1F9)),

            if (!slot.done)
              ColoredBox(color: Colors.black.withValues(alpha: 0.42)),

            if (!slot.done && !slot.failed)
              Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    value: slot.progress > 0 ? slot.progress : null,
                    strokeWidth: 2.2,
                    backgroundColor: Colors.white24,
                    color: Colors.white,
                  ),
                ),
              ),

            if (!slot.done && !slot.failed && slot.progress > 0)
              Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Text(
                    '${(slot.progress * 100).round()}',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),

            if (slot.done)
              Align(
                alignment: Alignment.topRight,
                child: Container(
                  margin: const EdgeInsets.all(3),
                  width: 16,
                  height: 16,
                  decoration: const BoxDecoration(
                    color: AppColors.success,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_rounded,
                      size: 11, color: Colors.white),
                ),
              ),

            if (slot.failed)
              Container(
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.35),
                  border: Border.all(color: AppColors.danger, width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.priority_high_rounded,
                    color: Colors.white, size: 20),
              ),
          ],
        ),
      ),
    );
  }
}

/// 视频上传时铺满全屏的进度。
///
/// 全屏而不是弹窗：一个大文件要传几分钟，弹窗会让人以为「点了就要等，
/// 不能干别的」；全屏反而把预期说清楚了 —— 这一屏就是这件事本身。
class VideoUploadOverlay extends StatelessWidget {
  const VideoUploadOverlay({
    super.key,
    required this.progress,
    required this.sentBytes,
    required this.totalBytes,
    required this.phase,
    this.remaining,
  });

  final double progress;
  final int sentBytes;
  final int totalBytes;
  final String phase;
  final Duration? remaining;

  @override
  Widget build(BuildContext context) {
    final pct = (progress * 100).clamp(0, 100);

    return ColoredBox(
      color: AppColors.videoBg,
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 3),
            // 大环 + 中间大号百分比
            SizedBox(
              width: 236,
              height: 236,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(236, 236),
                    painter: _GradientRingPainter(value: progress),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            pct.toStringAsFixed(0),
                            style: const TextStyle(
                              fontSize: 68,
                              height: 1,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text(
                              '%',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w500,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        remaining == null ? '正在估算…' : humanRemaining(remaining!),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 34),
            Text(
              phase,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${humanBytes(sentBytes)} / ${humanBytes(totalBytes)}',
              style: const TextStyle(
                fontSize: 12.5,
                color: Colors.white38,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const Spacer(flex: 4),
            Container(
              margin: const EdgeInsets.fromLTRB(28, 0, 28, 26),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline_rounded,
                      size: 15, color: Colors.white38),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '上传中请不要退出，退出会中断这次上传',
                      style: TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 细渐变进度条。
class _GradientBar extends StatelessWidget {
  const _GradientBar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: Stack(
          children: [
            const Positioned.fill(
              child: ColoredBox(color: Color(0xFFF1EDFA)),
            ),
            FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: const DecoratedBox(
                decoration: BoxDecoration(gradient: AppColors.brandGradient),
                child: SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 视频那圈的渐变光环。
///
/// 不用 CircularProgressIndicator：它只能一种颜色，而这一屏是全黑的，
/// 一条灰底白线显得又冷又廉价。紫→粉的渐变和我们首页按钮是同一套。
class _GradientRingPainter extends CustomPainter {
  _GradientRingPainter({required this.value});

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 14) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 轨道
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.08),
    );

    final v = value.clamp(0.0, 1.0);
    if (v <= 0) return;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Color(0xFF8A5AF6), Color(0xFFB07BFF), Color(0xFFF67296)],
        stops: [0.0, 0.55, 1.0],
      ).createShader(rect);

    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * v, false, paint);
  }

  @override
  bool shouldRepaint(covariant _GradientRingPainter old) => old.value != value;
}
