import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_motion.dart';

/// Hosts the mobile library drawer without letting closed-state edge drags
/// steal horizontal gestures from child strips, while registering `PopScope`
/// ownership so Android Back / predictive back closes an open drawer.
class LibraryDrawerHost extends StatefulWidget {
  const LibraryDrawerHost({
    super.key,
    required this.drawer,
    required this.edgeDragWidth,
    required this.scrimColor,
    required this.onDrawerChanged,
    required this.child,
  });

  final Widget? drawer;
  final double? edgeDragWidth;
  final Color scrimColor;
  final ValueChanged<bool>? onDrawerChanged;
  final Widget child;

  static LibraryDrawerHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<LibraryDrawerHostState>();

  static void open(BuildContext context) {
    final host = maybeOf(context);
    if (host != null) {
      host.open();
    } else {
      Scaffold.maybeOf(context)?.openDrawer();
    }
  }

  static void close(BuildContext context) {
    final host = maybeOf(context);
    if (host != null) {
      host.close();
    } else {
      Scaffold.maybeOf(context)?.closeDrawer();
    }
  }

  @override
  State<LibraryDrawerHost> createState() => LibraryDrawerHostState();
}

class LibraryDrawerHostState extends State<LibraryDrawerHost>
    with SingleTickerProviderStateMixin {
  static const Duration _baseSettleDuration = Duration(milliseconds: 246);
  static const double _minFlingVelocity = 365.0;
  static const double _fallbackDrawerWidth = 304.0;

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: _baseSettleDuration)
        ..addListener(() {
          setState(() {});
        });

  final GlobalKey _drawerKey = GlobalKey();
  final FocusScopeNode _focusScopeNode = FocusScopeNode();
  bool _reportedOpen = false;

  bool get isOpen =>
      widget.drawer != null && (_reportedOpen || !_controller.isDismissed);

  double get _drawerWidth {
    final box = _drawerKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.size.width ?? _fallbackDrawerWidth;
  }

  bool get _isDesktop => switch (Theme.of(context).platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => false,
    TargetPlatform.macOS ||
    TargetPlatform.linux ||
    TargetPlatform.windows => true,
  };

  void _notifyOpenChanged(bool opened) {
    if (_reportedOpen == opened) return;
    _reportedOpen = opened;
    widget.onDrawerChanged?.call(opened);
    if (opened) {
      FocusScope.of(context).setFirstFocus(_focusScopeNode);
    }
  }

  void open() {
    if (widget.drawer == null) return;
    final reduced = AppMotion.isReduced(context);
    _controller.duration = reduced ? Duration.zero : _baseSettleDuration;
    if (reduced) {
      _controller.value = 1.0;
    } else {
      _controller.fling();
    }
    _notifyOpenChanged(true);
  }

  void close() {
    final reduced = AppMotion.isReduced(context);
    _controller.duration = reduced ? Duration.zero : _baseSettleDuration;
    if (reduced) {
      _controller.value = 0.0;
    } else {
      _controller.fling(velocity: -1.0);
    }
    _notifyOpenChanged(false);
  }

  bool _canAcceptClosedDrag(Offset globalPosition) {
    if (widget.drawer == null || _isDesktop || !_controller.isDismissed) {
      return false;
    }
    final width = widget.edgeDragWidth;
    if (width == null || width <= 0) return false;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return false;
    final local = box.globalToLocal(globalPosition);
    if (!box.size.contains(local)) return false;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return rtl ? local.dx >= box.size.width - width : local.dx <= width;
  }

  int get _directionFactor =>
      Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _handleDragDown(DragDownDetails details) {
    _controller.stop();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta;
    if (delta == null) return;
    _controller.value += delta / _drawerWidth * _directionFactor;
    final opened = _controller.value > 0.5;
    _notifyOpenChanged(opened);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_controller.isDismissed) {
      _notifyOpenChanged(false);
      return;
    }
    final reduced = AppMotion.isReduced(context);
    _controller.duration = reduced ? Duration.zero : _baseSettleDuration;
    final vx = details.velocity.pixelsPerSecond.dx;
    if (vx.abs() >= _minFlingVelocity) {
      final visualVelocity = vx / _drawerWidth * _directionFactor;
      final opening = visualVelocity > 0.0;
      if (reduced) {
        _controller.value = opening ? 1.0 : 0.0;
      } else {
        _controller.fling(velocity: visualVelocity);
      }
      _notifyOpenChanged(opening);
    } else if (_controller.value < 0.5) {
      close();
    } else {
      open();
    }
  }

  void _handleDragCancel() {
    if (_controller.isDismissed || _controller.isAnimating) return;
    if (_controller.value < 0.5) {
      close();
    } else {
      open();
    }
  }

  @override
  void didUpdateWidget(LibraryDrawerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drawer == null && (!_controller.isDismissed || _reportedOpen)) {
      _controller.value = 0.0;
      _reportedOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onDrawerChanged?.call(false);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusScopeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawer = widget.drawer;
    final showDrawerOverlay = drawer != null && !_controller.isDismissed;
    final platformHasBackButton =
        Theme.of(context).platform == TargetPlatform.android;

    Widget content = widget.child;
    if (drawer != null && !_isDesktop) {
      // Ancestor placement lets child horizontal strips (filter chips,
      // Continue Watching) win the arena before the drawer claims a drag.
      // Keep the detector mounted for the whole drag so moving off 0.0
      // never disposes the active recognizer mid-gesture.
      content = RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: <Type, GestureRecognizerFactory>{
          _LeftHalfRightDragRecognizer:
              GestureRecognizerFactoryWithHandlers<
                _LeftHalfRightDragRecognizer
              >(
                () => _LeftHalfRightDragRecognizer(
                  canAcceptDown: _canAcceptClosedDrag,
                  debugOwner: this,
                ),
                (_LeftHalfRightDragRecognizer instance) {
                  instance
                    ..canAcceptDown = _canAcceptClosedDrag
                    ..onDown = _handleDragDown
                    ..onUpdate = _handleDragUpdate
                    ..onEnd = _handleDragEnd
                    ..onCancel = _handleDragCancel;
                },
              ),
        },
        child: content,
      );
    }

    return PopScope(
      canPop: !isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isOpen) close();
      },
      child: Stack(
        children: [
          content,
          if (showDrawerOverlay)
            GestureDetector(
              onHorizontalDragDown: _handleDragDown,
              onHorizontalDragUpdate: _handleDragUpdate,
              onHorizontalDragEnd: _handleDragEnd,
              onHorizontalDragCancel: _handleDragCancel,
              excludeFromSemantics: true,
              child: RepaintBoundary(
                child: Stack(
                  children: [
                    BlockSemantics(
                      child: ExcludeSemantics(
                        excluding: platformHasBackButton,
                        child: GestureDetector(
                          onTap: close,
                          child: Semantics(
                            label: MaterialLocalizations.of(
                              context,
                            ).modalBarrierDismissLabel,
                            child: ColoredBox(
                              color: widget.scrimColor.withValues(
                                alpha: widget.scrimColor.a * _controller.value,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        widthFactor: _controller.value,
                        child: RepaintBoundary(
                          child: FocusScope(
                            key: _drawerKey,
                            node: _focusScopeNode,
                            child: drawer,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LeftHalfRightDragRecognizer extends HorizontalDragGestureRecognizer {
  _LeftHalfRightDragRecognizer({required this.canAcceptDown, super.debugOwner});

  bool Function(Offset globalPosition) canAcceptDown;
  double _initialDeltaDx = 0;
  bool _resolved = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!canAcceptDown(event.position)) return;
    _initialDeltaDx = 0;
    _resolved = false;
    super.addAllowedPointer(event);
  }

  @override
  void acceptGesture(int pointer) {
    _resolved = true;
    super.acceptGesture(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    _resolved = true;
    super.rejectGesture(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_resolved && event is PointerMoveEvent) {
      _initialDeltaDx += event.delta.dx;
      if (_initialDeltaDx < -2) {
        resolve(GestureDisposition.rejected);
        return;
      }
    }
    super.handleEvent(event);
  }
}
