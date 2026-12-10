import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart';

/// Only time-sensitive cards subscribe to the minute clock.
class CampusClock extends InheritedNotifier<ValueNotifier<DateTime>> {
  const CampusClock({super.key, required super.notifier, required super.child});
  static DateTime of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CampusClock>()
          ?.notifier
          ?.value ??
      DateTime.now();
}

class CampusBoardHeader extends StatelessWidget {
  const CampusBoardHeader({
    super.key,
    required this.progress,
    required this.campus,
    required this.chooseCampus,
    required this.openCode,
    required this.openSettings,
    required this.openExams,
    this.personName,
    required this.now,
    this.week,
  });
  final double progress;
  final Campus campus;
  final ValueChanged<Campus> chooseCampus;
  final VoidCallback openCode;
  final VoidCallback openSettings, openExams;
  final String? personName;
  final DateTime now;
  final int? week;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = S.of(context);
    final locale = Localizations.localeOf(context).toString();
    final date = DateFormat.MMMEd(locale).format(now);
    final hour = now.hour;
    final greeting = hour >= 5 && hour < 11
        ? strings.board_good_morning
        : hour >= 11 && hour < 13
        ? strings.board_good_noon
        : hour >= 13 && hour < 18
        ? strings.board_good_afternoon
        : strings.board_good_evening;
    final name = personName?.trim();
    final salutation = name == null || name.isEmpty || name == '?'
        ? greeting
        : strings.board_greet_person(greeting, name);
    final reveal = (1 - progress * 1.45).clamp(0.0, 1.0);
    final textOffset = 16 * reveal;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: LayoutBuilder(
          builder: (context, box) {
            final roomy =
                box.maxWidth >= 340 &&
                MediaQuery.textScalerOf(context).scale(15) < 22;
            return ClipRect(
              child: Stack(
                children: [
                  if (roomy && reveal > 0)
                    Positioned(
                      right: 18,
                      bottom: 2,
                      width: box.maxWidth < 385 ? 116 : 146,
                      height: 67,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: reveal,
                          child: CustomPaint(
                            painter: _CampusSilhouette(
                              colors.primary,
                              theme.scaffoldBackgroundColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (reveal > 0)
                    Positioned(
                      left: 20,
                      top: lerpDouble(57, 35, progress)! + textOffset,
                      right: roomy ? (box.maxWidth < 385 ? 132 : 160) : 15,
                      child: IgnorePointer(
                        ignoring: reveal < .3,
                        child: ExcludeSemantics(
                          excluding: reveal < .3,
                          child: Opacity(
                            opacity: reveal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  [
                                    date,
                                    if (week != null) strings.week(week!),
                                  ].join('  ·  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Flexible(
                                      flex: 5,
                                      child: Builder(
                                        builder: (anchor) => Semantics(
                                          button: true,
                                          label: strings.default_campus,
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            onTap: () async {
                                              final result =
                                                  await showHarmonyMenu<Campus>(
                                                    anchor,
                                                    [
                                                      for (final value
                                                          in Constant
                                                              .CAMPUS_VALUES)
                                                        HarmonyMenuItem(
                                                          value,
                                                          value.displayTitle(
                                                            context,
                                                          ),
                                                          checked:
                                                              value == campus,
                                                        ),
                                                    ],
                                                  );
                                              if (context.mounted &&
                                                  result != null &&
                                                  result != campus)
                                                chooseCampus(result);
                                            },
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                minHeight: 40,
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  HarmonyGlyph(
                                                    HarmonySymbols.location,
                                                    size: 15,
                                                    color: colors.primary,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Flexible(
                                                    child: Text(
                                                      campus.displayTitle(
                                                        context,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme
                                                          .labelLarge
                                                          ?.copyWith(
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 3),
                                                  HarmonyGlyph(
                                                    HarmonySymbols.down,
                                                    size: 12,
                                                    color:
                                                        colors.onSurfaceVariant,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Flexible(
                                      flex: 5,
                                      child: TextButton(
                                        style: TextButton.styleFrom(
                                          foregroundColor:
                                              HarmonyDesign.linkBlue(
                                                theme.brightness,
                                              ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 2,
                                          ),
                                          minimumSize: const Size(0, 40),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: openExams,
                                        child: Text(
                                          strings.board_exams,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                                color: HarmonyDesign.linkBlue(
                                                  theme.brightness,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 20,
                    right: 12,
                    top: 0,
                    height: 56,
                    child: Row(
                      children: [
                        Expanded(
                          child: Transform.translate(
                            offset: Offset(0, textOffset),
                            child: Semantics(
                              header: true,
                              child: Text(
                                progress < .65 ? salutation : strings.board_title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontSize: lerpDouble(27, 23, progress),
                                  height: 1.15,
                                  letterSpacing: 0,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                        HarmonyRoundButton(
                          symbol: HarmonySymbols.qr,
                          tooltip: strings.board_open_code,
                          emphasized: true,
                          onPressed: openCode,
                        ),
                        const SizedBox(width: 2),
                        HarmonyRoundButton(
                          symbol: HarmonySymbols.settings,
                          tooltip: strings.settings,
                          onPressed: openSettings,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Original two-tone vignette of Fudan's Guanghua twin towers, used as a school-wide motif.
class _CampusSilhouette extends CustomPainter {
  const _CampusSilhouette(this.accent, this.paper);
  final Color accent, paper;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 160, size.height / 76);
    final paint = Paint();
    Color tint(double t) => Color.lerp(paper, accent, t)!;
    void rect(double x, double y, double w, double h, double tone) {
      canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint..color = tint(tone));
    }

    void face(List<Offset> corners, double tone) {
      final path = Path()..addPolygon(corners, true);
      canvas.drawPath(path, paint..color = tint(tone));
    }

    canvas.drawOval(
      const Rect.fromLTWH(99, 10, 40, 40),
      paint..color = tint(.075),
    );
    // Stepped crowns, the central podium, and the long horizontal wings.
    void tower(double x, double y, double w, double h) {
      rect(x, y, w, h, .24);
      face([
        Offset(x + w, y),
        Offset(x + w + 7, y + 3),
        Offset(x + w + 7, y + h),
        Offset(x + w, y + h),
      ], .37);
      rect(x + 3, y - 4, w - 5, 5, .30);
      rect(x + 6, y - 7, w - 11, 4, .24);
      for (double line = y + 5; line < y + h - 2; line += 4.5) {
        rect(x + 2, line, w - 4, .8, .10);
      }
      for (double line = x + 5; line < x + w; line += 7) {
        rect(line, y + 2, 1, h - 2, .14);
      }
    }

    tower(52, 16, 24, 42);
    tower(93, 16, 24, 43);
    rect(41, 48, 89, 13, .20);
    rect(40, 47, 91, 2, .32);
    rect(48, 52, 74, 1.5, .11);
    rect(17, 55, 27, 8, .15);
    rect(126, 54, 22, 9, .15);
    rect(71, 54, 29, 9, .31);
    for (double x = 75; x < 98; x += 5) rect(x, 55, 2, 8, .12);
    void tree(double x, double y, double radius, double tone) {
      rect(x - .8, y + 1, 1.6, radius + 6, tone);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: radius * 1.5,
          height: radius * 2,
        ),
        paint..color = tint(tone),
      );
    }

    tree(15, 56, 6, .21);
    tree(28, 57, 4, .14);
    tree(133, 57, 5, .20);
    tree(146, 53, 8, .26);
    rect(7, 65, 146, 1.3, .22);
    rect(28, 68, 104, 1, .09);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CampusSilhouette old) =>
      old.accent != accent || old.paper != paper;
}

/// All cards stay siblings when their order or column changes. An in-flight
/// drag and the feature's state therefore survive a change in row membership.
class CampusBoardGrid extends MultiChildRenderObjectWidget {
  const CampusBoardGrid({
    super.key,
    required this.paired,
    required super.children,
  });
  final bool paired;
  @override
  CampusBoardRenderBox createRenderObject(BuildContext context) {
    final grid = CampusBoardRenderBox(paired);
    updateRenderObject(context, grid);
    return grid;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant CampusBoardRenderBox renderObject,
  ) {
    renderObject.configureMotion(
      visible:
          TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true),
      animate: !MediaQuery.disableAnimationsOf(context),
    );
    if (renderObject.paired != paired) {
      renderObject.paired = paired;
      renderObject.markNeedsLayout();
    }
  }
}

class CampusGridCell extends ParentDataWidget<_BoardPosition> {
  const CampusGridCell({
    super.key,
    this.id,
    required this.wide,
    required super.child,
  });
  final String? id;
  final bool wide;
  @override
  void applyParentData(RenderObject renderObject) {
    final position = renderObject.parentData! as _BoardPosition;
    position.id =
        id ??
        (key is ValueKey<String> ? (key as ValueKey<String>).value : null);
    if (position.wide != wide) {
      position.wide = wide;
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => CampusBoardGrid;
}

class _BoardPosition extends ContainerBoxParentData<RenderBox> {
  String? id;
  bool wide = false;
  double naturalHeight = 0;
  double slotHeight = 0;
  Offset? visual;
  Offset start = Offset.zero;
}

class CampusBoardRenderBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BoardPosition>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BoardPosition> {
  CampusBoardRenderBox(this.paired);
  bool paired;
  static const _gap = 10.0;
  static const _duration = Duration(milliseconds: 210);
  late final Ticker _motion = Ticker(
    _tick,
    debugLabel: 'Campus card placement',
  );
  RenderBox? _lifted, _landing;
  Offset _down = Offset.zero, _pointer = Offset.zero, _anchor = Offset.zero;
  Color _accent = Colors.blue;
  bool _moved = false, _animate = true, _startLanding = false;
  double _landingShadow = 0, _liftHeight = 0;
  List<Offset> _slots = const [];
  int _preview = 0;

  @visibleForTesting
  bool get isDraggingCard => _lifted != null;
  _BoardPosition _position(RenderBox child) =>
      child.parentData! as _BoardPosition;
  bool _half(RenderBox child) => paired && !_position(child).wide;
  Offset _visual(RenderBox child) => child == _lifted
      ? globalToLocal(_pointer) - _anchor
      : _position(child).visual ?? _position(child).offset;

  void configureMotion({required bool visible, required bool animate}) {
    _animate = animate;
    if (!visible && (_lifted != null || _landing != null)) {
      _clearMotion();
    } else if (!animate && _motion.isActive) {
      _finishMotion();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BoardPosition)
      child.parentData = _BoardPosition();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final original = getChildrenAsList();
    final held = _lifted;
    final order = [...original];
    if (held != null) {
      order.remove(held);
      _preview = _preview.clamp(0, order.length);
      order.insert(_preview, held);
    }

    // Measure each card at its natural height before equalising a pair.
    for (final child in order) {
      final w = _half(child) ? (width - _gap) / 2 : width;
      child.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
      _position(child).naturalHeight = child.size.height;
    }
    var y = 0.0, changed = false;
    final moving = _animate && (held != null || _landing != null);
    for (var i = 0; i < order.length;) {
      final first = order[i++];
      final second = _half(first) && i < order.length && _half(order[i])
          ? order[i++]
          : null;
      final h = math.max(
        _position(first).naturalHeight,
        second == null ? 0.0 : _position(second).naturalHeight,
      );
      void place(RenderBox child, double x) {
        final p = _position(child);
        final slot = Offset(x, y);
        changed |= p.offset != slot;
        if (!moving || p.visual == null) p.visual = slot;
        p.offset = slot;
        p.slotHeight = h;
        final height = child == held ? _liftHeight : h;
        if (child.size.height != height) {
          child.layout(
            BoxConstraints.tight(Size(child.size.width, height)),
            parentUsesSize: true,
          );
        }
      }

      place(first, 0);
      if (second != null) place(second, first.size.width + _gap);
      y += h + (i < order.length ? _gap : 0);
    }
    size = constraints.constrain(Size(width, y));
    if (held != null) _slots = _insertionSlots(original, held);
    if (moving && (changed || _startLanding)) {
      _startLanding = false;
      for (final child in order) {
        _position(child).start = _position(child).visual!;
      }
      _motion.stop();
      _motion.start();
    }
  }

  // Enumerate the lifted card's possible origins from the fixed sibling order.
  // Hit targets stay put while the neighbours are moving out of the way.
  List<Offset> _insertionSlots(List<RenderBox> order, RenderBox held) {
    final slots = <Offset>[];
    final narrow = _half(held);
    final right = (constraints.maxWidth + _gap) / 2;
    double y = 0;
    double? openHeight;
    void addSlot() {
      final h = openHeight;
      slots.add(
        h == null
            ? Offset(0, y)
            : narrow
            ? Offset(right, y)
            : Offset(0, y + h + _gap),
      );
    }

    for (final other in order) {
      if (other == held) continue;
      addSlot();
      final h = _position(other).naturalHeight;
      if (_half(other) && openHeight == null) {
        openHeight = h;
      } else {
        if (_half(other)) {
          y += math.max(openHeight!, h) + _gap;
        } else {
          y += (openHeight == null ? 0 : openHeight! + _gap) + h + _gap;
        }
        openHeight = null;
      }
    }
    addSlot();
    return slots;
  }

  int _nearestSlot(Offset origin) {
    final old = _slots[_preview];
    double dy(Offset p) => (origin.dy - p.dy).abs();
    double dx(Offset p) => (origin.dx - p.dx).abs();
    var row = old;
    for (final slot in _slots) {
      if (dy(slot) < dy(row)) row = slot;
    }
    if (dy(old) <= dy(row) + 6) row = old;
    var best = _slots.indexWhere((slot) => slot.dy == row.dy);
    for (var i = best + 1; i < _slots.length; i++) {
      final p = _slots[i];
      if (p.dy == row.dy && dx(p) <= dx(_slots[best])) best = i;
    }
    if (old.dy == row.dy && dx(old) <= dx(_slots[best]) + 8) return _preview;
    return best;
  }

  bool lift(String id, Offset global, Color accent) {
    if (_lifted != null) return false;
    final order = getChildrenAsList();
    final index = order.indexWhere((c) => _position(c).id == id);
    if (index < 0) return false;
    final child = order[index];
    _anchor = globalToLocal(global) - _visual(child);
    _landing = null;
    _startLanding = false;
    _lifted = child;
    _liftHeight = child.size.height;
    _down = _pointer = global;
    _preview = index;
    _slots = _insertionSlots(order, child);
    _accent = accent;
    _moved = false;
    markNeedsPaint();
    return true;
  }

  bool track(Offset global) {
    final held = _lifted;
    if (held == null) return false;
    _pointer = global;
    if (!_moved && (global - _down).distance >= 5) _moved = true;
    if (_moved && _slots.isNotEmpty) {
      final next = _nearestSlot(_visual(held));
      if (next != _preview) {
        _preview = next;
        markNeedsLayout();
      }
    }
    markNeedsPaint();
    return _moved;
  }

  (String, bool)? release({required bool commit}) {
    final held = _lifted;
    if (held == null) return null;
    if (!commit || !_moved) {
      _clearMotion();
      return null;
    }
    final order = getChildrenAsList();
    final from = order.indexOf(held);
    final to = _preview.clamp(0, order.length - 1);
    final target = _position(order[to]).id;
    final origin = _visual(held);
    // Freeze the preview before the next frame retargets the drop animation.
    _motion.stop();
    _lifted = null;
    _slots = const [];
    if (_animate) {
      _landing = held;
      _landingShadow = 1;
      _position(held).visual = origin;
      _startLanding = true;
    }
    markNeedsLayout();
    markNeedsPaint();
    return from == to || target == null ? null : (target, to > from);
  }

  void _tick(Duration elapsed) {
    final t = (elapsed.inMicroseconds / _duration.inMicroseconds).clamp(
      0.0,
      1.0,
    );
    final eased = Curves.easeOutCubic.transform(t);
    _landingShadow = 1 - eased;
    for (
      var child = firstChild;
      child != null;
      child = _position(child).nextSibling
    ) {
      final p = _position(child);
      p.visual = Offset.lerp(p.start, p.offset, eased);
    }
    if (t >= 1) _finishMotion();
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  void _finishMotion() {
    _motion.stop();
    _landing = null;
    _startLanding = false;
    for (
      var child = firstChild;
      child != null;
      child = _position(child).nextSibling
    ) {
      final p = _position(child);
      p.visual = p.offset;
    }
    markNeedsPaint();
  }

  void _clearMotion() {
    _lifted = null;
    _slots = const [];
    _finishMotion();
    markNeedsLayout();
  }

  @override
  void remove(RenderBox child) {
    if (child == _lifted || child == _landing) _clearMotion();
    super.remove(child);
  }

  @override
  void detach() {
    if (_lifted != null || _landing != null || _motion.isActive) _clearMotion();
    super.detach();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final pos = _visual(child);
    transform.translateByDouble(pos.dx, pos.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final front = _lifted ?? _landing;
    if (front == null && !_motion.isActive)
      return defaultHitTestChildren(result, position: position);
    bool hit(RenderBox child) => result.addWithPaintOffset(
      offset: _visual(child),
      position: position,
      hitTest: (result, local) => child.hitTest(result, position: local),
    );
    if (front != null && hit(front)) return true;
    for (
      var child = lastChild;
      child != null;
      child = _position(child).previousSibling
    ) {
      if (child != front && hit(child)) return true;
    }
    return false;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final front = _lifted ?? _landing;
    if (front == null && !_motion.isActive) {
      defaultPaint(context, offset);
      return;
    }
    const radius = Radius.circular(20);
    if (_lifted != null) {
      final p = _position(_lifted!);
      final rect =
          (offset + p.offset) & Size(_lifted!.size.width, p.slotHeight);
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(rect, radius),
        Paint()..color = _accent.withValues(alpha: .075),
      );
    }
    for (
      var child = firstChild;
      child != null;
      child = _position(child).nextSibling
    ) {
      if (child != front) context.paintChild(child, offset + _visual(child));
    }
    if (front != null) {
      final pos = offset + _visual(front);
      final shadow = _lifted != null ? 1.0 : _landingShadow;
      if (shadow > 0) {
        final path = Path()
          ..addRRect(RRect.fromRectAndRadius(pos & front.size, radius));
        context.canvas.drawShadow(
          path,
          Colors.black.withValues(alpha: .32 * shadow),
          8,
          false,
        );
      }
      context.paintChild(front, pos);
    }
  }
}
