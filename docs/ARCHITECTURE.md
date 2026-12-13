# ShuYo 客户端架构说明

本文介绍 ShuYo 客户端的代码组织、核心数据流、平台扩展与测试入口，帮助新贡献者快速理解整体设计并在改动时保持职责边界清晰。

> 本文聚焦客户端架构与公开边界，测试编写方式见 [test/README.md](../test/README.md)，界面文案规范见 [COPYWRITING.md](COPYWRITING.md)，触控反馈见 [TOUCH_FEEDBACK.md](TOUCH_FEEDBACK.md)。

## 1. 总体定位与分层

ShuYo 基于 Flutter（Dart）构建，覆盖 Android、iOS 与 iPadOS，原生侧以 Kotlin 与 Swift 承载系统级能力（桌面小组件、早课闹钟、实时活动、图片保存与 iOS 定位）。

项目刻意保持轻依赖，不引入重型第三方状态管理框架：
- 页面状态以 `StatefulWidget` 为主，跨组件共享的小范围可观察状态使用 `ValueNotifier`；
- 业务规则、网络访问与本地缓存沉淀在 `core/` 与 `data/`，通过构造函数注入给页面与仓库，便于在无校园网环境下用测试替身或离线演示数据集完整运行。

```mermaid
flowchart TD
    Entry["lib/main.dart + lib/app/ (ShuYoApp / AppShell)"]
    Features["lib/features/ (页面与交互)"]
    Shared["lib/shared/ (主题 / 自适应布局 / 错误格式化 / 通用组件)"]
    Repos["lib/data/repositories/ & lib/data/demo/ (缓存协调与离线演示)"]
    Services["lib/data/services/ (API 客户端 / 解析器 / 会话与存储 / 平台桥接)"]
    Core["lib/core/ (纯规则 / 路由解析 / 常量 / 异常接口)"]
    Native["ios/ & android/ (小组件 / 早课闹钟 / 实时活动 / 定位 / 相册)"]

    Entry --> Features
    Features --> Shared
    Features --> Repos
    Repos --> Services
    Features --> Core
    Repos --> Core
    Services --> Core
    Services --> Native
```

依赖方向保持自上而下：`core/` 不依赖 `data/` 或 UI；`data/` 不依赖 `features/`；`shared/` 只放跨模块复用的纯界面与格式化能力。

## 2. 目录结构与职责

| 路径 | 职责 |
| --- | --- |
| `lib/main.dart` | 应用入口：初始化 iOS App Group、执行数据迁移、预读启动主题与自定义背景后启动 `ShuYoApp`。 |
| `lib/app/` | `ShuYoApp` 负责启动加载、主题注入与引导切换；`AppShell` 持有主导航框架、登录与 WebVPN 状态协调、后台静默刷新与演示模式切换。 |
| `lib/core/` | 无 UI、无 IO 的纯规则与常量，包括标签页定义（`AppTab`）、本科/研究生体系差异（`CampusSystem`）、校内服务路由描述（`CampusServiceRoute` / `*_url_resolver.dart`）、更新策略与 `UserFacingException`。 |
| `lib/data/models/` | 不可变业务数据模型与序列化逻辑（课表、多学期课表集合、学业进度与排名、公告、校园卡、空教室、校园地图、课评、动态口令、首页布局等）。 |
| `lib/data/services/` | 具体协议与 IO 实现：HTTP 客户端、HTML/JSON 解析器、Cookie 与凭据存储、本地缓存、系统通知/闹钟/小组件服务。 |
| `lib/data/repositories/` | 面向页面的数据入口，负责组合远端客户端与本地缓存（如缓存优先读取、刷新回写、失败保留旧快照）。 |
| `lib/data/demo/` | 完整的离线演示仓库与只读数据集（`DemoDataBundle`），从 `assets/demo/` 加载样本，不发起任何真实网络请求。 |
| `lib/features/` | 按业务域划分的页面与模块：`auth`（登录/企业微信扫码）、`onboarding`（首次引导与账号管理）、`home`（首页、课表、课表分享、学业、校园通知公告、校历、校园卡、空教室、动态口令、应用内通知与提示）、`rate`（课评）、`library_booking`（图书馆预约）、`campus_map`（离线校园地图）、`settings`（设置、主题、隐私、身份认证、反馈、关于）。 |
| `lib/shared/` | 跨模块基础件：自适应断点与分栏容器（`layout/`）、主题令牌与自定义背景（`theme/`）、页面转场（`navigation/`）、用户报错格式化（`UserErrorMessage`）与公共组件（`widgets/`）。 |
| `tool/` | 仓库维护脚本（如 `tool/update_contributors.dart`，用于离线更新应用内展示的贡献者快照）。 |

## 3. 核心横切机制

### 3.1 账户体系、本科/研究生分流与会话恢复

- **培养体系分流（`CampusSystem`）**：
  - 本科生系统（`undergraduate`）开放全部 4 个主标签：首页、课评、学业、日程；
  - 研究生系统（`graduate`）仅开放首页与日程，使用独立的 `GraduateScheduleApiClient` 与 `GraduateSessionStore`。
- **统一认证与多业务会话复用**：本科生登录通过统一认证与 `eportal` 门户（`AcademicNativeAuthService.forUndergraduatePortal`）建立 SSO 会话（`ShuSsoSessionStore`）与 `eportal` 访问令牌，不依赖教务系统连通性；教务、校园卡、动态口令、图书馆预约等业务按需换取各自会话，支持账号密码与企业微信登录（`WeComAuthService`）。登录后在后台按需同步课表、学业与排名，页面通过 `ValueNotifier<bool>` 感知后台同步状态并避免重复触发。
- **无感恢复与降级**：业务请求遇到登录失效（例如教务返回 901 或跳转至登录页）时，优先通过 `requestWithAcademicSessionRecovery` 或 `UnifiedAccountService.recoverWebVpn` 静默复用 SSO 恢复会话；后台预热或弱网失败不清除主校园登录态，仅在无法恢复 SSO 时提示重新登录。

### 3.2 网络路由与 WebVPN 边界

校内服务的域名映射与通道选择由 `CampusServiceRoutes`（`lib/core/campus_service_route.dart`）、`CampusRouteController`、`WebVpnGatewayService` 与各业务 `*_url_resolver.dart` 协同管理，避免在页面或业务客户端里散落拼接地址：

- **直连优先与按需回退**：全局 WebVPN 开关控制「直连不可用时是否通过 WebVPN 访问校内服务」（登录后默认开启，并尊重用户的显式关闭选择）。支持 WebVPN 的服务（教务 `jwxt`、空教室、动态口令、图书馆 `there`）统一优先尝试直连；直连失败时由 `CampusRouteController` 记录短时不可达状态，并在开关开启且 WebVPN 服务可用时回退至 WebVPN 代理。
- **教务双桶会话隔离（`AcademicAuthService`）**：教务直连与 WebVPN 代理各自维护独立的 Cookie 缓存桶（`academic.auth.cached_cookies.direct` 与 `academic.auth.cached_cookies.jwxt_webvpn`），与门户 `webvpn-token` 隔离，避免切换通道时互相覆盖会话。
- **空教室与动态口令**：空教室在 `ClassroomAccessWindow` 中维护校外开放时段（每日 07:00–23:00）的提示判断，页面内的「尝试直连」通过 `CampusRouteController.preferDirect` 仅作用于空教室服务本身，不改动全局 WebVPN 开关；动态口令（`OtpUrlResolver`）与空教室共享同一套按需回退策略。
- **图书馆预约与直连专用服务**：`LibraryBookingPage` 统一适配 `ThereBookingClient`（支持直连与 WebVPN 回退）和 `ChaoxingBookingClient`（通过 `ChaoxingBookingAdapter` 对齐接口，固定直连）；预约、签到、取消等写操作锁定当前已验证的传输通道，不跨通道重试。研究生系统（`yjs`）与门户/校园卡（`eportal`）同样固定直连。

### 3.3 校内服务与 ShuYo 自建服务边界

| 来源 | 涵盖模块 | 说明 |
| --- | --- | --- |
| 学校公开/校内系统 | 课表、学业修读与排名、空教室、校园卡、动态口令、图书馆预约、用户点开的公告正文、校历 | 客户端直接与学校对应系统（或在直连不可达时经学校 WebVPN 网关）交互，凭据与业务会话仅保存在用户本机。 |
| ShuYo 服务（`api.shuyo.work`） | 课评、课表分享、学生身份认证、应用反馈、系统公告与更新检查 | 仅在用户主动使用相关功能或检查公告/更新时请求，涉及写入与分享的操作通过 `StudentIdentityService` 校验学生身份（本科生优先使用 `eportal` 访问令牌核验，同时支持 `jwxt` 与研究生 `yjs` 会话）。 |
| ShuYo 静态站点（`shuyo.work`） | 学校与学院的公开公告索引 | 只读静态文件，不发送账户凭据或关注列表。请求路径包含所读取的来源标识。 |
| 纯离线本地资源 | 校园地图（`assets/campus_map/`）、图书馆规则与问答（`assets/library_booking/`）、演示数据（`assets/demo/`）、贡献者快照（`assets/contributors/`） | 随应用打包，无网络也可使用。 |

[通知公告](../lib/data/repositories/announcement_repository.dart)与左上角的 ShuYo 系统公告相互独立。首页只显示「我的关注」中最新一条公告的标题。列表保留来源和日期，按日期倒序、按原文链接去重。演示模式完全离线。

- 本科生系统默认关注上海大学官网、本科生院、本科生处；研究生系统默认关注上海大学官网、研究生工作部、研究生院·培养管理。关注列表在本机按系统分别保存，切换系统时复用公开公告缓存。手动取消全部关注后不会恢复默认值。
- 仅通过「通知公告」右上角菜单中的星标管理关注。浏览单个来源不改变关注列表。
- 首页和列表共用 `/announcements/v1/manifest.json`（`schema: 1`，`sources` 保存各来源的 SHA-256）。自动检查间隔 1 小时，下拉刷新间隔至少 30 秒，使用 ETag 协商。仅在关注或正在查看的来源有变化时下载 `/<来源 ID>.json?v=<摘要值>`，校验解压后的 UTF-8 文件字节再保存。单个来源未就绪、下载失败或版本不符时保留上次数据。
- 学校列表只由服务端错峰更新。客户端不在故障时改为直连，不会为列表预取正文、图片或附件。点击单条公告才访问相应原文，首页隐藏该模块后不再自动检查。

[校历](../lib/data/repositories/academic_calendar_repository.dart)直接读取本科生院公开页面，不使用校园账户或 WebVPN。首页只读取已保存的学年；打开校历页后按需加载本学年校历、往年列表和图片。学年信息与列表的刷新间隔为 12 小时，离线时可查看已缓存的图片。PDF 由外部应用打开。演示模式不读取这些数据，也不发起校历请求。

### 3.4 本地存储与数据迁移

- **敏感凭据（`SecureAppStore`）**：在 Android / iOS 上通过 `flutter_secure_storage` 写入系统安全存储，保存 SSO、教务直连/WebVPN 双桶 Cookie、WebVPN、`eportal` 令牌、研究生与学生身份会话（`SessionCookieJar`）。针对 iOS 卸载重装后 Keychain 可能残留的问题，首次安装标记（`shuyo.secure_storage.initialized.v1`）会在新安装启动时主动清理旧敏感键，避免继承上一次安装的登录态。
- **非敏感配置与业务缓存**：主题、首页布局、显示偏好、网络偏好、课表/公告/预约缓存等存于 `SharedPreferences` 与应用本地文件目录；演示模式的所有改动只在内存会话内生效，不污染真实账户存储。
- **Schema 迁移（`AppDataMigrationService`）**：在 `main()` 预加载主题之前执行，按版本号清理已下线功能遗留的偏好、缓存目录与 Cookie。

### 3.5 错误处理与文案边界

- 面向用户的业务异常统一实现 [UserFacingException](../lib/core/user_facing_exception.dart)，保留技术字段（如 `statusCode`、`code`）供日志与测试断言使用，而 `message` 只包含用户可读中文提示，不暴露原始 HTTP 状态码或协议术语。
- 校内网络连接异常通过 [AcademicNetworkException](../lib/data/services/academic_network_error.dart) 结合通道类型、超时状态与 WebVPN 可用性映射为明确的校园网或 VPN 引导提示。
- 界面层统一通过 [UserErrorMessage.format](../lib/shared/user_error_message.dart) 格式化任意捕获到的错误，兜底转换 `TimeoutException`、`SocketException`、`HandshakeException`、`ClientException` 等底层异常，避免把原始 Dart 异常字符串直接展示给用户。

## 4. 自适应 UI 与主题体系

### 4.1 窗口尺寸分级与平板适配

`lib/shared/layout/adaptive_layout.dart` 将视口划分为三级窗口类型（`ShuYoWindowClass`）：
- `compact`：手机竖横屏、窄分屏窗口（`width < 720` 或 `height < 640`）；
- `medium`：平板竖屏或中等窗口（`720 <= width < 1000`）；
- `expanded`：平板横屏与大屏画布（`width >= 1000`）。

配合以下共享组件实现同一套业务页面在手机和平板上的差异化呈现：
- `adaptive_navigation.dart`：手机底部导航与大屏悬浮/侧边导航适配；
- `adaptive_split_view.dart`：公告、学业、设置、校园卡等在宽屏下的主从分栏布局；
- `adaptive_presentation.dart`：底部抽屉与平板居中表单弹窗（Form Sheet）自动切换；
- `HomeDashboardPage` 与 `HomeLayoutPage`：支持用户拖拽排序、分组与增删分割线，宽屏横屏自动切换双栏排布。

### 4.2 主题与自定义背景

- `lib/shared/theme/shuyo_theme.dart` 定义多套预设明暗主题与语义色彩令牌（通过 `context.shuyoColors` 读取，避免页面硬编码色值）。
- 「外观设置」分别保存首页样式、昼夜星图开关和主题配色。默认样式将账户入口放在卡片内，标题样式将问候语、日期及右侧登录状态合为一个账户入口。演示模式下的首页样式和星图改动只在当前会话生效。
- 「昼夜星图」默认关闭。开启后按宝山校区经纬度和当前时间离线绘制天色，深色模式下夜间显示星点。自定义主题使用背景照片时自动关闭星图，即使不透明度为 0 也不能同时开启。清除照片或切换配色后可手动开启。首页日期和课程摘要始终使用校园时间。
- `lib/shared/theme/custom_background.dart` 支持用户选择相册照片作为背景并调节不透明度，自动推导可读性达标的前景色与表面色。

## 5. 原生平台扩展（iOS & Android）

除第三方插件外，客户端通过自建 `MethodChannel` / `EventChannel` 与 `home_widget` 对接平台原生能力：

| 通道 / 集成方式 | 平台 | 职责与对应原生实现 |
| --- | --- | --- |
| `home_widget`（App Group `group.work.shuyo.app`） | iOS / Android | `AcademicScheduleWidgetService` 将当前常用课表编码为 JSON 快照写入共享存储并触发刷新；iOS 端由 `ios/ScheduleWidget/ScheduleWidget.swift`（WidgetKit）渲染，Android 端由 `ScheduleWidgetProvider.kt` 及定时刷新接收器（`ScheduleWidgetRefresh*`）渲染小/中/大三种尺寸。 |
| `work.shuyo.app/early_class_alarms` | iOS / Android | `AcademicScheduleNotificationService` 同步每日上午首节早课闹钟。Android 端由 `EarlyClassAlarmScheduler.kt` 结合 `AlarmManager`、前台响铃服务（`EarlyClassAlarmService.kt`）、全屏响铃页（`EarlyClassAlarmActivity.kt`）与开机恢复广播（`EarlyClassAlarmBootReceiver.kt`）实现，支持自定义系统铃声；iOS 26+ 端在 `AppDelegate.swift` 中通过 `AlarmKit` 调度。 |
| `work.shuyo.app/course_live_activity` | iOS 26+ | `CourseLiveActivityController.swift` 与 `ios/ScheduleWidget/CourseLiveActivity.swift` 基于 ActivityKit 在锁屏和灵动岛展示即将开始的课程地点与倒计时；创建失败或未开启时自动回退普通本地通知。 |
| `work.shuyo.app/campus_map_location`（含 `/events`） | iOS | `CampusMapLocationController.swift` 提供离线校园地图的原生定位与持续位置流；Android 端对应使用 `geolocator_android`。地图画布本身由 `CampusMapCanvas` 在本地 WebView 中渲染离线 SVG（禁用外部网络跳转），搜索与地点详情保持为纯 Flutter 组件。 |
| `work.shuyo.app/image_saver` | iOS / Android | `ImageSaver` 将公告、提示或校历中的图片写入系统相册（iOS 使用 `Photos`，Android 使用 `MediaStore`）。 |

普通课程开始前提醒则跨平台统一由 `flutter_local_notifications`（配合 `timezone` 上海时区）在 Dart 侧调度。

## 6. 离线演示模式与测试架构

- **演示模式隔离**：在「账号管理」使用 [assets/demo/README.md](../assets/demo/README.md) 中的演示账号登录后，`ShuYoApp` 会加载 `DemoDataBundle` 并为 `AppShell` 装配 `lib/data/demo/` 下的全套演示仓库（`DemoAcademicScheduleRepository`、`DemoCampusCardRepository`、`DemoCourseReviewRepository`、`DemoLibraryBookingSession` 等），覆盖课表、学业、空教室、校园卡、公告、课评与图书馆预约全流程。校外开发者可借此直接调试 UI 与交互，无需校园网或真实凭据。
- **测试体系**：所有自动化测试均离线运行，不依赖真实账号或线上接口，覆盖核心规则单测、解析与客户端协议测试、页面交互与平板布局 Widget 测试、以及校园地图画布 JS 回归测试。具体运行命令与编写规范见 [test/README.md](../test/README.md)。
