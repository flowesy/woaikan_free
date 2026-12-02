import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 协议同意状态的持久化。
///
/// ## 与 M32 删掉的那个键的区别（改之前务必看完）
///
/// 2026-11-18 曾整体删除过 `privacy_policy_consent`，原因是那个键
/// **默认 false、且全项目只有设置页一个开关能改它**，而它又是「启动查更新 /
/// 弹公告」的前置条件 —— 结果是后台设了公告，用户打开 App 什么都不弹。
///
/// 现在这个键不是一回事：
///
/// | | 旧键 | 本键 |
/// |---|---|---|
/// | 谁写 | 设置页的一个假开关 | **首启闸门本身**，不同意就进不去 |
/// | 默认 | false，可能永远是 false | 无记录即「未同意」，必须走完弹框 |
/// | 卡什么 | 公告与更新检查 | 整个 App 的进入（不含任何业务请求） |
/// | 能不能绕过 | 能（不勾也照常进） | 不能（未同意时不构建 Navigator） |
///
/// 所以不要再按 M32 的口径把它删掉。
class LegalStore {
  LegalStore._();

  /// 当前协议版本。
  ///
  /// 只有**正文有实质变更**（收集范围、共享对象、责任条款）时才 +1：
  /// 加 1 会让所有用户下次启动重新看到同意弹框。改错别字不要动它。
  static const int version = 1;

  static const String _keyVersion = 'legal.accepted.version';

  /// 已同意到的版本号，0 = 没同意过。内存里存一份，首帧就能判断。
  static int _accepted = 0;

  /// 测试用开关：widget / golden 测试里置 true 直接放行。
  ///
  /// 与 `ChatWs.enabled` / `ChatAlert.audioEnabled` / `OfflinePrompt.enabled`
  /// 同一套做法 —— 没有这个开关，所有 golden 都会卡在卡片上。
  static bool debugForceAccepted = false;

  /// 是否已同意当前版本。gate 与启动检查都只看这一个判断。
  static bool get accepted => debugForceAccepted || _accepted >= version;

  /// 冷启动读盘。必须在 `runApp` 之前 await 完，
  /// 否则首帧会先渲染首页再弹卡片，出现「闪一帧」的合规空窗。
  static Future<void> bootstrap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _accepted = prefs.getInt(_keyVersion) ?? 0;
    } catch (_) {
      // 读不到就当没同意：宁可多弹一次，也不要漏掉一次知情同意。
      _accepted = 0;
    }
  }

  /// 记录同意。
  ///
  /// **内存先置位**（同步），落盘异步进行：用户点完按钮应当立刻进 App，
  /// 不该等一次磁盘写。极端情况下进程在落盘前被杀，下次启动会再弹一次 ——
  /// 这是重复弹，不是绕过，可以接受。
  static Future<void> accept() async {
    _accepted = version;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keyVersion, version);
    } catch (_) {
      // 落盘失败也不回滚内存：本次会话已经放行，下次启动重弹即可。
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _accepted = 0;
    debugForceAccepted = false;
  }
}
