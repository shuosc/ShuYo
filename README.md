# ShuYo

[![Website](https://img.shields.io/badge/website-shuyo.work-1677ff)](https://shuyo.work)

专为SHUer设计的校园一站式服务APP！

- 课表查询与同步、上课提醒
- 学业修读情况查询与同步
- 空教室查询
- 通知公告
- 校历查询

## 安装

### Android
Android 版本可以打开 [release 页面](https://github.com/shuosc/ShuYo/releases) 或通过 [ShuYo网站](https://download.shuyo.work/latest.apk) 下载。（依据设备差异，您可能需要在设置中允许「安装来自未知来源的应用」）

### iOS/iPadOS
从 [App Store](https://apps.apple.com/cn/app/shuyo/id6818388248) 下载。

### HarmonyOS
HarmonyOS 版本可查看由社区开发者独立维护的原生移植项目 [ShuYoHarmony](https://github.com/rskzayton/ShuYoHarmony)（基于 ArkTS 与 ArkUI V2，沿用 GPL-3.0 协议）。暂未上架应用市场，当前在 [Releases 页面](https://github.com/rskzayton/ShuYoHarmony/releases) 提供未签名 `.hap` 安装包，具体系统要求、安装方式及问题反馈请前往该项目仓库。

如果您遇到了本应用中不符合预期的行为，欢迎先查看已有的 [Issues](https://github.com/shuosc/ShuYo/issues)，也可以[新建 Issue](https://github.com/shuosc/ShuYo/issues/new/choose) 反馈问题或提出建议。修复问题或新增功能时，欢迎提交 Pull Request。

## 编译说明

本应用使用 [Dart](https://dart.dev/) 和 [Flutter](https://flutter.dev/) 开发。

推荐使用 **Flutter 3.50.0（stable）**，Android 构建需要 **JDK 21**。

为了构建本应用，您需要[下载](https://flutter.cn/docs/get-started/install)并安装 `Flutter SDK`，将 `flutter` 加入 PATH；

Android 构建需要安装 [Android Studio 或 Android 命令行工具](https://developer.android.google.cn/studio)，并配置 Android SDK；运行与调试时需要模拟器或真机。

如果您正在为 `iOS/iPadOS` 平台构建，您还需要[安装并配置](https://apps.apple.com/app/id497799835) `Xcode`，并准备可用的 Simulator 或真机进行调试。

确定配置正确后，在项目根目录执行：

```shell
flutter pub get
flutter devices
flutter run -d <device-id>
```

检查与构建 Android：

```shell
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm64
```

开发约定：[架构说明](docs/ARCHITECTURE.md) · [文案规范](docs/COPYWRITING.md) · [触控反馈规范](docs/TOUCH_FEEDBACK.md) · [测试说明](test/README.md) · [LLM 使用政策](LLM_POLICY.md)

## 致谢

- 本项目的部分设计参考了 [旦挞校园助手](https://github.com/DanXi-Dev/DanXi)。
- 校园地图功能的地图与地点数据来自上海大学交通社 [SHUMap](https://github.com/northleftt/SHUMap)。

感谢以上项目作者与维护者的付出。
