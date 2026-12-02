/// 用户等级换算：1~100 级，满级 100000 自然获得（`user_points.earned_auto`）。
///
/// 为什么在客户端而不是后端或数据库：
/// 见 `协作规则与禁改清单.md` §五之三「开发期原则」。App 未正式发布，
/// 不考虑「改阈值要发版」的成本，所以阈值就是这里的一张常量表，
/// 后端只负责把 `earnedAuto` 发下来。**不要为此建表或加 level 字段。**
///
/// 阈值生成方式（改曲线时按这个公式重算整张表，不要零散改单个值）：
///   min(n) = round(100000 × ((n-1)/99)^2.602)
/// 前 10 级一共只要 195 分（只签到约 13 天），Lv100 = 100000。
/// 级差从 1 单调增到 2607，没有倒挂。
library;

/// 每一级的入门门槛，下标 0 即 Lv.1。
///
/// 只统计「用户自己挣的」爱看点（后端 `earned_auto`），不含后台人工补偿，
/// 所以花掉爱看点不会掉级。
const List<int> kLevelMins = <int>[
  0, 1, 4, 11, 24, 42, 68, 101, 144, 195,
  257, 329, 412, 508, 616, 737, 872, 1021, 1185, 1364,
  1558, 1769, 1997, 2242, 2504, 2785, 3084, 3402, 3740, 4097,
  4475, 4874, 5294, 5735, 6198, 6684, 7192, 7724, 8279, 8857,
  9461, 10088, 10741, 11419, 12123, 12853, 13610, 14393, 15204, 16042,
  16907, 17801, 18724, 19675, 20656, 21666, 22706, 23776, 24877, 26008,
  27171, 28365, 29591, 30849, 32139, 33462, 34819, 36208, 37631, 39088,
  40579, 42105, 43665, 45261, 46892, 48559, 50261, 52000, 53776, 55588,
  57438, 59325, 61249, 63212, 65213, 67252, 69330, 71447, 73604, 75800,
  78036, 80312, 82629, 84986, 87385, 89824, 92305, 94828, 97393, 100000,
];

/// 最高等级。超过满级门槛仍然停在 100 级，不再往上。
const int kMaxLevel = 100;

/// 满级所需自然获得，等于表里最后一个值。
int get kMaxLevelPoints => kLevelMins.last;

/// 按自然获得算等级，返回 1~100。
///
/// 二分查找最后一个 `min <= earned` 的档位；`earned <= 0` 直接是 1 级，
/// 不返回 0——「没有任何爱看点」的用户也是 1 级，界面上不会出现 Lv.0。
int levelOf(int earned) {
  if (earned <= 0) return 1;
  if (earned >= kLevelMins.last) return kMaxLevel;
  var lo = 0;
  var hi = kLevelMins.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (kLevelMins[mid] <= earned) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo + 1;
}

/// 某一级的入门门槛。等级越界时夹到 1~100，不抛异常。
int levelMin(int level) {
  if (level <= 1) return kLevelMins.first;
  if (level >= kMaxLevel) return kLevelMins.last;
  return kLevelMins[level - 1];
}

/// 升到下一级所需的总分；已满级返回 0，调用方据此显示「已满级」。
int nextLevelAt(int level) {
  if (level >= kMaxLevel) return 0;
  final next = level <= 0 ? 1 : level;
  return kLevelMins[next];
}

/// 当前等级内的进度，0.0~1.0。满级恒为 1.0。
double levelProgress(int earned) {
  final lv = levelOf(earned);
  final next = nextLevelAt(lv);
  if (next == 0) return 1;
  final base = levelMin(lv);
  final span = next - base;
  if (span <= 0) return 1;
  final v = (earned - base) / span;
  if (v <= 0) return 0;
  if (v >= 1) return 1;
  return v;
}

/// 等级档位：0~9，每 10 级一档（1-10、11-20 … 91-100）。
///
/// 只用来选配色，不参与任何数值计算。放这里而不是配色文件，
/// 是因为它只跟等级有关、跟界面无关，能脱离 widget 直接测边界。
int tierOf(int level) {
  final lv = level.clamp(1, kMaxLevel);
  return (lv - 1) ~/ 10;
}

/// 等级一览要显示的那几级，默认 5 行。
///
/// 当前级固定落在**下数第二行**：上面两行是已经走过的、下面两行是还没到的，
/// 用户一眼能看出"从哪来、到哪去"。首尾越界时向另一侧补满，
/// 这样行数恒定、卡片高度不变——否则每次升级页面都会抖一下。
List<int> levelWindow(int level, {int size = 5}) {
  final lv = level.clamp(1, kMaxLevel);
  final n = size < 1 ? 1 : size;
  var start = lv - 2;
  if (start < 1) start = 1;
  if (start + n - 1 > kMaxLevel) start = kMaxLevel - n + 1;
  if (start < 1) start = 1;
  return [for (var i = start; i < start + n; i++) i];
}

/// 还差多少分升级；已满级返回 0。
int pointsToNextLevel(int earned) {
  final next = nextLevelAt(levelOf(earned));
  if (next == 0) return 0;
  final gap = next - earned;
  return gap > 0 ? gap : 0;
}
