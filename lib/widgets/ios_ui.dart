import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:vocab/theme/ios_theme.dart';

/// Short toast near the bottom — replaces Material [SnackBar].
Future<void> showIosToast(BuildContext context, String message) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _IosToastBanner(
      message: message,
      onDismissed: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _IosToastBanner extends StatefulWidget {
  const _IosToastBanner({
    required this.message,
    required this.onDismissed,
  });

  final String message;
  final VoidCallback onDismissed;

  @override
  State<_IosToastBanner> createState() => _IosToastBannerState();
}

class _IosToastBannerState extends State<_IosToastBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
    _timer = Timer(const Duration(milliseconds: 2200), _dismiss);
  }

  Future<void> _dismiss() async {
    if (!mounted) return;
    await _controller.reverse();
    if (mounted) widget.onDismissed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom + 88,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _opacity,
          child: SlideTransition(
            position: _slide,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: CupertinoColors.tertiarySystemBackground
                        .resolveFrom(context)
                        .withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: IosTheme.separator(context).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Text(
                      widget.message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: IosTheme.label(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> showIosConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  bool isDestructive = false,
  String cancelLabel = '取消',
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(body),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        CupertinoDialogAction(
          isDestructiveAction: isDestructive,
          isDefaultAction: !isDestructive,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

Future<T?> showIosActionSheet<T>({
  required BuildContext context,
  String? title,
  String? message,
  required List<IosActionSheetItem<T>> actions,
  String cancelLabel = '取消',
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: title == null ? null : Text(title),
      message: message == null ? null : Text(message),
      actions: [
        for (final action in actions)
          CupertinoActionSheetAction(
            isDestructiveAction: action.isDestructive,
            isDefaultAction: action.isDefault,
            onPressed: () => Navigator.pop(ctx, action.value),
            child: Text(action.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(ctx),
        child: Text(cancelLabel),
      ),
    ),
  );
}

class IosActionSheetItem<T> {
  const IosActionSheetItem({
    required this.label,
    required this.value,
    this.isDestructive = false,
    this.isDefault = false,
  });

  final String label;
  final T value;
  final bool isDestructive;
  final bool isDefault;
}

/// Push with iOS transition.
Future<T?> pushCupertino<T>(BuildContext context, Widget page) {
  return Navigator.of(context).push<T>(
    CupertinoPageRoute<T>(builder: (_) => page),
  );
}

/// Full-height modal sheet with frosted top bar — replaces Material bottom sheets.
Future<T?> showIosSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      final height = MediaQuery.sizeOf(ctx).height * 0.94;
      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: ColoredBox(
                color: IosTheme.systemBackground(ctx),
                child: builder(ctx),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Full-height sheet with all-or-nothing dismiss (no half-collapsed detent).
///
/// Drag the grabber / top chrome down, or pull down when the list is at the
/// top: release past the threshold (or fling) to close fully; otherwise the
/// sheet springs back open. [builder] should attach [scrollController] to its
/// primary scroll view so top-overscroll can dismiss.
Future<T?> showIosDraggableSheet<T>({
  required BuildContext context,
  required Widget Function(
    BuildContext context,
    ScrollController scrollController,
  ) builder,
  double heightFactor = 0.94,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _IosDraggableSheet<T>(
      heightFactor: heightFactor,
      builder: builder,
    ),
  );
}

class _IosDraggableSheet<T> extends StatefulWidget {
  const _IosDraggableSheet({
    required this.builder,
    required this.heightFactor,
  });

  final Widget Function(
    BuildContext context,
    ScrollController scrollController,
  ) builder;
  final double heightFactor;

  @override
  State<_IosDraggableSheet<T>> createState() => _IosDraggableSheetState<T>();
}

class _IosDraggableSheetState<T> extends State<_IosDraggableSheet<T>>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  /// Pixel offset of the sheet — must be unbounded (not 0..1).
  late final AnimationController _offsetAnim;
  double _dragOffset = 0;
  bool _dismissing = false;

  /// Active pointer that is driving a dismiss drag from the content area.
  int? _dismissPointer;
  double _pointerVelocityY = 0;
  Duration? _lastMoveTime;
  Offset? _lastMovePosition;

  static const _dismissDistance = 110.0;
  static const _dismissVelocity = 650.0;
  static const _pullArmSlop = 6.0;

  @override
  void initState() {
    super.initState();
    // Unbounded so we can animate real pixel offsets. A normal 0..1
    // controller was clamping dismiss start → 1px, causing a full-size flash
    // before the Cupertino route's own slide-away.
    _offsetAnim = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        setState(() => _dragOffset = _offsetAnim.value);
      });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _offsetAnim.dispose();
    super.dispose();
  }

  bool get _atScrollTop =>
      !_scrollController.hasClients || _scrollController.offset <= 0.5;

  void _applyDragDelta(double dy) {
    if (_dismissing) return;
    if (_offsetAnim.isAnimating) _offsetAnim.stop();
    final next =
        (_dragOffset + dy).clamp(0.0, MediaQuery.sizeOf(context).height);
    if (next == _dragOffset) return;
    _offsetAnim.value = next;
    setState(() => _dragOffset = next);
    // Keep list pinned at top while the sheet itself is moving.
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _animateOffsetTo(
    double target, {
    required Duration duration,
    required Curve curve,
  }) async {
    final start = _dragOffset;
    if ((target - start).abs() < 0.5) {
      _offsetAnim.value = target;
      setState(() => _dragOffset = target);
      return;
    }
    _offsetAnim.value = start;
    await _offsetAnim.animateTo(target, duration: duration, curve: curve);
  }

  Future<void> _finishDrag({required double velocity}) async {
    if (_dismissing) return;
    final shouldDismiss =
        velocity > _dismissVelocity || _dragOffset > _dismissDistance;
    if (shouldDismiss) {
      await _dismissFully(velocity: velocity);
      return;
    }
    if (_dragOffset <= 0) return;
    await _animateOffsetTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _dismissFully({double velocity = 0}) async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final start = _dragOffset;
    final distance = (screenHeight - start).clamp(1.0, screenHeight);
    final ms = velocity > 0
        ? (distance / velocity * 1000).clamp(120.0, 280.0).round()
        : 220;
    await _animateOffsetTo(
      screenHeight,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeIn,
    );
    if (!mounted) return;
    // Interactive dismiss already slid the sheet away — drop the route
    // without CupertinoModalPopup's reverse transition (that flash of a
    // full-size card before sliding down again).
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route != null) {
      navigator.removeRoute(route);
    } else {
      navigator.pop();
    }
  }

  void _trackPointerVelocity(PointerEvent event) {
    final now = event.timeStamp;
    final pos = event.position;
    final lastTime = _lastMoveTime;
    final lastPos = _lastMovePosition;
    if (lastTime != null && lastPos != null) {
      final dt = (now - lastTime).inMicroseconds / 1e6;
      if (dt > 0) {
        _pointerVelocityY = (pos.dy - lastPos.dy) / dt;
      }
    }
    _lastMoveTime = now;
    _lastMovePosition = pos;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_dismissing) return;
    // A new touch may start a dismiss once we see enough downward pull at top.
    _dismissPointer = null;
    _pointerVelocityY = 0;
    _lastMoveTime = event.timeStamp;
    _lastMovePosition = event.position;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_dismissing) return;
    _trackPointerVelocity(event);
    final dy = event.delta.dy;

    // Already dismissing with this pointer: all movement drives the sheet.
    if (_dismissPointer == event.pointer) {
      _applyDragDelta(dy);
      return;
    }

    // Arm dismiss when list is at top and user pulls down far enough.
    if (_atScrollTop && dy > 0) {
      final next = _dragOffset + dy;
      if (next > _pullArmSlop || _dragOffset > 0) {
        _dismissPointer = event.pointer;
        _applyDragDelta(dy);
        return;
      }
    }

    // If sheet is already offset (e.g. from grabber), keep driving it.
    if (_dragOffset > 0 && dy != 0) {
      _dismissPointer = event.pointer;
      _applyDragDelta(dy);
    }
  }

  void _onPointerUpOrCancel(PointerEvent event) {
    if (_dismissPointer != event.pointer && _dragOffset <= 0) {
      _lastMoveTime = null;
      _lastMovePosition = null;
      return;
    }
    final velocity = _pointerVelocityY;
    _dismissPointer = null;
    _lastMoveTime = null;
    _lastMovePosition = null;
    _pointerVelocityY = 0;
    if (_dragOffset > 0) {
      _finishDrag(velocity: velocity);
    }
  }

  void _onGrabberDragUpdate(DragUpdateDetails details) {
    _applyDragDelta(details.delta.dy);
  }

  void _onGrabberDragEnd(DragEndDetails details) {
    _finishDrag(velocity: details.primaryVelocity ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * widget.heightFactor;
    final progress = (MediaQuery.sizeOf(context).height <= 0)
        ? 0.0
        : (_dragOffset / MediaQuery.sizeOf(context).height).clamp(0.0, 1.0);

    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: CupertinoColors.black
                  .withValues(alpha: 0.25 * (1 - progress)),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Transform.translate(
            offset: Offset(0, _dragOffset),
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(14)),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: ColoredBox(
                    color: IosTheme.systemBackground(context),
                    child: Column(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragUpdate: _onGrabberDragUpdate,
                          onVerticalDragEnd: _onGrabberDragEnd,
                          child: const _IosSheetGrabber(),
                        ),
                        Expanded(
                          // Listener runs alongside the scroll view, so a
                          // downward pull anywhere at the top can dismiss —
                          // not only the grabber.
                          child: Listener(
                            behavior: HitTestBehavior.translucent,
                            onPointerDown: _onPointerDown,
                            onPointerMove: _onPointerMove,
                            onPointerUp: _onPointerUpOrCancel,
                            onPointerCancel: _onPointerUpOrCancel,
                            child: widget.builder(context, _scrollController),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _IosSheetGrabber extends StatelessWidget {
  const _IosSheetGrabber();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 24,
      child: Center(
        child: Container(
          width: 36,
          height: 5,
          decoration: BoxDecoration(
            color: IosTheme.tertiaryLabel(context).withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}

/// Inset rounded surface used for content blocks (no elevation).
class IosInsetSurface extends StatelessWidget {
  const IosInsetSurface({
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.borderRadius = 12,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: IosTheme.secondaryGroupedBackground(context),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Soft press feedback without Material ink splash.
class IosPressable extends StatefulWidget {
  const IosPressable({
    required this.child,
    this.onTap,
    this.borderRadius,
    this.pressedOpacity = 0.55,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final double pressedOpacity;

  @override
  State<IosPressable> createState() => _IosPressableState();
}

class _IosPressableState extends State<IosPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      onTap: widget.onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 90),
        opacity: _pressed ? widget.pressedOpacity : 1,
        child: widget.child,
      ),
    );
  }
}

class IosProgressBar extends StatelessWidget {
  const IosProgressBar({
    required this.value,
    this.height = 4,
    super.key,
  });

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: IosTheme.secondarySystemFill(context)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: clamped,
              child: ColoredBox(
                color: CupertinoTheme.of(context).primaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Footer caption under a grouped section.
class IosSectionFooter extends StatelessWidget {
  const IosSectionFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 6, 32, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: IosTheme.secondaryLabel(context),
        ),
      ),
    );
  }
}

Future<String?> showIosTextPrompt(
  BuildContext context, {
  required String title,
  String? message,
  String? initialValue,
  String? placeholder,
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
  String confirmLabel = '儲存',
  String cancelLabel = '取消',
  int maxLines = 1,
}) async {
  final controller = TextEditingController(text: initialValue ?? '');
  final result = await showCupertinoDialog<String>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          children: [
            if (message != null) ...[
              Text(message),
              const SizedBox(height: 10),
            ],
            CupertinoTextField(
              controller: controller,
              placeholder: placeholder,
              keyboardType: keyboardType,
              inputFormatters: inputFormatters,
              maxLines: maxLines,
              autofocus: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(ctx),
          child: Text(cancelLabel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result;
}
