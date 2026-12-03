import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/shuyo_theme.dart';

/// Axis along which a [TactileReorderScope] arranges items and computes gaps.
enum TactileReorderAxis {
  vertical,
  horizontal,
}

/// Shared physics and displacement constants for tactile drag-to-reorder.
class TactileReorderPhysics {
  const TactileReorderPhysics._();

  /// Quick spring that barely overshoots (~0.9%) and settles in ~0.25s.
  static const SpringDescription rippleSpring = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 38.0,
  );

  /// Snappy critically-damped spring (~85ms) used to glide the faint drop hint
  /// line between gaps with zero lag and zero overshoot.
  static const SpringDescription hintGlideSpring = SpringDescription(
    mass: 1.0,
    stiffness: 1600.0,
    damping: 76.0,
  );

  /// Default ripple amplitude for card/list rows (8px).
  static const double listRippleAmplitude = 8.0;

  /// Default ripple amplitude for horizontal icon rows / docks (10px).
  static const double dockRippleAmplitude = 10.0;

  /// Geometric decay per step away from the drop line.
  static const double rippleDecay = 0.7;

  /// Stagger delay per step away from the drop line (24ms * n).
  static const int rippleStaggerStepMs = 24;

  /// Lift pop curve & duration (~160ms).
  static const Duration liftDuration = Duration(milliseconds: 160);
  static const Curve liftCurve = Curves.easeOutBack;

  /// Target scale for the lifted item so it never hides its landing gap.
  static const double liftedScale = 0.90;

  /// Lateral / vertical lift pull-aside offset so the gap remains visible
  /// and unobstructed by the lifted item.
  static Offset liftAsideOffset(TactileReorderAxis axis) =>
      axis == TactileReorderAxis.vertical
          ? const Offset(20.0, -32.0)
          : const Offset(0.0, -10.0);

  /// Collapse duration for the picked item's original slot.
  static const Duration slotCollapseDuration = Duration(milliseconds: 180);

  /// Drop hint line thickness & opacity (~15% of text color).
  static const double dropHintThickness = 2.0;
  static const double dropHintOpacity = 0.15;

  /// Edge auto-scroll tuning for small and large scroll viewports.
  static const double edgeScrollZoneMax = 72.0;
  static const double edgeScrollZoneFraction = 0.22;
  static const double edgeScrollMaxSpeed = 480.0;
  static const double edgeScrollDwellSeconds = 0.09;
  static const double edgeScrollRampSeconds = 0.12;
  static const double edgeScrollVerticalPointerCompensation = 6.0;

  /// Adaptive edge hot-zone extent clamped for compact / short viewports.
  static double edgeScrollZoneExtent(double viewportExtent) {
    if (viewportExtent <= 0) return 0.0;
    return math.min(edgeScrollZoneMax, viewportExtent * edgeScrollZoneFraction);
  }

  /// Quadratic ease-in speed curve (px/s): gentle near the inner edge for
  /// precise placement, accelerating smoothly as the pointer presses the edge.
  static double edgeScrollSpeed(double fraction) {
    final clamped = fraction.clamp(0.0, 1.0);
    if (clamped <= 0.0) return 0.0;
    return edgeScrollMaxSpeed * (0.14 + 0.86 * clamped * clamped);
  }

  /// Displacement magnitude for an item at step [distanceFromGap] (`0` =
  /// directly touching the drop line, `1` = next item out, ...).
  static double rippleDisplacement({
    required int distanceFromGap,
    double amplitude = listRippleAmplitude,
    double decay = rippleDecay,
  }) {
    if (distanceFromGap < 0) return 0.0;
    return amplitude * math.pow(decay, distanceFromGap);
  }

  /// Stagger delay for an item at step [distanceFromGap].
  static Duration rippleDelay(int distanceFromGap) {
    if (distanceFromGap <= 0) return Duration.zero;
    return Duration(milliseconds: rippleStaggerStepMs * distanceFromGap);
  }
}

/// Active dragged payload metadata.
class TactileDragPayload {
  const TactileDragPayload({
    required this.itemKey,
    required this.sourceContainerId,
    required this.sourceIndex,
    required this.label,
    required this.previewBuilder,
  });

  final String itemKey;
  final String sourceContainerId;
  final int sourceIndex;
  final String label;
  final Widget Function(BuildContext context, Size itemSize) previewBuilder;
}

/// Resolved landing target in overlay coordinates.
class TactileDropTarget {
  const TactileDropTarget({
    required this.containerId,
    required this.insertIndex,
    required this.lineRect,
    required this.isNoOp,
    this.isDropZone = false,
  });

  final String containerId;
  final int insertIndex;
  final Rect lineRect;
  final bool isNoOp;
  final bool isDropZone;

  bool sameSlotAs(TactileDropTarget? other) =>
      other != null &&
      containerId == other.containerId &&
      insertIndex == other.insertIndex &&
      isDropZone == other.isDropZone &&
      isNoOp == other.isNoOp;
}

class _RegisteredContainer {
  _RegisteredContainer({
    required this.id,
    required this.context,
    required this.isDropZone,
    required this.hintHorizontalInset,
  });

  final String id;
  final BuildContext context;
  final bool isDropZone;
  final double hintHorizontalInset;
}

class _RegisteredItem {
  _RegisteredItem({
    required this.itemKey,
    required this.containerId,
    required this.index,
    required this.context,
    required this.currentRippleOffset,
  });

  final String itemKey;
  final String containerId;
  final int index;
  final BuildContext context;
  final double Function() currentRippleOffset;
}

/// Coordinates pointer-driven tactile drag-to-reorder across one or more
/// containers (vertical lists, multi-card columns, horizontal rows, or docks).
class TactileReorderController extends ChangeNotifier {
  TactileReorderController({
    required this.axis,
    this.rippleAmplitude = TactileReorderPhysics.listRippleAmplitude,
    required this.onCommit,
    this.onCancel,
  });

  final TactileReorderAxis axis;
  final double rippleAmplitude;
  final void Function(TactileDragPayload payload, TactileDropTarget target)
      onCommit;
  final VoidCallback? onCancel;

  final Map<String, _RegisteredContainer> _containers = {};
  final Map<String, _RegisteredItem> _items = {};

  TactileDragPayload? _activePayload;
  TactileDropTarget? _activeTarget;
  Offset _pointerPosition = Offset.zero;
  Offset _dragStartPosition = Offset.zero;
  Offset _grabOffset = Offset.zero;
  Size _itemSize = Size.zero;
  bool _reducedMotion = false;
  bool _hasPointerMoved = false;
  ScrollableState? _ancestorScrollable;
  OverlayEntry? _overlayEntry;
  bool _keyboardHookAttached = false;

  TactileDragPayload? get activePayload => _activePayload;
  TactileDropTarget? get activeTarget => _activeTarget;
  bool get isDragging => _activePayload != null;
  String? get draggingItemKey => _activePayload?.itemKey;
  Offset get pointerPosition => _pointerPosition;
  Offset get grabOffset => _grabOffset;
  Size get itemSize => _itemSize;
  bool get reducedMotion => _reducedMotion;
  bool get hasPointerMoved => _hasPointerMoved;
  ScrollableState? get ancestorScrollable => _ancestorScrollable;

  void registerContainer({
    required String id,
    required BuildContext context,
    bool isDropZone = false,
    double hintHorizontalInset = 12.0,
  }) {
    _containers[id] = _RegisteredContainer(
      id: id,
      context: context,
      isDropZone: isDropZone,
      hintHorizontalInset: hintHorizontalInset,
    );
  }

  void unregisterContainer(String id, BuildContext context) {
    final existing = _containers[id];
    if (existing != null && identical(existing.context, context)) {
      _containers.remove(id);
    }
  }

  void registerItem({
    required String itemKey,
    required String containerId,
    required int index,
    required BuildContext context,
    required double Function() currentRippleOffset,
  }) {
    _items[itemKey] = _RegisteredItem(
      itemKey: itemKey,
      containerId: containerId,
      index: index,
      context: context,
      currentRippleOffset: currentRippleOffset,
    );
  }

  void unregisterItem(String itemKey, BuildContext context) {
    final existing = _items[itemKey];
    if (existing != null && identical(existing.context, context)) {
      _items.remove(itemKey);
    }
  }

  /// Starts a pointer-driven tactile drag session and inserts the overlay.
  void startDrag({
    required BuildContext context,
    required TactileDragPayload payload,
    required Offset globalPointer,
    required Rect itemRect,
  }) {
    if (isDragging) cancelDrag();

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _activePayload = payload;
    _pointerPosition = globalPointer;
    _dragStartPosition = globalPointer;
    _hasPointerMoved = false;
    _ancestorScrollable = Scrollable.maybeOf(context);
    _itemSize = itemRect.size;
    _grabOffset = globalPointer - itemRect.topLeft;
    _activeTarget = _resolveTarget(globalPointer);

    if (!_keyboardHookAttached) {
      HardwareKeyboard.instance.addHandler(_handleHardwareKey);
      _keyboardHookAttached = true;
    }

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) => _TactileDragOverlay(
        controller: this,
      ),
    );
    overlay.insert(_overlayEntry!);

    HapticFeedback.selectionClick();
    notifyListeners();
  }

  void updatePointer(Offset globalPointer) {
    if (!isDragging) return;
    _pointerPosition = globalPointer;
    if (!_hasPointerMoved &&
        (globalPointer - _dragStartPosition).distance >= 4.0) {
      _hasPointerMoved = true;
    }
    final nextTarget = _resolveTarget(globalPointer);
    if (nextTarget != null && !nextTarget.sameSlotAs(_activeTarget)) {
      HapticFeedback.selectionClick();
    }
    _activeTarget = nextTarget;
    notifyListeners();
  }

  /// Re-evaluates the active drop target against current item rects (e.g.
  /// during the 180ms source slot collapse or scrolling) without re-firing
  /// haptics when the slot is unchanged, notifying listeners only if the slot
  /// or [TactileDropTarget.lineRect] changed by more than `0.25px`.
  void refreshTargetGeometry() {
    if (!isDragging) return;
    final prev = _activeTarget;
    final next = _resolveTarget(_pointerPosition);
    if (prev == null && next == null) return;
    final sameSlot = prev != null && next != null && next.sameSlotAs(prev);
    if (sameSlot) {
      final prevRect = prev.lineRect;
      final nextRect = next.lineRect;
      final delta = (prevRect.left - nextRect.left).abs() +
          (prevRect.top - nextRect.top).abs() +
          (prevRect.width - nextRect.width).abs() +
          (prevRect.height - nextRect.height).abs();
      if (delta <= 0.25) return;
    } else if (next != null && _hasPointerMoved) {
      HapticFeedback.selectionClick();
    }
    _activeTarget = next;
    notifyListeners();
  }

  /// Re-evaluates the active drop target after programmatic edge auto-scroll
  /// shifts item positions underneath the stationary pointer.
  void refreshTargetAfterScroll() => refreshTargetGeometry();

  void endDrag() {
    final payload = _activePayload;
    final target = _activeTarget;
    if (payload == null) return;

    _tearDownOverlay();
    _activePayload = null;
    _activeTarget = null;
    notifyListeners();

    if (target != null && !target.isNoOp) {
      HapticFeedback.lightImpact();
      onCommit(payload, target);
    } else {
      onCancel?.call();
    }
  }

  void cancelDrag() {
    if (!isDragging) return;
    _tearDownOverlay();
    _activePayload = null;
    _activeTarget = null;
    notifyListeners();
    onCancel?.call();
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        isDragging) {
      cancelDrag();
      return true;
    }
    return false;
  }

  void _tearDownOverlay() {
    if (_keyboardHookAttached) {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
      _keyboardHookAttached = false;
    }
    _overlayEntry?.remove();
    _overlayEntry = null;
    _ancestorScrollable = null;
    _hasPointerMoved = false;
  }

  Rect? _globalRectOf(BuildContext context) {
    if (!context.mounted) return null;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    return topLeft & renderObject.size;
  }

  static double _distanceSquaredToRect(Offset point, Rect rect) {
    final dx = point.dx < rect.left
        ? rect.left - point.dx
        : (point.dx > rect.right ? point.dx - rect.right : 0.0);
    final dy = point.dy < rect.top
        ? rect.top - point.dy
        : (point.dy > rect.bottom ? point.dy - rect.bottom : 0.0);
    return dx * dx + dy * dy;
  }

  TactileDropTarget? _resolveTarget(Offset pointer) {
    final payload = _activePayload;
    if (payload == null) return null;

    _RegisteredContainer? matchedContainer;
    Rect? matchedRect;

    // 1. Prefer exact container hit (concrete container over drop zone).
    for (final container in _containers.values) {
      final rect = _globalRectOf(container.context);
      if (rect == null || rect.isEmpty) continue;
      if (rect.contains(pointer)) {
        if (matchedContainer == null ||
            (matchedContainer.isDropZone && !container.isDropZone)) {
          matchedContainer = container;
          matchedRect = rect;
        }
      }
    }

    // 2. Magnetic fallback within 28px so moving across card gaps or drifting
    // slightly past trailing drag handles never flickers the drop hint out.
    if (matchedContainer == null) {
      const magneticMargin = 28.0;
      var bestDistSq = double.infinity;
      for (final container in _containers.values) {
        final rect = _globalRectOf(container.context);
        if (rect == null || rect.isEmpty) continue;
        if (!rect.inflate(magneticMargin).contains(pointer)) continue;
        final distSq = _distanceSquaredToRect(pointer, rect);
        final isCloser = distSq < bestDistSq - 0.01;
        final isTiePreferConcrete = (distSq - bestDistSq).abs() <= 0.01 &&
            matchedContainer != null &&
            matchedContainer.isDropZone &&
            !container.isDropZone;
        if (isCloser || isTiePreferConcrete) {
          bestDistSq = distSq;
          matchedContainer = container;
          matchedRect = rect;
        }
      }
    }

    if (matchedContainer == null || matchedRect == null) {
      return null;
    }

    if (matchedContainer.isDropZone) {
      final inset = matchedContainer.hintHorizontalInset;
      final lineRect = axis == TactileReorderAxis.vertical
          ? Rect.fromLTWH(
              matchedRect.left + inset,
              matchedRect.center.dy - TactileReorderPhysics.dropHintThickness / 2,
              math.max(0, matchedRect.width - inset * 2),
              TactileReorderPhysics.dropHintThickness,
            )
          : Rect.fromLTWH(
              matchedRect.center.dx - TactileReorderPhysics.dropHintThickness / 2,
              matchedRect.top + inset,
              TactileReorderPhysics.dropHintThickness,
              math.max(0, matchedRect.height - inset * 2),
            );
      return TactileDropTarget(
        containerId: matchedContainer.id,
        insertIndex: 0,
        lineRect: lineRect,
        isNoOp: false,
        isDropZone: true,
      );
    }

    // Collect remaining (non-dragged) items inside this container. Because
    // `_TactileReorderItemState`'s context sits outside `Transform.translate`,
    // `_globalRectOf(item.context)` is already the un-rippled resting rect.
    final entries = <({_RegisteredItem item, Rect restingRect})>[];
    for (final item in _items.values) {
      if (item.containerId != matchedContainer.id) continue;
      if (item.itemKey == payload.itemKey) continue;
      final rawRect = _globalRectOf(item.context);
      if (rawRect == null || rawRect.isEmpty) continue;
      entries.add((item: item, restingRect: rawRect));
    }
    entries.sort((a, b) => a.item.index.compareTo(b.item.index));

    final int insertIndex;
    if (!_hasPointerMoved && matchedContainer.id == payload.sourceContainerId) {
      // Keep the picked item's original slot pinned while its slot collapses
      // beneath a stationary finger so holding still never causes an accidental
      // reorder while still letting `lineRect` track the collapsing gap.
      insertIndex = payload.sourceIndex.clamp(0, entries.length);
    } else {
      var resolvedIndex = entries.length;
      final pointerCoord =
          axis == TactileReorderAxis.vertical ? pointer.dy : pointer.dx;
      for (var i = 0; i < entries.length; i++) {
        final rect = entries[i].restingRect;
        final midpoint = axis == TactileReorderAxis.vertical
            ? rect.center.dy
            : rect.center.dx;
        if (pointerCoord <= midpoint) {
          resolvedIndex = i;
          break;
        }
      }
      insertIndex = resolvedIndex;
    }

    final isNoOp = matchedContainer.id == payload.sourceContainerId &&
        insertIndex == payload.sourceIndex;

    final inset = matchedContainer.hintHorizontalInset;
    final thickness = TactileReorderPhysics.dropHintThickness;
    final Rect lineRect;
    if (axis == TactileReorderAxis.vertical) {
      final double y;
      if (entries.isEmpty) {
        y = matchedRect.bottom - 24;
      } else if (insertIndex == 0) {
        y = entries.first.restingRect.top;
      } else if (insertIndex >= entries.length) {
        y = entries.last.restingRect.bottom;
      } else {
        y = (entries[insertIndex - 1].restingRect.bottom +
                entries[insertIndex].restingRect.top) /
            2;
      }
      lineRect = Rect.fromLTWH(
        matchedRect.left + inset,
        y - thickness / 2,
        math.max(0, matchedRect.width - inset * 2),
        thickness,
      );
    } else {
      final double x;
      if (entries.isEmpty) {
        x = matchedRect.center.dx;
      } else if (insertIndex == 0) {
        x = entries.first.restingRect.left;
      } else if (insertIndex >= entries.length) {
        x = entries.last.restingRect.right;
      } else {
        x = (entries[insertIndex - 1].restingRect.right +
                entries[insertIndex].restingRect.left) /
            2;
      }
      lineRect = Rect.fromLTWH(
        x - thickness / 2,
        matchedRect.top + inset,
        thickness,
        math.max(0, matchedRect.height - inset * 2),
      );
    }

    return TactileDropTarget(
      containerId: matchedContainer.id,
      insertIndex: insertIndex,
      lineRect: lineRect,
      isNoOp: isNoOp,
    );
  }

  /// Computes the resting ripple displacement and stagger distance for an item
  /// at [visibleIndex] inside [containerId].
  ({double offset, int distance}) rippleTargetFor({
    required String containerId,
    required int visibleIndex,
    required String itemKey,
  }) {
    final payload = _activePayload;
    final target = _activeTarget;
    if (_reducedMotion ||
        payload == null ||
        target == null ||
        target.isDropZone ||
        target.containerId != containerId ||
        payload.itemKey == itemKey) {
      return (offset: 0.0, distance: 0);
    }

    final postRemovalIndex =
        payload.sourceContainerId == containerId &&
                visibleIndex > payload.sourceIndex
            ? visibleIndex - 1
            : visibleIndex;

    if (postRemovalIndex < target.insertIndex) {
      final distance = target.insertIndex - 1 - postRemovalIndex;
      return (
        offset: -TactileReorderPhysics.rippleDisplacement(
          distanceFromGap: distance,
          amplitude: rippleAmplitude,
        ),
        distance: distance,
      );
    } else {
      final distance = postRemovalIndex - target.insertIndex;
      return (
        offset: TactileReorderPhysics.rippleDisplacement(
          distanceFromGap: distance,
          amplitude: rippleAmplitude,
        ),
        distance: distance,
      );
    }
  }

  @override
  void dispose() {
    _tearDownOverlay();
    _containers.clear();
    _items.clear();
    super.dispose();
  }
}

/// Registers a drop container (such as a card, list, dock, or empty column drop
/// zone) with [controller].
class TactileReorderContainer extends StatefulWidget {
  const TactileReorderContainer({
    super.key,
    required this.controller,
    required this.containerId,
    required this.child,
    this.isDropZone = false,
    this.hintHorizontalInset = 12.0,
  });

  final TactileReorderController controller;
  final String containerId;
  final Widget child;
  final bool isDropZone;
  final double hintHorizontalInset;

  @override
  State<TactileReorderContainer> createState() =>
      _TactileReorderContainerState();
}

class _TactileReorderContainerState extends State<TactileReorderContainer> {
  void _syncRegistration() {
    widget.controller.registerContainer(
      id: widget.containerId,
      context: context,
      isDropZone: widget.isDropZone,
      hintHorizontalInset: widget.hintHorizontalInset,
    );
  }

  @override
  void initState() {
    super.initState();
    _syncRegistration();
  }

  @override
  void didUpdateWidget(covariant TactileReorderContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.containerId != widget.containerId) {
      oldWidget.controller.unregisterContainer(oldWidget.containerId, context);
    }
    _syncRegistration();
  }

  @override
  void dispose() {
    widget.controller.unregisterContainer(widget.containerId, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncRegistration();
    return widget.child;
  }
}

/// Wraps a reorderable item inside a [TactileReorderContainer], providing:
/// - Smooth slot collapse (`heightFactor` / `widthFactor` -> `0`) while lifted.
/// - Transform-only (`Transform.translate`) staggered [SpringSimulation] ripple
///   around the active drop hint line (never layout padding/margin!).
/// - Reduced-motion short-circuit (instant collapse, zero ripple).
class TactileReorderItem extends StatefulWidget {
  const TactileReorderItem({
    super.key,
    required this.controller,
    required this.containerId,
    required this.itemKey,
    required this.visibleIndex,
    required this.child,
  });

  final TactileReorderController controller;
  final String containerId;
  final String itemKey;
  final int visibleIndex;
  final Widget child;

  @override
  State<TactileReorderItem> createState() => _TactileReorderItemState();
}

class _TactileReorderItemState extends State<TactileReorderItem>
    with TickerProviderStateMixin {
  late final AnimationController _rippleController;
  late final AnimationController _collapseController;
  Timer? _staggerTimer;
  double _targetRipple = 0.0;
  bool _isCollapsed = false;

  double get _currentRipple => _rippleController.value;

  @override
  void initState() {
    super.initState();
    _rippleController = AnimationController.unbounded(vsync: this, value: 0.0);
    _collapseController = AnimationController(
      vsync: this,
      duration: TactileReorderPhysics.slotCollapseDuration,
      value: 1.0,
    );
    widget.controller.addListener(_onControllerChanged);
    _syncRegistration();
  }

  void _syncRegistration() {
    widget.controller.registerItem(
      itemKey: widget.itemKey,
      containerId: widget.containerId,
      index: widget.visibleIndex,
      context: context,
      currentRippleOffset: () => _currentRipple,
    );
  }

  @override
  void didUpdateWidget(covariant TactileReorderItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      oldWidget.controller.unregisterItem(oldWidget.itemKey, context);
      widget.controller.addListener(_onControllerChanged);
    } else if (oldWidget.itemKey != widget.itemKey) {
      oldWidget.controller.unregisterItem(oldWidget.itemKey, context);
    }
    _syncRegistration();
    _onControllerChanged();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final shouldCollapse = widget.controller.draggingItemKey == widget.itemKey;
    if (shouldCollapse != _isCollapsed) {
      _isCollapsed = shouldCollapse;
      if (reducedMotion) {
        _collapseController.value = shouldCollapse ? 0.0 : 1.0;
      } else if (shouldCollapse) {
        _collapseController.animateTo(
          0.0,
          duration: TactileReorderPhysics.slotCollapseDuration,
          curve: Curves.easeInOutCubic,
        );
      } else {
        _collapseController.animateWith(
          SpringSimulation(
            TactileReorderPhysics.rippleSpring,
            _collapseController.value,
            1.0,
            0.0,
          ),
        );
      }
    }

    final ripple = reducedMotion
        ? (offset: 0.0, distance: 0)
        : widget.controller.rippleTargetFor(
            containerId: widget.containerId,
            visibleIndex: widget.visibleIndex,
            itemKey: widget.itemKey,
          );

    if ((ripple.offset - _targetRipple).abs() > 0.01) {
      _targetRipple = ripple.offset;
      _staggerTimer?.cancel();
      if (reducedMotion) {
        _rippleController.value = 0.0;
      } else {
        final delay = ripple.offset == 0.0
            ? Duration.zero
            : TactileReorderPhysics.rippleDelay(ripple.distance);
        void startSpring() {
          if (!mounted) return;
          _rippleController.animateWith(
            SpringSimulation(
              TactileReorderPhysics.rippleSpring,
              _rippleController.value,
              _targetRipple,
              _rippleController.velocity,
            ),
          );
        }

        if (delay == Duration.zero) {
          startSpring();
        } else {
          _staggerTimer = Timer(delay, startSpring);
        }
      }
    }
  }

  @override
  void dispose() {
    _staggerTimer?.cancel();
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.unregisterItem(widget.itemKey, context);
    _rippleController.dispose();
    _collapseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncRegistration();
    final isVertical = widget.controller.axis == TactileReorderAxis.vertical;
    return AnimatedBuilder(
      animation: Listenable.merge([_rippleController, _collapseController]),
      builder: (context, child) {
        final factor = _collapseController.value.clamp(0.0, 1.0);
        final offset = _rippleController.value;
        // Keep a constant widget-tree depth across rest and collapsed states so
        // descendant RawGestureDetector handles stay mounted during active drags.
        return ClipRect(
          clipBehavior: factor < 0.999 ? Clip.hardEdge : Clip.none,
          child: Align(
            alignment: isVertical
                ? Alignment.topCenter
                : Alignment.centerLeft,
            heightFactor: isVertical ? factor : null,
            widthFactor: isVertical ? null : factor,
            child: Opacity(
              opacity: factor,
              child: Transform.translate(
                offset: isVertical ? Offset(0, offset) : Offset(offset, 0),
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _TactileImmediatePointerState extends MultiDragPointerState {
  _TactileImmediatePointerState(
    super.initialPosition,
    super.kind,
    super.gestureSettings,
  );

  void acceptImmediately() {
    resolve(GestureDisposition.accepted);
  }

  @override
  void checkForResolutionAfterMove() {
    assert(pendingDelta != null);
    resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    starter(initialPosition);
  }
}

/// Immediate multi-drag recognizer that resolves the GestureArena on pointer
/// down so drag handles win immediately over ancestor scrollable vertical/
/// horizontal drag recognizers with zero slop delay.
class _TactileImmediateMultiDragRecognizer
    extends ImmediateMultiDragGestureRecognizer {
  _TactileImmediateMultiDragRecognizer({super.debugOwner});

  _TactileImmediatePointerState? _pendingState;

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) {
    final state = _TactileImmediatePointerState(
      event.position,
      event.kind,
      gestureSettings,
    );
    _pendingState = state;
    return state;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    final state = _pendingState;
    _pendingState = null;
    state?.acceptImmediately();
  }

  @override
  String get debugDescription => 'tactile immediate multidrag';
}

class _TactilePointerDrag extends Drag {
  _TactilePointerDrag(this.controller, this.initialPosition);

  final TactileReorderController controller;
  final Offset initialPosition;
  bool _receivedInitialUpdate = false;

  @override
  void update(DragUpdateDetails details) {
    // MultiDragPointerState._startDrag sends a synthetic initial update with
    // globalPosition == initialPosition and delta == pendingDelta. Only fold
    // delta in for that synthetic initial update so real moves never double-add.
    final position = !_receivedInitialUpdate &&
            details.globalPosition == initialPosition &&
            details.delta != Offset.zero
        ? details.globalPosition + details.delta
        : details.globalPosition;
    _receivedInitialUpdate = true;
    controller.updatePointer(position);
  }

  @override
  void end(DragEndDetails details) {
    controller.endDrag();
  }

  @override
  void cancel() {
    controller.cancelDrag();
  }
}

/// Interactive drag handle with `SystemMouseCursors.grab` hover cursor and
/// GestureArena-winning pickup (`_TactileImmediateMultiDragRecognizer`) routed
/// into [controller], preventing scroll conflicts with ancestor scrollables.
class TactileReorderHandle extends StatefulWidget {
  const TactileReorderHandle({
    super.key,
    required this.controller,
    required this.payloadBuilder,
    required this.itemContextProvider,
    required this.child,
    this.semanticsLabel,
  });

  final TactileReorderController controller;
  final TactileDragPayload Function() payloadBuilder;
  final BuildContext? Function() itemContextProvider;
  final Widget child;
  final String? semanticsLabel;

  @override
  State<TactileReorderHandle> createState() => _TactileReorderHandleState();
}

class _TactileReorderHandleState extends State<TactileReorderHandle> {
  Rect _resolveItemRect() {
    final targetContext = widget.itemContextProvider() ?? context;
    final renderObject = targetContext.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      return renderObject.localToGlobal(Offset.zero) & renderObject.size;
    }
    return Rect.zero;
  }

  Drag? _handleStart(Offset position) {
    if (widget.controller.isDragging) return null;
    final rect = _resolveItemRect();
    widget.controller.startDrag(
      context: context,
      payload: widget.payloadBuilder(),
      globalPointer: position,
      itemRect: rect,
    );
    return _TactilePointerDrag(widget.controller, position);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.controller.isDragging
          ? SystemMouseCursors.grabbing
          : SystemMouseCursors.grab,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          _TactileImmediateMultiDragRecognizer:
              GestureRecognizerFactoryWithHandlers<
                  _TactileImmediateMultiDragRecognizer>(
            () => _TactileImmediateMultiDragRecognizer(debugOwner: this),
            (_TactileImmediateMultiDragRecognizer instance) {
              instance.onStart = _handleStart;
            },
          ),
        },
        child: Semantics(
          label: widget.semanticsLabel,
          child: widget.child,
        ),
      ),
    );
  }
}

class _TactileDragOverlay extends StatefulWidget {
  const _TactileDragOverlay({required this.controller});

  final TactileReorderController controller;

  @override
  State<_TactileDragOverlay> createState() => _TactileDragOverlayState();
}

class _TactileDragOverlayState extends State<_TactileDragOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _liftController;
  late final AnimationController _hintAppearController;
  late final AnimationController _hintXController;
  late final AnimationController _hintYController;
  late final AnimationController _hintLengthController;
  late final Ticker _trackingTicker;

  Offset _displayTopLeft = Offset.zero;
  Duration _lastTick = Duration.zero;
  bool _hintVisible = false;
  Rect? _lastHintRect;
  (String, int, bool)? _lastSlotKey;
  Rect? _scrollableViewportRect;
  int _edgeScrollDirection = 0;
  Duration? _edgeZoneEnteredAt;

  @override
  void initState() {
    super.initState();
    final controller = widget.controller;
    final reduced = controller.reducedMotion;
    _displayTopLeft = controller.pointerPosition - controller.grabOffset;

    _liftController = AnimationController(
      vsync: this,
      duration: TactileReorderPhysics.liftDuration,
      value: reduced ? 1.0 : 0.0,
    );
    if (!reduced) {
      _liftController.forward();
    }

    _hintAppearController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 80),
      value: 0.0,
    );
    _hintXController = AnimationController.unbounded(vsync: this, value: 0.0);
    _hintYController = AnimationController.unbounded(vsync: this, value: 0.0);
    _hintLengthController =
        AnimationController.unbounded(vsync: this, value: 0.0);

    _trackingTicker = createTicker(_onTick)..start();

    controller.addListener(_syncFromController);
    _syncFromController();
  }

  void _onTick(Duration elapsed) {
    final dtSeconds = _lastTick == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final controller = widget.controller;
    if (!controller.reducedMotion) {
      final target = controller.pointerPosition - controller.grabOffset;
      final alpha = 1.0 - math.exp(-dtSeconds * 45.0);
      final next = Offset(
        _displayTopLeft.dx + (target.dx - _displayTopLeft.dx) * alpha,
        _displayTopLeft.dy + (target.dy - _displayTopLeft.dy) * alpha,
      );
      if ((next - _displayTopLeft).distanceSquared > 0.01) {
        setState(() => _displayTopLeft = next);
      } else if (_displayTopLeft != target) {
        setState(() => _displayTopLeft = target);
      }
    }

    _stepEdgeAutoScroll(elapsed, dtSeconds);
    controller.refreshTargetGeometry();
  }

  void _clearEdgeScrollState() {
    _edgeScrollDirection = 0;
    _edgeZoneEnteredAt = null;
  }

  void _stepEdgeAutoScroll(Duration elapsed, double dtSeconds) {
    final controller = widget.controller;
    final scrollable = controller.ancestorScrollable;
    if (scrollable == null || !scrollable.mounted) {
      _scrollableViewportRect = null;
      _clearEdgeScrollState();
      return;
    }

    final isVertical = controller.axis == TactileReorderAxis.vertical;
    final scrollAxis = scrollable.widget.axis;
    if ((isVertical && scrollAxis != Axis.vertical) ||
        (!isVertical && scrollAxis != Axis.horizontal)) {
      _scrollableViewportRect = null;
      _clearEdgeScrollState();
      return;
    }

    final renderObject = scrollable.context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      _scrollableViewportRect = null;
      _clearEdgeScrollState();
      return;
    }
    final viewportRect =
        renderObject.localToGlobal(Offset.zero) & renderObject.size;
    _scrollableViewportRect = viewportRect;

    if (!controller.hasPointerMoved) {
      _clearEdgeScrollState();
      return;
    }
    final position = scrollable.position;
    if (!position.hasPixels || !position.hasContentDimensions) {
      _clearEdgeScrollState();
      return;
    }

    final viewportExtent = isVertical ? viewportRect.height : viewportRect.width;
    final edgeZone = TactileReorderPhysics.edgeScrollZoneExtent(viewportExtent);
    if (edgeZone <= 0.0) {
      _clearEdgeScrollState();
      return;
    }

    final pointerCoord = isVertical
        ? controller.pointerPosition.dy -
            TactileReorderPhysics.edgeScrollVerticalPointerCompensation
        : controller.pointerPosition.dx;
    final leadingEdge = isVertical ? viewportRect.top : viewportRect.left;
    final trailingEdge = isVertical ? viewportRect.bottom : viewportRect.right;

    var zoneDir = 0;
    var fraction = 0.0;
    if (pointerCoord < leadingEdge + edgeZone) {
      zoneDir = -1;
      fraction =
          ((leadingEdge + edgeZone - pointerCoord) / edgeZone).clamp(0.0, 1.0);
    } else if (pointerCoord > trailingEdge - edgeZone) {
      zoneDir = 1;
      fraction = ((pointerCoord - (trailingEdge - edgeZone)) / edgeZone)
          .clamp(0.0, 1.0);
    }

    final canScrollLeading = position.pixels > position.minScrollExtent + 0.5;
    final canScrollTrailing = position.pixels < position.maxScrollExtent - 0.5;
    if ((zoneDir < 0 && !canScrollLeading) ||
        (zoneDir > 0 && !canScrollTrailing)) {
      zoneDir = 0;
    }

    if (zoneDir == 0) {
      _clearEdgeScrollState();
      return;
    }

    if (_edgeScrollDirection != zoneDir || _edgeZoneEnteredAt == null) {
      _edgeScrollDirection = zoneDir;
      _edgeZoneEnteredAt = elapsed;
      return;
    }

    final zoneElapsedSeconds =
        (elapsed - _edgeZoneEnteredAt!).inMicroseconds / 1e6;
    if (zoneElapsedSeconds < TactileReorderPhysics.edgeScrollDwellSeconds) {
      return;
    }

    final ramp = ((zoneElapsedSeconds -
                TactileReorderPhysics.edgeScrollDwellSeconds) /
            TactileReorderPhysics.edgeScrollRampSeconds)
        .clamp(0.0, 1.0);
    final speed = TactileReorderPhysics.edgeScrollSpeed(fraction) * ramp;
    final delta = zoneDir * speed * dtSeconds;
    if (delta == 0.0) return;

    final nextOffset = (position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((nextOffset - position.pixels).abs() > 0.1) {
      position.jumpTo(nextOffset);
      controller.refreshTargetAfterScroll();
    }
  }

  void _syncFromController() {
    if (!mounted) return;
    final controller = widget.controller;
    final reduced = controller.reducedMotion;
    if (reduced) {
      _displayTopLeft = controller.pointerPosition - controller.grabOffset;
    }

    final target = controller.activeTarget;
    final shouldShow = target != null;
    if (!shouldShow) {
      if (_hintVisible) {
        _hintVisible = false;
        _lastSlotKey = null;
        if (reduced) {
          _hintAppearController.value = 0.0;
        } else {
          _hintAppearController.reverse();
        }
      }
      setState(() {});
      return;
    }

    final rect = target.lineRect;
    final isVertical = controller.axis == TactileReorderAxis.vertical;
    final targetLength = isVertical ? rect.width : rect.height;
    final slotKey = (target.containerId, target.insertIndex, target.isDropZone);

    if (!_hintVisible || _lastHintRect == null || reduced) {
      _hintVisible = true;
      _lastHintRect = rect;
      _lastSlotKey = slotKey;
      _hintXController.value = rect.left;
      _hintYController.value = rect.top;
      _hintLengthController.value = targetLength;
      if (reduced) {
        _hintAppearController.value = 1.0;
      } else {
        _hintAppearController.forward(from: 0.0);
      }
    } else if (_lastSlotKey != slotKey) {
      _lastHintRect = rect;
      _lastSlotKey = slotKey;
      _hintXController.animateWith(
        SpringSimulation(
          TactileReorderPhysics.hintGlideSpring,
          _hintXController.value,
          rect.left,
          _hintXController.velocity,
        ),
      );
      _hintYController.animateWith(
        SpringSimulation(
          TactileReorderPhysics.hintGlideSpring,
          _hintYController.value,
          rect.top,
          _hintYController.velocity,
        ),
      );
      _hintLengthController.animateWith(
        SpringSimulation(
          TactileReorderPhysics.hintGlideSpring,
          _hintLengthController.value,
          targetLength,
          _hintLengthController.velocity,
        ),
      );
    } else if (_lastHintRect != rect) {
      _lastHintRect = rect;
      final closeEnoughToSnap = (!_hintXController.isAnimating &&
              !_hintYController.isAnimating &&
              !_hintLengthController.isAnimating) ||
          ((_hintYController.value - rect.top).abs() < 12.0 &&
              (_hintXController.value - rect.left).abs() < 12.0);
      if (closeEnoughToSnap) {
        _hintXController.value = rect.left;
        _hintYController.value = rect.top;
        _hintLengthController.value = targetLength;
      } else {
        _hintXController.animateWith(
          SpringSimulation(
            TactileReorderPhysics.hintGlideSpring,
            _hintXController.value,
            rect.left,
            _hintXController.velocity,
          ),
        );
        _hintYController.animateWith(
          SpringSimulation(
            TactileReorderPhysics.hintGlideSpring,
            _hintYController.value,
            rect.top,
            _hintYController.velocity,
          ),
        );
        _hintLengthController.animateWith(
          SpringSimulation(
            TactileReorderPhysics.hintGlideSpring,
            _hintLengthController.value,
            targetLength,
            _hintLengthController.velocity,
          ),
        );
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromController);
    _trackingTicker.dispose();
    _liftController.dispose();
    _hintAppearController.dispose();
    _hintXController.dispose();
    _hintYController.dispose();
    _hintLengthController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final payload = controller.activePayload;
    if (payload == null) return const SizedBox.shrink();

    final colors = context.shuyoColors;
    final reduced = controller.reducedMotion;
    final isVertical = controller.axis == TactileReorderAxis.vertical;
    final asideOffset = TactileReorderPhysics.liftAsideOffset(controller.axis);
    final hintColor =
        colors.textPrimary.withValues(alpha: TactileReorderPhysics.dropHintOpacity);

    return Positioned.fill(
      child: MouseRegion(
        key: const ValueKey('tactile-drag-cursor-region'),
        cursor: SystemMouseCursors.grabbing,
        opaque: false,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _liftController,
              _hintAppearController,
              _hintXController,
              _hintYController,
              _hintLengthController,
            ]),
            builder: (context, child) {
              final pop = reduced
                  ? 0.0
                  : TactileReorderPhysics.liftCurve
                      .transform(_liftController.value);
              final scale = reduced
                  ? 1.0
                  : lerpDouble(1.0, TactileReorderPhysics.liftedScale, pop)!;
              final offset = reduced
                  ? Offset.zero
                  : Offset(asideOffset.dx * pop, asideOffset.dy * pop);
              final appear = reduced
                  ? _hintAppearController.value
                  : Curves.easeOutCubic.transform(_hintAppearController.value);
              final hintLength =
                  math.max(0.0, _hintLengthController.value);

              final viewportSize = MediaQuery.sizeOf(context);
              final rawLeft = _displayTopLeft.dx + offset.dx;
              final rawTop = _displayTopLeft.dy + offset.dy;
              final previewWidth = controller.itemSize.width;
              final previewHeight = controller.itemSize.height;
              final double clampedLeft = previewWidth > 0
                  ? rawLeft
                      .clamp(
                        8.0,
                        math.max(8.0, viewportSize.width - previewWidth - 8.0),
                      )
                      .toDouble()
                  : rawLeft;
              final double clampedTop = previewHeight > 0
                  ? rawTop
                      .clamp(
                        8.0,
                        math.max(
                            8.0, viewportSize.height - previewHeight - 8.0),
                      )
                      .toDouble()
                  : rawTop;

              final scrollViewport = _scrollableViewportRect;
              final hintCoord =
                  isVertical ? _hintYController.value : _hintXController.value;
              final hintInsideViewport = scrollViewport == null ||
                  (isVertical
                      ? (hintCoord >= scrollViewport.top - 1.0 &&
                          hintCoord <= scrollViewport.bottom + 1.0)
                      : (hintCoord >= scrollViewport.left - 1.0 &&
                          hintCoord <= scrollViewport.right + 1.0));

              return Stack(
                children: [
                  if ((_hintVisible || appear > 0.001) &&
                      hintLength > 0 &&
                      hintInsideViewport)
                    Positioned(
                      left: _hintXController.value,
                      top: _hintYController.value,
                      width: isVertical
                          ? hintLength
                          : TactileReorderPhysics.dropHintThickness,
                      height: isVertical
                          ? TactileReorderPhysics.dropHintThickness
                          : hintLength,
                      child: Transform.scale(
                        scaleX: isVertical ? appear : 1.0,
                        scaleY: isVertical ? 1.0 : appear,
                        alignment: Alignment.center,
                        child: DecoratedBox(
                          key: const ValueKey('tactile-drop-hint-line'),
                          decoration: BoxDecoration(
                            color: hintColor,
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: clampedLeft,
                    top: clampedTop,
                    width: previewWidth > 0 ? previewWidth : null,
                    height: previewHeight > 0 ? previewHeight : null,
                    child: Transform.scale(
                      key: const ValueKey('tactile-lifted-preview'),
                      scale: scale,
                      alignment: Alignment.center,
                      child: Material(
                        color: colors.surface,
                        elevation: reduced ? 2 : (8 * pop.clamp(0.0, 1.0)),
                        shadowColor: Colors.black.withValues(
                          alpha: colors.brightness == Brightness.light
                              ? 0.16
                              : 0.42,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: child,
                      ),
                    ),
                  ),
                ],
              );
            },
            child: payload.previewBuilder(context, controller.itemSize),
          ),
        ),
      ),
    );
  }
}
