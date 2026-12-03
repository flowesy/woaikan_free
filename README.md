<div align="center">

<img src="assets/branding/app_icon.png" width="120" alt="我爱看">

# 我爱看

**一个把图文、视频、圈子与人放在一起的安卓社区。**

看到好内容就存下来，遇到同好就关注，想说什么就评论——从浏览到互动，都在同一个 App 里完成。

![License](https://img.shields.io/badge/license-MIT-blue.svg)
![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B.svg?logo=flutter&logoColor=white)
![Platform](https://img.shields.io/badge/platform-Android-3DDC84.svg?logo=android&logoColor=white)

[功能](#一它能做什么) · [快速开始](#二快速开始) · [必须改三处](#三开始前必须改三处) · [项目结构](#四项目结构) · [技术栈](#五技术栈) · [文档](#七文档)

</div>

---

## 一、它能做什么

<div align="center">
  <img src="docs/images/screens/02-home.jpg" width="196" alt="首页推荐瀑布流">
  <img src="docs/images/screens/04-video.jpg" width="196" alt="沉浸式视频">
  <img src="docs/images/screens/03-circles.jpg" width="196" alt="圈子列表">
</div>

### 内容：两种形态，一套体验

- **图文瀑布流**——首页推荐与五个分组（精选图集 / 技术专区 / 生活杂谈 / 官方发布 / 其他），双列自适应；没有配图的帖子会排成一张「文字卡」，标题本身就是内容。
- **沉浸式视频**——全屏单列，视频不是并列的内容类型，而是帖子的一种媒体形态，所以图文和视频能混在同一个信息流里。
- **圈子**——按兴趣分类的圈子列表与详情，点进去看这个圈里的帖子流，发帖时自动带上归属。

### 关系：从看到人，到连上人

- **关注与关注流**——关注感兴趣的人，首页「关注」页按时间看他们发了什么。
- **@ 提及**——发帖和评论都能 @ 已关注的人，被 @ 的人会收到提醒。
- **互动通知**——评论、回复、被 @、被关注，统一收进消息页；底栏红点提醒未读。
- **私信**——WebSocket 实时收发，带 ack、断线回落，支持图片消息。

<div align="center">
  <img src="docs/images/screens/05-messages.jpg" width="220" alt="消息与私信">
</div>

### 创作与分享

- **发布**——图文支持多段文字与图片混排，视频支持选封面与简介；标题必填、40 字以内。
- **评论**——图文详情内联滚动，视频浮层可拖拽；支持楼层回复。
- **分享海报**——一句话 + 封面 + 二维码，在 App 内先看清大图再保存到相册。

<div align="center">
  <img src="docs/images/screens/01-publish.jpg" width="220" alt="发布入口">
</div>

### 体验细节

冷启动开屏、首启协议闸门、相册权限引导、图片放大镜、选圈缓存、视频封面防跳变、更新提示频控——这些不显眼的地方都做了处理。

<div align="center">
  <img src="docs/images/screens/06-profile.jpg" width="220" alt="个人中心">
</div>

### 海报效果

<div align="center">
<img src="docs/images/share-poster.png" width="280" alt="分享海报">
<p><em>海报二维码的内容就是 <code>ApiConfig.shareHost</code> 拼出的链接</em></p>
</div>

---

## 二、快速开始

**不想编译？** 直接装安卓体验包，打开就能看到完整功能：

<div align="center">

[![下载体验包](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-%E5%AE%89%E5%8D%93%E4%BD%93%E9%AA%8C%E5%8C%85-blue?style=for-the-badge)](https://m.qxzhi.com)

<sub>体验包连的是官方服务器，仅用于看效果。要部署自己的，走下面的编译流程。<br>链接失效可进群 814118166 获取。</sub>

</div>

---

**自己编译**：环境要求 Flutter 3（Dart `^3.13.7`）、Android SDK build-tools 36、JDK 21。

> 首次构建前请先完成[第三节](#三开始前必须改三处)的三项配置，否则构建会直接失败。

```bash
git clone https://github.com/flowesy/woaikan_free.git
cd woaikan_free

flutter pub get

flutter build apk --release --split-per-abi \
  --dart-define=API_HOST=https://你的接口域名
```

产物：

```
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

---

## 三、开始前必须改三处

### 1. 包名

`com.example` 是保留域名，无法上架应用商店，必须换成你自己的。

| 位置 | 现值 |
|---|---|
| `android/app/build.gradle.kts` 的 `namespace` 与 `applicationId` | `com.example.woaikan` |
| Kotlin 源码目录 | `android/app/src/main/kotlin/com/example/woaikan/` |
| 6 个 `.kt` 文件的 `package` 行 | `com.example.woaikan` |
| 5 个 MethodChannel 名 | `com.example.woaikan/xxx` |

> MethodChannel 名在 Dart 与 Kotlin 两侧都要改，且必须一致。只改一边不会报错，但对应功能会静默失效（存图、选视频、截封面、QQ 登录、APK 安装）。

### 2. 签名证书

仓库不含证书与口令（安全考虑）。生成属于自己的：

```bash
keytool -genkeypair -v \
  -keystore android/app/keystore/app-release.keystore \
  -alias yourkey \
  -keyalg RSA -keysize 2048 -validity 10950 \
  -storetype PKCS12
```

新建 `android/key.properties`：

```properties
storePassword=你的库口令
keyPassword=你的密钥口令
keyAlias=yourkey
storeFile=keystore/app-release.keystore
```

`storeType` 已在 `build.gradle.kts` 中写死为 `PKCS12`，不要删。后缀是 `.keystore` 时工具会推断成 JKS，报 `Invalid keystore format` 且不说明原因。

> debug 构建同样使用这套签名配置，所以证书没配好时，连 debug 包都出不来。

### 3. 后端地址

**只需要一条域名。** 客户端只有一个 `API_HOST`，所有接口与 WebSocket 共用它。

本仓库只包含 App，服务端以二进制形式发布在 Releases 中。接口地址在编译期注入：

```bash
--dart-define=API_HOST=https://你的接口域名
```

也可以直接改 `lib/api_config.dart` 的 `defaultValue`。默认值是占位域名，不改会导致启动后所有请求失败。

> 除这三项外，还需要改应用名、图标、开屏色、深链 scheme、QQ 互联、分享域名。完整清单见 **[docs/02-改成你的 App](docs/02-改成你的App.md)**。

---

## 四、项目结构

```
lib/
├── main.dart              入口
├── api_config.dart        全项目唯一域名出口
├── app/                   主题、路由、开屏、启动引导
├── core/                  网络、缓存、会话、深链（不画界面）
├── features/              按业务分：auth / shell / home / square / article /
│                          message / profile / settings / point / market /
│                          upload / picker / legal
├── widgets/               跨板块共用组件
android/                   Android 原生层（6 个 MethodChannel）
assets/                    icons / branding / sounds
test/                      测试与截图基准
docs/                      使用与二次开发文档
tool/                      代码生成脚本
```

一个板块一个目录；`core/` 不画界面，`widgets/` 只放被两个以上板块共用的组件。

---

## 五、技术栈

| 层 | 选型 |
|---|---|
| 客户端 | Flutter 3 + Dart 3 |
| 状态管理 | `ChangeNotifier` / `ValueNotifier`，无第三方状态库 |
| 网络 | `http` + 自建 `ApiClient`（401 刷新、统一错误转译、15s 超时） |
| 本地存储 | `shared_preferences`（会话）+ `sqflite`（聊天记录） |
| 实时通信 | `web_socket_channel` |
| 媒体 | `video_player` + `just_audio` |
| 图片 | COS 直传 + CDN；`image` 负责 JPEG 编码与缩略图 |
| 深链 | `app_links`（App Links + 自定义 scheme 双通道） |
| 相册与文件 | `photo_manager` + `file_picker` |
| 原生桥接 | MethodChannel：安装器 / 相册保存 / 选视频 / 截封面 / QQ 登录 / 设备号 |

依赖刻意保持精简：不引 `dio`、不引 WebView 内核、不引第三方状态管理。

---

## 六、关联项目

- **服务端**：程序以二进制形式发布在 [Releases](https://github.com/flowesy/woaikan_free/releases/latest)，配置模板与建库脚本在 [`server/`](server/README.md)。**按域名授权**，开源版授权免费，进群 814118166 申请。部署见 [docs/03-服务端](docs/03-服务端.md)。
- **分享页**：海报二维码指向 `ApiConfig.shareHost`，官方示例站为 `https://m.qxzhi.com`。这个域名是海报分享的唯一出口，改 `shareHost` 一处即可全部切换，详见 [docs/04](docs/04-客户端连后端.md)。

---

## 七、文档

| 文档 | 讲什么 |
|---|---|
| [docs/01-快速开始](docs/01-快速开始.md) | 环境、依赖、首次构建 |
| [docs/02-改成你的 App](docs/02-改成你的App.md) | 包名、名称、图标、scheme、QQ、证书，逐项清单 |
| [docs/03-服务端](docs/03-服务端.md) | 申请授权、发行版内容、启动步骤、环境要求 |
| [docs/04-客户端连后端](docs/04-客户端连后端.md) | 接口地址、分享域名、App Links、深链 |
| [docs/05-常见问题](docs/05-常见问题.md) | 构建失败、连不上、图标异常 |
| [docs/06-项目结构](docs/06-项目结构.md) | 目录职责与分层约定 |
| [docs/07-配置说明](docs/07-配置说明.md) | 服务端 45 项配置逐项说明 |

---

## 八、许可

[MIT License](LICENSE) © 2026 我爱看

<div align="center">

不想自己部署？进 QQ 群 **814118166** 找群管理，可以协助搭建，优先体验。

此版本为我爱看开源版，pro版请联系QQ群聊：814118166

</div>
