import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic window size classes aligned with Apple iPadOS HIG multitasking
/// states (Slide Over / Split View 1/3, Portrait & 2/3 Split View, Landscape).
enum ShuYoWindowClass {
  /// Phones (portrait & landscape), Slide Over, Split View 1/3, or short windows.
  compact,

  /// iPad portrait (744–834pt), Split View 2/3, or mid-sized Stage Manager windows.
  medium,

  /// iPad landscape (1024–1366pt) and large full-screen tablet canvases.
  expanded,
}

/// Centralized layout metrics and breakpoint helpers modeled after Apple's
/// iPadOS Human Interface Guidelines (Layout, Sidebars, Split Views, Sheets).
class ShuYoLayout {
  const ShuYoLayout._();

  /// Minimum width and height for regular (non-compact) iPad/tablet layouts.
  /// The height guard keeps landscape phones and 800x600 short windows compact.
  static const double regularMinWidth = 720;
  static const double regularMinHeight = 640;

  /// Width threshold where docked sidebars, side-by-side split views, and
  /// trailing inspectors have ample breathing room alongside primary content.
  static const double expandedMinWidth = 1000;

  /// Unified 3-tier Apple HIG width tokens for regular/expanded layouts:
  /// - [canvasMaxWidth]: multi-column dashboards & dense workspaces.
  /// - [contentMaxWidth]: single-column lists, reading, forms, settings & details.
  /// - [compactFocusMaxWidth]: compact single-focus cards (e.g. OTP).
  static const double canvasMaxWidth = 1080;
  static const double contentMaxWidth = 760;
  static const double compactFocusMaxWidth = 520;

  /// Backwards-compatible alias for [contentMaxWidth].
  static const double readableMaxWidth = contentMaxWidth;

  /// Apple HIG standard width for centered iPad Form Sheets.
  static const double formSheetMaxWidth = 540;

  /// Apple HIG standard width for compact action menus / popover sheets.
  static const double actionSheetMaxWidth = 380;

  /// Returns the semantic window size class for [size].
  static ShuYoWindowClass windowClassForSize(Size size) {
    if (size.width < regularMinWidth || size.height < regularMinHeight) {
      return ShuYoWindowClass.compact;
    }
    if (size.width >= expandedMinWidth) {
      return ShuYoWindowClass.expanded;
    }
    return ShuYoWindowClass.medium;
  }

  /// Returns the semantic window size class for the current [context].
  static ShuYoWindowClass windowClassOf(BuildContext context) {
    return windowClassForSize(MediaQuery.sizeOf(context));
  }

  static bool isCompact(BuildContext context) =>
      windowClassOf(context) == ShuYoWindowClass.compact;

  static bool isRegular(BuildContext context) =>
      windowClassOf(context) != ShuYoWindowClass.compact;

  static bool isExpanded(BuildContext context) =>
      windowClassOf(context) == ShuYoWindowClass.expanded;

  /// Whether subtle platform behaviors (such as Command vs Control shortcuts)
  /// should follow Apple conventions.
  static bool isApplePlatform(BuildContext context) {
    final platform = Theme.of(context).platform;
    return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  }

  /// Apple HIG adaptive horizontal content margin.
  static double horizontalMargin(BuildContext context) {
    return switch (windowClassOf(context)) {
      ShuYoWindowClass.compact => 16,
      ShuYoWindowClass.medium => 20,
      ShuYoWindowClass.expanded => 24,
    };
  }

  /// Recommended primary column width for 2-column Master-Detail split views.
  static double masterPaneWidth(
    double availableWidth, {
    double minWidth = 300,
    double maxWidth = 380,
    double fraction = 0.34,
  }) {
    return (availableWidth * fraction).clamp(minWidth, maxWidth);
  }
}

/// The height check keeps landscape phones and short windows in compact mode.
bool usesExpandedLayout(BuildContext context) => ShuYoLayout.isRegular(context);

/// Returns `true` on tablet-sized viewports (`shortestSide >= 700`, covering
/// iPad mini 744pt, iPad Pro 834–1024pt, and Android tablets such as 800dp+
/// Pixel Tablet / Galaxy Tab). Returns `false` on phones and default 800x600
/// test surfaces.
bool isTabletDevice(BuildContext context) {
  return MediaQuery.sizeOf(context).shortestSide >= 700;
}

/// Returns `true` on physical or simulated iPad viewports (iOS with shortest
/// side >= 700pt). Returns `false` on all iPhones and default 800x600 test
/// surfaces.
bool isIpadDevice(BuildContext context) {
  return Theme.of(context).platform == TargetPlatform.iOS &&
      isTabletDevice(context);
}

/// Returns `true` when Home should render two columns side by side: wide
/// landscape canvases (`width >= 960 && width > height`), such as iPad
/// landscape or desktop landscape. iPad portrait (834x1194), Split View, and
/// phones stay single-column.
bool usesHomeTwoColumnLayout(BuildContext context) {
  if (!usesExpandedLayout(context)) return false;
  final size = MediaQuery.sizeOf(context);
  return size.width >= 960 && size.width > size.height;
}

/// Constrains wide-screen content to an ergonomic readable width while keeping
/// compact screens full-bleed.
class ShuYoReadablePane extends StatelessWidget {
  const ShuYoReadablePane({
    super.key,
    required this.child,
    this.maxWidth = ShuYoLayout.contentMaxWidth,
    this.alignment = Alignment.topCenter,
    this.horizontalPadding = 0,
    this.shrinkWrapHeight = false,
  });

  final Widget child;
  final double maxWidth;
  final AlignmentGeometry alignment;
  final double horizontalPadding;

  /// Set to `true` in slots with loose height constraints (such as
  /// `Scaffold.bottomNavigationBar`) so [Align] sizes to [child]'s intrinsic
  /// height instead of expanding to fill the entire viewport.
  final bool shrinkWrapHeight;

  @override
  Widget build(BuildContext context) {
    if (!usesExpandedLayout(context)) {
      return child;
    }
    Widget content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    );
    if (horizontalPadding > 0) {
      content = Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: content,
      );
    }
    return Align(
      alignment: alignment,
      heightFactor: shrinkWrapHeight ? 1.0 : null,
      child: content,
    );
  }
}

/// Returns `true` when the active platform expects macOS/iPadOS `Meta` (⌘)
/// shortcuts rather than `Control` shortcuts.
bool usesAppleShortcuts() {
  return defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
}
