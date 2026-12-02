# 02 · 改成你的 App

这一篇是二次开发的核心清单。**九项改完，这个 App 才算真正属于你。**

改之前先做一次全局搜索，确认要动的范围：

```bash
grep -rn "我爱看" lib/ android/ | wc -l          # 品牌名出现处数
grep -rn "com.example.woaikan" lib/ android/ | wc -l   # 包名出现处数
```

---

## 一、包名

包名是 Android 判断「是不是同一个 App」的唯一依据。改它就是新 App，可与原版共存；不改则覆盖安装、数据混用。

### 1.1 改 gradle（2 处）

`android/app/build.gradle.kts`：

```kotlin
namespace = "com.yourcompany.yourapp"
applicationId = "com.yourcompany.yourapp"
```

两处必须完全一致。

### 1.2 改 Kotlin 目录与 package 行

```
android/app/src/main/kotlin/com/example/woaikan/   →   com/yourcompany/yourapp/
```

目录移动后，6 个 `.kt` 文件首行的 `package` 要同步改：

```kotlin
package com.yourcompany.yourapp
```

文件清单：`MainActivity.kt`、`GallerySaver.kt`、`Installer.kt`、`QqAuth.kt`、`SafVideo.kt`、`ThumbnailExtractor.kt`。

### 1.3 改 MethodChannel 名（最容易漏）

5 个通道名里含包名，**Dart 与 Kotlin 两侧必须同时改，且完全一致**：

| 通道 | Kotlin 位置 | Dart 位置 |
|---|---|---|
`com.example.woaikan/installer` | `Installer.kt` 的 `CHANNEL` 常量 | `lib/core/app_update.dart` |
`com.example.woaikan/gallery` | `GallerySaver.kt` | `lib/features/article/parse/gallery_saver.dart` |
`com.example.woaikan/qq_auth` | `QqAuth.kt` | `lib/features/auth/qq_auth.dart` |
`com.example.woaikan/saf` | `SafVideo.kt` | `lib/features/article/publish/native_video.dart` |
`com.example.woaikan/thumbnail` | `ThumbnailExtractor.kt` | 同上 |

另有一个 `aikan/device`（`MainActivity.kt` + `lib/core/device_id.dart`）不含包名，可以不动。

> **只改一边不会报错**。表现是「点了没反应」：存图、选视频、截封面、QQ 登录、检查更新，这五项会静默失效。

### 1.4 验证

```bash
flutter build apk --debug
aapt2 dump badging build/app/outputs/flutter-apk/app-debug.apk | head -1
```

第一行应显示你新的 `package: name='...'`。

---

## 二、应用名

### 2.1 桌面显示名

`android/app/src/main/AndroidManifest.xml`：

```xml
<application
    android:label="你的应用名"
```

### 2.2 页面内品牌名

项目里「我爱看」出现在约 40 处，主要是：登录页、分享面板、海报品牌块、协议页、设置页、关于页、相册目录提示。

批量替换：

```bash
# 先看清单，确认没有误伤
grep -rln "我爱看" lib/

# Linux/macOS
grep -rl "我爱看" lib/ | xargs sed -i 's/我爱看/你的应用名/g'

# Windows Git Bash 同样可用；PowerShell 用 (Get-Content ...) -replace
```

**不要漏**：`lib/features/article/share_sheet.dart` 与 `lib/widgets/poster/poster_brand_block.dart` 里的宣传语（默认「年轻人的社区」），也属于品牌，建议一起改。

---

## 三、图标

### 3.1 需要准备的文件

```
android/app/src/main/res/
├── mipmap-mdpi/ic_launcher.png          48×48
├── mipmap-hdpi/ic_launcher.png          72×72
├── mipmap-xhdpi/ic_launcher.png         96×96
├── mipmap-xxhdpi/ic_launcher.png        144×144
├── mipmap-xxxhdpi/ic_launcher.png       192×192
├── mipmap-mdpi/ic_launcher_fg.png       108×108   （自适应前景）
├── mipmap-hdpi/ic_launcher_fg.png       162×162
├── mipmap-xhdpi/ic_launcher_fg.png      216×216
├── mipmap-xxhdpi/ic_launcher_fg.png     324×324
├── mipmap-xxxhdpi/ic_launcher_fg.png    432×432
└── 同尺寸的 ic_launcher_bg.png（自适应背景，纯色或纹理）
```

`mipmap-anydpi-v26/ic_launcher.xml` 引用前景与背景，**不要改**。

### 3.2 两条要求

1. **前景内容只占画布中间 2/3**。Android 8+ 会把前景裁成圆形/方形/水滴，安全区是中心 72/108，铺满会被切边。
2. **源图必须是 PNG 透明底**。JPG 没有透明通道，前景会带一圈白边，圆角裁切后非常明显。

### 3.3 生成方法

任选其一：

- 用 Android Studio 的 Image Asset 生成器（右键 `res` → New → Image Asset），最省事
- 用在线工具或 ImageMagick 批量缩放
- 自己写脚本按上表尺寸输出

### 3.4 顺带改的东西

| 项 | 位置 | 说明 |
|---|---|---|
开屏底色 | `res/values/colors.xml` 的 `splash_bg` | 要与 Flutter 开屏 `lib/app/boot_splash.dart` 的 `Color(0xFFFAFAFA)` 一致，否则首帧会闪一下变色 |
海报 logo | `assets/branding/app_icon.png` | 分享海报底部品牌块用的图，通常与应用图标同源 |

---

## 四、深链 scheme

项目默认用 `aikan`，改动点共 5 处：

| 位置 | 内容 |
|---|---|
`AndroidManifest.xml` | `<data android:scheme="aikan" android:host="invite" />` 等三行 |
`AndroidManifest.xml` | App Links 的 `android:host`（HTTPS 部分，见 04 篇） |
`lib/core/deep_links.dart` | `if (uri.scheme == 'aikan')` 两处 |

```bash
grep -rn "aikan" lib/ android/    # 确认全部命中位置
```

> 改完要保证 Manifest 三行与 Dart 两处一致。只改一半会导致「点邀请链接没反应」。

---

## 五、QQ 登录

QQ 互联的 AppID 绑定「包名 + 签名」，换任何一项都需要在[腾讯开放平台](https://connect.qq.com)重新申请。

改动点两处，**必须同步**：

```kotlin
// android/app/src/main/kotlin/.../QqAuth.kt
private const val APP_ID = "你的AppID"
```

```xml
<!-- android/app/src/main/AndroidManifest.xml -->
<data android:scheme="tencent你的AppID" />
```

scheme 的格式是 `tencent` + AppID，少一个字都回不到 App。

不需要 QQ 登录的话，最干净的做法是直接删掉 `QqAuth.kt`、Manifest 里的 `AuthActivity` 与 `AssistActivity` 两段、以及登录页的 QQ 按钮。

---

## 六、签名证书

见 [01-快速开始 · 第三节](01-快速开始.md#三配置证书构建前必须做)。三个要点：

1. 有效期给足（建议 25–30 年），证书丢了这个 App 就永远无法更新
2. `storeType` 必须是 `PKCS12`
3. 证书与 `key.properties` **不要提交到版本库**（`.gitignore` 已排除）

---

## 七、分享域名

海报二维码的唯一出口是 `lib/api_config.dart`：

```dart
static const String shareHost = 'https://share.example.com';
```

改成你自己的域名即可。改完后，帖子分享、邀请码、海报二维码会全部跟着变，不需要改其他地方。

官方示例站是 `https://m.qxzhi.com`，可以先扫一张海报看看效果。

---

## 八、相册目录名

用户存图后，图片落在 `DCIM/我爱看app/`。

```kotlin
// android/app/src/main/kotlin/.../GallerySaver.kt
private const val FOLDER = "我爱看app"
```

Dart 侧还有一处提示文案：

```dart
// lib/features/article/parse/parse_page.dart
'已保存 $saved 项到相册「我爱看app」'
```

两处要一致，否则用户看到的目录名和提示对不上。

---

## 九、验收清单

改完逐项过一遍：

- [ ] 装到手机，桌面图标与名字正确
- [ ] 设置 → 关于，版本号显示正常
- [ ] 登录、发帖、评论、私信可正常走通（需要服务端）
- [ ] **存图到相册**成功，目录名正确
- [ ] **选视频**能拉起草稿，**视频封面**能截出来
- [ ] **QQ 登录**能拉起授权页并回到 App（若保留 QQ 登录）
- [ ] 点分享海报，二维码扫码后能打开你的分享站
- [ ] `flutter analyze` 无 issue

中间四项对应 MethodChannel，是改包名后最容易出问题的地方。

---

<div align="center">

此版本为我爱看开源版，pro版请联系QQ群聊：814118166

</div>
