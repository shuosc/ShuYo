import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/shuyo_theme.dart';
import 'adaptive_layout.dart';

/// Indicates how the current adaptive sheet is being presented so sheet bodies
/// can adjust internal padding (e.g. skipping bottom safe-area inset when shown
/// as a floating centered iPad Form Sheet).
class ShuYoSheetPresentation extends InheritedWidget {
  const ShuYoSheetPresentation({
    super.key,
    required this.isFormSheet,
    required super.child,
  });

  final bool isFormSheet;

  static bool isFormSheetOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<ShuYoSheetPresentation>()
            ?.isFormSheet ??
        false;
  }

  @override
  bool updateShouldNotify(ShuYoSheetPresentation oldWidget) =>
      isFormSheet != oldWidget.isFormSheet;
}

/// Reusable centered iPad Form Sheet container matching Apple iPadOS HIG:
/// outer drop shadow + opaque surface fill + foreground hairline border +
/// inner clipped transparency Material.
class ShuYoFormSheetFrame extends StatelessWidget {
  const ShuYoFormSheetFrame({
    super.key,
    required this.child,
    this.backgroundColor,
  });

  final Widget child;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final sheetBg =
        backgroundColor == null || backgroundColor == Colors.transparent
            ? colors.surface
            : backgroundColor!;
    final radius = BorderRadius.circular(18);
    return DecoratedBox(
      key: const ValueKey('shuyo-form-sheet-frame'),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: colors.brightness == Brightness.light ? 0.14 : 0.42,
            ),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: colors.border),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Presents a modal sheet following Apple iPadOS HIG:
/// - Compact screens: standard bottom sheet.
/// - Regular / Expanded screens (iPad & tablets): centered rounded Form Sheet
///   that preserves visual context around the parent canvas instead of
///   stretching across the full bottom edge.
Future<T?> showShuYoAdaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = ShuYoLayout.formSheetMaxWidth,
  double? maxHeight,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = false,
  bool useSafeArea = true,
  bool useRootNavigator = false,
  Color? backgroundColor,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? compactConstraints,
  String? barrierLabel,
}) {
  if (!usesExpandedLayout(context)) {
    return showModalBottomSheet<T>(
      context: context,
      builder: (_) => ShuYoSheetPresentation(
        isFormSheet: false,
        child: Builder(builder: builder),
      ),
      isScrollControlled: isScrollControlled,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      useSafeArea: useSafeArea,
      useRootNavigator: useRootNavigator,
      backgroundColor: backgroundColor,
      shape: shape,
      clipBehavior: clipBehavior,
      constraints: compactConstraints,
    );
  }

  final disableAnimations = MediaQuery.disableAnimationsOf(context);

  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: isDismissible,
    barrierLabel: barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration:
        disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, __) {
      final size = MediaQuery.sizeOf(dialogContext);
      final viewInsets = MediaQuery.viewInsetsOf(dialogContext);
      final effectiveMaxWidth = math.min(maxWidth, size.width - 48);
      final effectiveMaxHeight = math.min(
        maxHeight ?? size.height * 0.84,
        math.max(240.0, size.height - viewInsets.bottom - 48),
      );
      return ShuYoSheetPresentation(
        isFormSheet: true,
        child: AnimatedPadding(
          duration: MediaQuery.disableAnimationsOf(dialogContext)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            24 + viewInsets.bottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: effectiveMaxWidth,
                maxHeight: effectiveMaxHeight,
              ),
              child: ShuYoFormSheetFrame(
                backgroundColor: backgroundColor,
                child: Builder(builder: builder),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      if (MediaQuery.disableAnimationsOf(context)) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Presents a compact action menu sheet (such as "More" menus or quick choice
/// sheets) at an Apple HIG popover/action-sheet width on tablets while keeping
/// the existing bottom sheet on compact devices.
Future<T?> showShuYoActionSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = ShuYoLayout.actionSheetMaxWidth,
  bool isDismissible = true,
  bool showDragHandle = false,
  bool useRootNavigator = false,
  Color? backgroundColor,
  String? barrierLabel,
}) {
  return showShuYoAdaptiveSheet<T>(
    context: context,
    builder: builder,
    maxWidth: maxWidth,
    isScrollControlled: true,
    isDismissible: isDismissible,
    showDragHandle: showDragHandle,
    useRootNavigator: useRootNavigator,
    backgroundColor: backgroundColor,
    barrierLabel: barrierLabel,
  );
}
