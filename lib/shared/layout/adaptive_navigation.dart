import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../theme/custom_background.dart';
import '../theme/shuyo_theme.dart';
import 'adaptive_layout.dart';

/// Descriptor for a top-level tab inside ShuYo's iPadOS floating pill tab bar.
class ShuYoNavTab {
  const ShuYoNavTab({
    required this.id,
    required this.label,
    required this.icon,
    this.selectedIcon,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData? selectedIcon;
}

/// Apple iPadOS floating pill TabBar shell frame for regular/expanded layouts:
/// displays a single centered floating pill navigation bar at the top edge
/// with trailing notification & settings quick actions, giving the main
/// content canvas 100% horizontal width.
class ShuYoAdaptiveShellFrame extends StatelessWidget {
  const ShuYoAdaptiveShellFrame({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.onNotificationTap,
    required this.onSettingsTap,
    required this.child,
    this.hasUnreadNotification = false,
  });

  final List<ShuYoNavTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onNotificationTap;
  final VoidCallback onSettingsTap;
  final Widget child;
  final bool hasUnreadNotification;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShuYoFloatingTopBar(
          tabs: tabs,
          selectedIndex: selectedIndex,
          onTabSelected: onTabSelected,
          onNotificationTap: onNotificationTap,
          onSettingsTap: onSettingsTap,
          hasUnreadNotification: hasUnreadNotification,
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// Single top navigation chrome bar on regular/expanded screens containing the
/// centered Apple iPadOS floating pill tab bar and trailing quick actions.
class ShuYoFloatingTopBar extends StatelessWidget {
  const ShuYoFloatingTopBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.onNotificationTap,
    required this.onSettingsTap,
    this.hasUnreadNotification = false,
  });

  final List<ShuYoNavTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onNotificationTap;
  final VoidCallback onSettingsTap;
  final bool hasUnreadNotification;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final horizontal = ShuYoLayout.horizontalMargin(context);
    final customBg = CustomBackgroundScope.maybeOf(context);
    final isLight = colors.brightness == Brightness.light;
    final pillFill = customBg != null
        ? customBg.moduleSurface
        : isLight
            ? colors.surface
            : colors.surfaceAlt;

    return Container(
      key: const ValueKey('ipad-top-bar'),
      constraints: const BoxConstraints(minHeight: 56),
      padding: EdgeInsets.symmetric(horizontal: horizontal - 4, vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color:
                colors.border.withValues(alpha: customBg != null ? 0.35 : 0.6),
          ),
        ),
      ),
      child: Row(
        children: [
          // Symmetric spacer matching the two trailing 40pt chrome buttons + 4pt gap
          // so the floating pill tab bar remains visually dead-center on iPad.
          const SizedBox(width: 84),
          const SizedBox(width: 8),
          Expanded(
            child: Center(
              child: _FloatingPillTabBar(
                tabs: tabs,
                selectedIndex: selectedIndex,
                onTabSelected: onTabSelected,
                fillColor: pillFill,
                frosted: customBg != null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _ChromeIconButton(
            tooltip: '通知',
            icon: Icons.notifications_none,
            showBadge: hasUnreadNotification,
            onPressed: onNotificationTap,
          ),
          const SizedBox(width: 4),
          _ChromeIconButton(
            tooltip: '设置',
            icon: Icons.settings_outlined,
            onPressed: onSettingsTap,
          ),
        ],
      ),
    );
  }
}

/// Centered floating pill action bar shown in [ShuYoFloatingTopBar] while
/// editing the Home layout in place on iPad/regular screens.
class ShuYoHomeEditPillBar extends StatelessWidget {
  const ShuYoHomeEditPillBar({
    super.key,
    required this.onAdd,
    required this.onReset,
    required this.onDone,
  });

  final VoidCallback? onAdd;
  final VoidCallback? onReset;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final customBg = CustomBackgroundScope.maybeOf(context);
    final isLight = colors.brightness == Brightness.light;
    final fillColor = customBg != null
        ? customBg.moduleSurface
        : isLight
            ? colors.surface
            : colors.surfaceAlt;
    final frosted = customBg != null;

    final pillContent = Container(
      key: const ValueKey('ipad-home-edit-bar'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
        boxShadow: isLight && !frosted
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _FloatingTabItem(
              key: const ValueKey('home-edit-add-item'),
              tab: const ShuYoNavTab(
                id: 'home-edit-add',
                label: '添加',
                icon: Icons.add,
              ),
              selected: false,
              onTap: onAdd,
            ),
            _FloatingTabItem(
              key: const ValueKey('home-edit-reset-item'),
              tab: const ShuYoNavTab(
                id: 'home-edit-reset',
                label: '恢复默认',
                icon: Icons.restart_alt,
              ),
              selected: false,
              onTap: onReset,
            ),
            _FloatingTabItem(
              key: const ValueKey('home-edit-done-item'),
              tab: const ShuYoNavTab(
                id: 'home-edit-done',
                label: '完成',
                icon: Icons.check,
              ),
              selected: true,
              onTap: onDone,
            ),
          ],
        ),
      ),
    );

    if (!frosted) return pillContent;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: pillContent,
      ),
    );
  }
}

class _FloatingPillTabBar extends StatelessWidget {
  const _FloatingPillTabBar({
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.fillColor,
    required this.frosted,
  });

  final List<ShuYoNavTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final Color fillColor;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final isLight = colors.brightness == Brightness.light;
    final pillContent = Container(
      key: const ValueKey('ipad-floating-tab-bar'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
        boxShadow: isLight && !frosted
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < tabs.length; index++)
              _FloatingTabItem(
                tab: tabs[index],
                selected: index == selectedIndex,
                onTap: () => onTabSelected(index),
              ),
          ],
        ),
      ),
    );

    if (!frosted) return pillContent;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: pillContent,
      ),
    );
  }
}

class _FloatingTabItem extends StatefulWidget {
  const _FloatingTabItem({
    super.key,
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final ShuYoNavTab tab;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_FloatingTabItem> createState() => _FloatingTabItemState();
}

class _FloatingTabItemState extends State<_FloatingTabItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final selected = widget.selected;
    final fg = selected ? colors.onAccentSoft : colors.navUnselected;
    // Never lerp with Colors.transparent (0x00000000 black), which creates a
    // muddy dark grey flash mid-transition; keep RGB identical to accentSoft.
    final fill = selected
        ? colors.accentSoft
        : _pressed
            ? colors.accentSoft.withValues(alpha: 0.45)
            : colors.accentSoft.withValues(alpha: 0);

    return Semantics(
      selected: selected,
      button: true,
      enabled: widget.onTap != null,
      label: widget.tab.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('ipad-tab-${widget.tab.id}'),
          onTap: widget.onTap,
          onHighlightChanged: (value) {
            if (_pressed != value) setState(() => _pressed = value);
          },
          borderRadius: BorderRadius.circular(999),
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          focusColor: Colors.transparent,
          hoverColor: colors.accentSoft.withValues(alpha: 0.3),
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedOpacity(
                opacity: _pressed ? 0.78 : 1.0,
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 110),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      selected
                          ? (widget.tab.selectedIcon ?? widget.tab.icon)
                          : widget.tab.icon,
                      size: 17,
                      color: fg,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.tab.label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.15,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChromeIconButton extends StatelessWidget {
  const _ChromeIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.showBadge = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final iconWidget = showBadge
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(icon),
              Positioned(
                top: -2,
                right: -2,
                child: Container(
                  key: const ValueKey('notification-unread-dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.danger,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          )
        : Icon(icon);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 20,
      color: colors.textSecondary,
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return colors.accentSoft.withValues(alpha: 0.45);
          }
          if (states.contains(WidgetState.hovered)) {
            return colors.accentSoft.withValues(alpha: 0.28);
          }
          return colors.accentSoft.withValues(alpha: 0);
        }),
      ),
      icon: iconWidget,
    );
  }
}
