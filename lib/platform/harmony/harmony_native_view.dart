import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Paints controls in Flutter so they share their panel's clip and animation.
class HarmonyInlineControls extends InheritedWidget {
  const HarmonyInlineControls({super.key, required super.child});

  @override
  bool updateShouldNotify(HarmonyInlineControls oldWidget) => false;
}

/// Places an ArkUI control in the window above a slot owned by a Flutter route.
/// Hit testing also accounts for retained tabs, nested navigators and modal barriers.
class HarmonyView extends StatefulWidget {
  const HarmonyView({
    super.key,
    required this.type,
    required this.configuration,
    required this.onAction,
    required this.fallback,
  });

  final String type;
  final String configuration;
  final void Function(int action, String anchor) onAction;
  final Widget fallback;

  @override
  State<HarmonyView> createState() => _HarmonyViewState();
}

class _HarmonyViewState extends State<HarmonyView> {
  static const _channel = MethodChannel('com.fduhole.danxi/windowChrome');
  static final _slots = <int, _HarmonyViewState>{};
  static int _nextId = 0;
  static Map<int, (Rect, String)> _last = {};
  static final Future<bool> _available = _initialize();
  final _probe = GlobalKey();
  late final int _id = _nextId++;
  bool _current = false;
  bool _live = false;
  int _stamp = 0;
  (String, Size)? _appearance;
  late Map<String, dynamic> _options;

  void _setLive(bool value) {
    if (_live == value) return;
    _live = value;
    // This method runs after the Flutter scene has been laid out.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  static Future<bool> _initialize() async {
    try {
      if (await _channel.invokeMethod<bool>('available') != true) return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'action') return;
      final args = call.arguments as List;
      final slot = _slots[args[0]];
      if (slot == null || !slot._live) return;
      final index = args[1] as int;
      slot.widget.onAction(index, 'danxi-action-${slot._id}-$index');
    });
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _syncWindow());
    return true;
  }

  static void _syncWindow() {
    final visible = <int, (Rect, String)>{};
    for (final slot in _slots.values) {
      if (!slot._current) continue;
      final probe = slot._probe.currentContext?.findRenderObject();
      if (probe is! RenderBox ||
          !probe.attached ||
          !probe.hasSize ||
          probe.size.isEmpty)
        continue;
      final view = View.of(slot.context);
      final rect = MatrixUtils.transformRect(
        probe.getTransformTo(null),
        Offset.zero & probe.size,
      );
      if (!rect.isFinite || rect.isEmpty) continue;
      final hit = HitTestResult();
      RendererBinding.instance.hitTestInView(hit, rect.center, view.viewId);
      if (!hit.path.any((entry) => identical(entry.target, probe))) continue;
      if (slot.widget.type == 'switch' || slot.widget.type == 'loading') {
        bool inside(Offset point) {
          final hits = HitTestResult();
          RendererBinding.instance.hitTestInView(hits, point, view.viewId);
          return hits.path.any((entry) => identical(entry.target, probe));
        }

        if (!inside(rect.topCenter + const Offset(0, 1)) ||
            !inside(rect.bottomCenter - const Offset(0, 1)))
          continue;
      }
      final scale = view.devicePixelRatio;
      final screen = Rect.fromLTRB(
        rect.left * scale,
        rect.top * scale,
        rect.right * scale,
        rect.bottom * scale,
      );
      final appearance = (slot.widget.configuration, screen.size);
      if (appearance != slot._appearance) {
        if (appearance.$1 != slot._appearance?.$1) {
          slot._options = jsonDecode(appearance.$1) as Map<String, dynamic>;
        }
        slot._appearance = appearance;
        slot._stamp++;
      }
      visible[slot._id] = (screen, slot.widget.configuration);
    }
    for (final slot in _slots.values) {
      slot._setLive(visible.containsKey(slot._id));
    }
    if (mapEquals(visible, _last)) return;
    _last = visible;
    final entries = [
      for (final MapEntry(key: id, value: (rect, _)) in visible.entries)
        {
          ..._slots[id]!._options,
          'id': id,
          'stamp': _slots[id]!._stamp,
          'type': _slots[id]!.widget.type,
          'x': rect.left,
          'y': rect.top,
          'width': rect.width,
          'height': rect.height,
        },
    ];
    unawaited(_channel.invokeMethod<void>('layout', jsonEncode(entries)));
  }

  @override
  void dispose() {
    _slots.remove(_id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<HarmonyInlineControls>() !=
        null) {
      _current = false;
      _slots.remove(_id);
      return widget.fallback;
    }
    final current = ModalRoute.isCurrentOf(context) ?? true;
    return FutureBuilder<bool>(
      future: _available,
      builder: (context, snapshot) {
        _current = current && snapshot.data == true && TickerMode.of(context);
        if (snapshot.data != true) return widget.fallback;
        _slots[_id] = this;
        return Listener(
          key: _probe,
          behavior: HitTestBehavior.opaque,
          child: (_current && _live)
              ? const SizedBox.expand()
              : IgnorePointer(child: widget.fallback),
        );
      },
    );
  }
}
