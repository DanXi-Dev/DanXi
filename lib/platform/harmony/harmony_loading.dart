import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:flutter_progress_dialog/flutter_progress_dialog.dart' as dialog;

class DanxiLoading extends StatelessWidget {
  const DanxiLoading({
    super.key,
    this.size = 28,
    this.color,
    this.semanticsLabel,
    this.useNative = true,
  });
  final double size;
  final Color? color;
  final String? semanticsLabel;
  final bool useNative;

  @override
  Widget build(BuildContext context) {
    if (!PlatformX.isHarmonyOS) return PlatformCircularProgressIndicator();
    final ink = color ?? Theme.of(context).colorScheme.primary;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final fallback = _Planet(
      color: ink,
      animate: !reduced && TickerMode.of(context),
    );
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Semantics(
        label:
            semanticsLabel ??
            MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
        child: SizedBox.square(
          dimension: size,
          child: reduced || !useNative
              ? fallback
              : HarmonyView(
                  type: 'loading',
                  configuration: jsonEncode({'accent': ink.toARGB32()}),
                  onAction: (_, _) {},
                  fallback: fallback,
                ),
        ),
      ),
    );
  }
}

/// Used while Flutter composites a covered system control or the host is starting.
class _Planet extends StatefulWidget {
  const _Planet({required this.color, required this.animate});
  final Color color;
  final bool animate;
  @override
  State<_Planet> createState() => _PlanetState();
}

class _PlanetState extends State<_Planet> with SingleTickerProviderStateMixin {
  late final AnimationController motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  void _update() {
    if (widget.animate) {
      motion.repeat();
    } else {
      motion.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(_Planet old) {
    super.didUpdateWidget(old);
    if (old.animate != widget.animate) _update();
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _OrbitPainter(motion, widget.color)),
  );
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.motion, this.ink) : super(repaint: motion);
  final Animation<double> motion;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * .35;
    final c = size.center(Offset.zero);
    final paint = Paint()
      ..color = ink.withValues(alpha: .5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .19;
    canvas.drawCircle(c, r * .78, paint);
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-.48);
    paint.style = PaintingStyle.fill;
    for (var i = 8; i >= 0; i--) {
      final angle = 2 * math.pi * motion.value - i * .14;
      paint.color = ink.withValues(alpha: (9 - i) / 9);
      canvas.drawCircle(
        Offset(r * 1.15 * math.cos(angle), r * .48 * math.sin(angle)),
        r * (.19 - i * .015),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.ink != ink || old.motion != motion;
}

class DanxiRefresh extends StatefulWidget {
  const DanxiRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.edgeOffset = 0,
    this.color,
    this.backgroundColor,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });
  final RefreshCallback onRefresh;
  final Widget child;
  final Color? color, backgroundColor;
  final double edgeOffset;
  final ScrollNotificationPredicate notificationPredicate;
  @override
  DanxiRefreshState createState() => DanxiRefreshState();
}

class DanxiRefreshState extends State<DanxiRefresh>
    with SingleTickerProviderStateMixin {
  // ArkUI Refresh uses 64 vp without a text prompt. The pull grows less
  // sensitive as it extends, and the user's release commits the refresh.
  static const double _threshold = 64;
  static const double _pullLimit = 128;
  late final _offset = AnimationController.unbounded(vsync: this);
  final _material = GlobalKey<RefreshIndicatorState>();
  double _rawPull = 0;
  int? _dragDepth;
  bool _thresholdSignaled = false;
  bool _refreshing = false;
  Future<void>? _pending;

  Future<void> _settle(double target) async {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _offset.value = target;
      return;
    }
    try {
      await _offset
          .animateTo(
            target,
            duration: Duration(milliseconds: target == 0 ? 240 : 165),
            curve: Curves.easeOutCubic,
          )
          .orCancel;
    } on TickerCanceled {
      // A new pull can take over while the content is settling.
    }
  }

  Future<void> show({bool atTop = true}) {
    if (!PlatformX.isHarmonyOS) {
      return _material.currentState?.show(atTop: atTop) ?? Future<void>.value();
    }
    return _pending ??= _refresh().whenComplete(() {
      _pending = null;
    });
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await Future.wait<void>([
        _settle(_threshold),
        Future<void>.sync(widget.onRefresh),
      ]);
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
        await _settle(0);
      }
    }
  }

  void _pull(double delta, int depth) {
    if (_dragDepth == null) {
      _offset.stop();
      _rawPull = _pullLimit * _offset.value / (_pullLimit - _offset.value);
      _dragDepth = depth;
    }
    _rawPull = math.max(0, _rawPull + delta);
    _offset.value = _pullLimit * _rawPull / (_pullLimit + _rawPull);
    if (_offset.value >= _threshold && !_thresholdSignaled) {
      _thresholdSignaled = true;
      HapticFeedbackUtil.selection();
    }
  }

  void _release() {
    final commit = _offset.value >= _threshold;
    _dragDepth = null;
    _rawPull = 0;
    _thresholdSignaled = false;
    if (commit) {
      unawaited(
        show().catchError((Object error, StackTrace stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'DanXi refresh',
            ),
          );
        }),
      );
    } else {
      unawaited(_settle(0));
    }
  }

  bool _scroll(ScrollNotification n) {
    if (_pending != null ||
        n.metrics.axisDirection != AxisDirection.down ||
        !widget.notificationPredicate(n) ||
        (_dragDepth != null && n.depth != _dragDepth))
      return false;
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll < 0 &&
        n.metrics.extentBefore == 0) {
      _pull(-n.overscroll, n.depth);
    } else if (_dragDepth != null) {
      if (n is ScrollEndNotification ||
          (n is ScrollUpdateNotification && n.dragDetails == null)) {
        _release();
      } else if (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) > 0) {
        _pull(-n.scrollDelta!, n.depth);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformX.isHarmonyOS) {
      return RefreshIndicator(
        key: _material,
        edgeOffset: widget.edgeOffset,
        color: widget.color,
        backgroundColor: widget.backgroundColor,
        onRefresh: widget.onRefresh,
        notificationPredicate: widget.notificationPredicate,
        child: widget.child,
      );
    }
    final ink = Theme.of(context).colorScheme.onSurfaceVariant;
    final label = MaterialLocalizations.of(
      context,
    ).refreshIndicatorSemanticLabel;
    return NotificationListener<ScrollNotification>(
      onNotification: _scroll,
      child: AnimatedBuilder(
        animation: _offset,
        child: widget.child,
        builder: (context, list) {
          final extent = _offset.value;
          final fraction = (extent / _threshold).clamp(0.0, 1.0);
          final size = 16 + 16 * fraction;
          // Keep the list mounted through every phase, including rest.
          return ClipRect(
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Transform.translate(offset: Offset(0, extent), child: list),
                if (extent > 1)
                  Positioned(
                    top: widget.edgeOffset,
                    height: extent,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: ClipRect(
                        child: Center(
                          child: _refreshing
                              ? DanxiLoading(
                                  size: size,
                                  color: ink,
                                  semanticsLabel: label,
                                )
                              : SizedBox.square(
                                  dimension: size,
                                  child: CustomPaint(
                                    painter: _OrbitPainter(
                                      AlwaysStoppedAnimation<double>(
                                        fraction * .75,
                                      ),
                                      ink.withValues(alpha: fraction),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

dialog.ProgressFuture showDanxiProgressDialog({
  required BuildContext context,
  required String loadingText,
}) {
  if (!PlatformX.isHarmonyOS)
    return dialog.showProgressDialog(
      context: context,
      loadingText: loadingText,
    );
  final theme = Theme.of(context);
  return dialog.showProgressDialog(
    context: context,
    loading: Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DanxiLoading(),
            const SizedBox(width: 12),
            Flexible(
              child: Text(loadingText, style: theme.textTheme.bodyLarge),
            ),
          ],
        ),
      ),
    ),
  );
}
