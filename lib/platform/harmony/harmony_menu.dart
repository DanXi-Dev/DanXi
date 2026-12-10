import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HarmonyMenuItem<T> {
  const HarmonyMenuItem(
    this.value,
    this.label, {
    this.checked = false,
    this.enabled = true,
    this.onTap,
  });
  final T value;
  final String label;
  final bool checked;
  final bool enabled;
  final VoidCallback? onTap;
}

Future<T?> showHarmonyMenu<T>(
  BuildContext context,
  List<HarmonyMenuItem<T>> entries, {
  String? anchor,
}) async {
  if (entries.isEmpty) return null;
  final box = context.findRenderObject() as RenderBox;
  final origin = box.localToGlobal(Offset.zero);
  final scale = View.of(context).devicePixelRatio;
  final rect = origin & box.size;
  final payload = jsonEncode({
    'anchor': anchor,
    'dark': Theme.of(context).brightness == Brightness.dark,
    'accent': Theme.of(context).colorScheme.primary.toARGB32(),
    'x': rect.left * scale,
    'y': rect.top * scale,
    'width': rect.width * scale,
    'height': rect.height * scale,
    'choices': [
      for (final item in entries)
        {'label': item.label, 'enabled': item.enabled, 'checked': item.checked},
    ],
  });
  int? index;
  try {
    index = await const MethodChannel(
      'com.fduhole.danxi/windowChrome',
    ).invokeMethod<int>('menu', payload);
  } on MissingPluginException {
    if (context.mounted) index = await _localMenu(context, rect, entries);
  } on PlatformException {
    if (context.mounted) index = await _localMenu(context, rect, entries);
  }
  if (index == null || index < 0 || index >= entries.length || !context.mounted) return null;
  final item = entries[index];
  if (!item.enabled) return null;
  item.onTap?.call();
  return item.value;
}

Future<int?> _localMenu<T>(BuildContext context, Rect rect, List<HarmonyMenuItem<T>> entries) {
  final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
  final local = overlay.globalToLocal(rect.bottomRight);
  final start = Offset((local.dx - 224).clamp(0, overlay.size.width).toDouble(), local.dy);
  final theme = Theme.of(context);
  return showMenu<int>(
    context: context,
    elevation: 4,
    color: theme.cardColor,
    surfaceTintColor: Colors.transparent,
    menuPadding: const EdgeInsets.symmetric(vertical: 4),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    position: RelativeRect.fromRect(start & const Size(224, 0), Offset.zero & overlay.size),
    constraints: const BoxConstraints.tightFor(width: 224),
    items: [
      for (final (i, item) in entries.indexed)
        PopupMenuItem<int>(
          value: i,
          enabled: item.enabled,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(child: Text(item.label)),
              if (item.checked)
                Icon(Icons.check_rounded, size: 20, color: theme.colorScheme.primary),
            ],
          ),
        ),
    ],
  );
}
