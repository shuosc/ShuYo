# ShuYo 触控反馈与水波纹规范

本规范用于统一 ShuYo 客户端的点击水波纹（Ink Splash / Highlight）区域、圆角裁切与 `Material` 绘制层级，避免同类页面或弹窗出现左右留缝、直角溢出圆角或水波纹被背景遮挡等问题。

## 1. 核心原则

按控件所在的容器形态，全应用只允许使用以下三类水波纹边界：

| 容器形态 | 水波纹范围 | 圆角与裁切 | 典型场景 |
| --- | --- | --- | --- |
| **裸列表 / 底部弹窗行**（无独立边框或卡片包裹） | **满容器宽贴边**（左右 `0` 外边距，手机端即屏幕全宽，平板 Form Sheet / `ShuYoReadablePane` 内即面板全宽） | 直角行边界；由外层弹窗或面板圆角裁切 | 设置列表及子页、底部 Action Sheet、课表/学业设置弹窗、管理课表、空教室安排、场馆列表、悬浮下拉菜单 |
| **独立卡片 / 网格块**（有独立边框或表面底色） | **满卡片宽 / 满块宽** | 必须与卡片圆角一致，并通过 `clipBehavior: Clip.antiAlias` 严格裁切 | 首页模块卡片、课评卡片、工单卡片、已导入课表卡片、图书馆选座与日期/时间格子 |
| **独立圆角行**（居中留白表单页中的分块选项） | 与内容列同宽 | 必须显式指定匹配的圆角（如 `borderRadius: BorderRadius.circular(12)`），**禁止**在左右留白区域使用直角矩形波纹 | 账号管理页（`_accountTile`、WebVPN 折叠行）、课程编辑器分组内行 |

## 2. 四条实现红线

1. **禁止给包裹裸列表项的外层容器加水平 `padding`**
   - 不要在 `ListView`、`SliverPadding` 或底部弹窗外层 `Container` 上设置左右 `padding` 来缩进 `ListTile` / `SwitchListTile` / `CheckboxListTile`。
   - 正确做法：外层保持 `horizontal: 0`；把左右视觉对齐放进列表项自身的 `contentPadding`（页面常用 `16` 或 `20`，弹窗统一 `ShuYoSheetSurface.horizontalPadding` 即 `20`），分割线使用 `Divider(indent: ..., endIndent: ...)`，标题/输入框/底部主按钮各自加水平 `Padding`。

2. **底部弹窗与平板 Form Sheet 统一使用 `ShuYoSheetSurface`**
   - 位于 [lib/shared/layout/adaptive_presentation.dart](../lib/shared/layout/adaptive_presentation.dart) 的 `ShuYoSheetSurface` 负责统一提供：
     - 满宽 `0` 水平外边距 + 自动合并 `ListTileThemeData(contentPadding: ShuYoSheetSurface.listTilePadding)`；
     - 带圆角裁切的 `Material` 表面（手机端底部圆角抽屉、平板端复用 `ShuYoFormSheetFrame` 的 18px 圆角框）；
     - 手机底部安全区 / 键盘避让与平板零底距自适应。
   - 禁止在 `showShuYoActionSheet` / `showShuYoAdaptiveSheet` 内继续复制粘贴 `Container(padding: fromLTRB(12, ...), decoration: BoxDecoration(color: ...))`。

3. **禁止用不透明 `Container` / `DecoratedBox` 遮挡 `InkWell` 或 `ListTile`**
   - Flutter 的水波纹绘制在最近的祖先 `Material` 上。把带 `color` 的 `Container` 放在 `InkWell` 内部、或放在 `showModalBottomSheet` 与 `ListTile` 之间却不套内层 `Material`，都会导致水波纹被不透明背景完全盖住。
   - 正确层级永远是：`Material(color: ..., shape: ..., clipBehavior: Clip.antiAlias) -> InkWell / ListTile -> 无填充子内容（可仅含边框或透明布局）`。

4. **禁止无理由混用 `GestureDetector` 或局部透明化波纹**
   - 底部弹窗和标准列表中的可点击行应直接使用 `ListTile.onTap`、`SwitchListTile.onChanged` 或 `InkWell`，不要用 `GestureDetector` 包裹无 `onTap` 的 `ListTile`，也不要在个别 `SwitchListTile` 上临时覆写 `splashColor/overlayColor: Colors.transparent`。

## 3. 允许的无波纹 / 特殊按压态例外

以下场景属于有意设计，不适用默认 Material 扩散波纹：

- **平板端 iPadOS 风格导航与分栏列表**：顶部胶囊导航栏（[adaptive_navigation.dart](../lib/shared/layout/adaptive_navigation.dart)）、设置页与公告页宽屏分栏侧边栏（[client_settings_page.dart](../lib/features/settings/client_settings_page.dart)、[announcements_page.dart](../lib/features/home/announcements_page.dart)）使用 `NoSplash.splashFactory` + 柔和按压高亮 / 缩放。
- **自定义照片背景下的首页半透明模块**：[home_dashboard_page.dart](../lib/features/home/home_dashboard_page.dart) 在开启自定义背景图时刻意屏蔽模块卡片波纹，避免半透明表面叠加脏灰。
- **紧凑行内链接 / 标题触发器**：如课表顶部周次选择器、登录页纯文字切换按钮、校园卡行内刷新小图标等，为避免破坏紧凑排布而显式关闭波纹。

## 4. 代码模板

### 底部动作菜单 / 设置弹窗

```dart
await showShuYoActionSheet<_Action>(
  context: context,
  backgroundColor: Colors.transparent,
  builder: (context) => ShuYoSheetSurface(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(
            ShuYoSheetSurface.horizontalPadding,
            8,
            ShuYoSheetSurface.horizontalPadding,
            4,
          ),
          child: Text('标题'),
        ),
        ListTile(
          leading: const Icon(Icons.notifications_none),
          title: const Text('通知设置'),
          onTap: () => Navigator.of(context).pop(_Action.notifications),
        ),
      ],
    ),
  ),
);
```

### 圆角可点击卡片 / 网格项

```dart
Material(
  color: colors.surface,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
    side: BorderSide(color: colors.border),
  ),
  clipBehavior: Clip.antiAlias,
  child: ListTile(
    title: Text(title),
    onTap: onTap,
  ),
)
```
