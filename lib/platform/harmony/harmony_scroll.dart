import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';

/// Insets belong to the scrolling content so it can pass under the title.
class HarmonyScrollInsets extends InheritedWidget {
  const HarmonyScrollInsets({
    super.key,
    required this.top,
    required super.child,
  });
  final double top;
  static double topOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HarmonyScrollInsets>()?.top ??
      0;
  @override
  bool updateShouldNotify(HarmonyScrollInsets oldWidget) =>
      oldWidget.top != top;
}

/// A single live backdrop for the bar, fading to the original page at its edge.
class HarmonyBarBackdrop extends StatelessWidget {
  const HarmonyBarBackdrop({
    super.key,
    this.atTop = true,
    this.strength = 1,
    this.feather = 32,
  });
  final bool atTop;
  final double strength, feather;
  static final _blur = ImageFilter.blur(
    sigmaX: 7,
    sigmaY: 7,
    tileMode: TileMode.clamp,
  );

  @override
  Widget build(BuildContext context) {
    if (strength <= 0) return const SizedBox.expand();
    return IgnorePointer(
      child: ClipRect(
        child: BackdropFilter(
          filter: _blur,
          child: CustomPaint(
            painter: _BarBackdropPainter(
              color: Theme.of(context).scaffoldBackgroundColor,
              atTop: atTop,
              strength: strength,
              feather: feather,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _BarBackdropPainter extends CustomPainter {
  const _BarBackdropPainter({
    required this.color,
    required this.atTop,
    required this.strength,
    required this.feather,
  });
  final Color color;
  final bool atTop;
  final double strength, feather;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final region = Offset.zero & size;
    final fadeStart = 1 - math.min(feather, size.height) / size.height;
    final begin = atTop ? Alignment.topCenter : Alignment.bottomCenter;
    final end = atTop ? Alignment.bottomCenter : Alignment.topCenter;
    canvas.drawRect(
      region,
      Paint()
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: [color.withValues(alpha: .83), color.withValues(alpha: .53)],
          stops: [0, fadeStart],
        ).createShader(region),
    );
    // BackdropFilter already isolates this painter and the blurred pixels
    // together. Mask that layer in place and reveal the sharp page beneath it.
    final mask = Colors.white.withValues(alpha: strength);
    canvas.drawRect(
      region,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: [mask, mask, mask.withValues(alpha: 0)],
          stops: [0, fadeStart, 1],
        ).createShader(region),
    );
  }

  @override
  bool shouldRepaint(_BarBackdropPainter old) =>
      (color, atTop, strength, feather) !=
      (old.color, old.atTop, old.strength, old.feather);
}

class HarmonyScrollFrame extends StatefulWidget {
  const HarmonyScrollFrame({
    super.key,
    required this.body,
    required this.header,
    this.searchExtent = 0,
    this.pinnedHeight = 56,
  });
  final Widget body;
  final Widget Function(BuildContext, double) header;
  final double searchExtent, pinnedHeight;
  @override
  State<HarmonyScrollFrame> createState() => _HarmonyScrollFrameState();
}

class _HarmonyScrollFrameState extends State<HarmonyScrollFrame> {
  static const _blurScrollDistance = 56.0;
  final _collapse = ValueNotifier<double>(0);
  final _material = ValueNotifier<double>(0);
  double _scrollOffset = 0;

  void _updateScroll(double offset) {
    _scrollOffset = offset;
    final search = widget.searchExtent;
    _collapse.value = search > 0 ? (offset / search).clamp(0.0, 1.0) : 0;
    _material.value = ((offset - search) / _blurScrollDistance).clamp(0.0, 1.0);
  }

  @override
  void didUpdateWidget(HarmonyScrollFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchExtent != oldWidget.searchExtent) {
      _updateScroll(_scrollOffset);
    }
  }

  @override
  void dispose() {
    _collapse.dispose();
    _material.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = MediaQuery.paddingOf(context).top;
    final search = widget.searchExtent;
    final restingHeight = status + widget.pinnedHeight + search;
    return Stack(
      fit: StackFit.expand,
      children: [
        HarmonyScrollInsets(
          top: restingHeight,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                _updateScroll(n.metrics.extentBefore);
              }
              return false;
            },
            child: widget.body,
          ),
        ),
        ValueListenableBuilder<double>(
          valueListenable: _collapse,
          child: search == 0 ? widget.header(context, 0) : null,
          builder: (context, t, fixedHeader) {
            final h = lerpDouble(
              restingHeight,
              status + widget.pinnedHeight,
              t,
            )!;
            return Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: h,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _material,
                      builder: (context, strength, _) =>
                          HarmonyBarBackdrop(strength: strength),
                    ),
                  ),
                  Positioned(
                    top: status,
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: fixedHeader ?? widget.header(context, t),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
