import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'dart:convert';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';

/// A single group owns its surface. Dividers line up with the text of its rows.
class HarmonyGroup extends StatelessWidget {
  const HarmonyGroup({
    super.key,
    required this.children,
    this.indent = 16,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
  });
  final List<Widget> children;
  final double indent;
  final EdgeInsetsGeometry margin;
  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Material(
      color: Theme.of(context).cardColor,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: indent, endIndent: 16),
            children[i],
          ],
        ],
      ),
    ),
  );
}

class HarmonyFilters<T> extends StatelessWidget {
  const HarmonyFilters({
    super.key,
    required this.values,
    required this.label,
    required this.selected,
    required this.choose,
    this.wrap = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
  });
  final List<T> values;
  final String Function(T) label;
  final bool Function(T) selected;
  final ValueChanged<T>? choose;
  final bool wrap;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final choices = [
      for (final value in values)
        Semantics(
          selected: selected(value),
          button: true,
          enabled: choose != null,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Material(
              color: selected(value) ? colors.primary : theme.cardColor,
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: choose == null ? null : () => choose!(value),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Text(
                    label(value),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: selected(value)
                          ? colors.onPrimary
                          : colors.onSurface,
                      fontWeight: selected(value)
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    if (wrap)
      return Padding(
        padding: padding,
        child: Wrap(runSpacing: 6, children: choices),
      );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(children: choices),
    );
  }
}

class HarmonyLabel extends StatelessWidget {
  const HarmonyLabel(
    this.text, {
    super.key,
    this.tint,
    this.onTap,
    this.emphasized = false,
  });
  final String text;
  final Color? tint;
  final VoidCallback? onTap;
  final bool emphasized;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final base = tint ?? colors.onSurfaceVariant;
    final foreground = Color.lerp(
      base,
      colors.onSurface,
      theme.brightness == Brightness.dark ? .43 : .48,
    )!;
    return Material(
      color: base.withValues(alpha: emphasized ? .14 : .08),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: foreground,
              fontSize: 12,
              height: 1.2,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class HarmonyToolbar extends StatelessWidget implements PreferredSizeWidget {
  const HarmonyToolbar({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.primaryTitle = false,
    this.bottom,
    this.withSafeArea = true,
    this.transparent = false,
    this.decorateControls = true,
  });
  final Widget? title, leading;
  final List<Widget> actions;
  final bool primaryTitle, withSafeArea, transparent, decorateControls;
  final PreferredSizeWidget? bottom;
  @override
  Size get preferredSize =>
      Size.fromHeight(56 + (bottom?.preferredSize.height ?? 0));
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget control(Widget child) => !decorateControls
        ? child
        : Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 40,
                maxHeight: 48,
              ),
              child: Material(
                color: theme.cardColor.withValues(alpha: .86),
                borderRadius: BorderRadius.circular(23),
                clipBehavior: Clip.antiAlias,
                child: IconTheme(
                  data: IconThemeData(
                    size: 22,
                    color: theme.colorScheme.onSurface,
                  ),
                  child: child,
                ),
              ),
            ),
          );
    final row = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 16, 0),
            child: Row(
              children: [
                if (leading != null) ...[
                  control(leading!),
                  const SizedBox(width: 8),
                ] else
                  const SizedBox(width: 4),
                Expanded(
                  child: DefaultTextStyle(
                    style: theme.textTheme.titleLarge!.copyWith(
                      fontSize: primaryTitle ? 27 : 20,
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: title ?? const SizedBox(),
                  ),
                ),
                for (final action in actions) control(action),
              ],
            ),
          ),
        ),
        ?bottom,
      ],
    );
    return ColoredBox(
      color: transparent ? Colors.transparent : theme.scaffoldBackgroundColor,
      child: withSafeArea ? SafeArea(bottom: false, child: row) : row,
    );
  }
}

/// Surface used for the system gesture strip and its floating controls.
class HarmonyGlass extends StatelessWidget {
  const HarmonyGlass({
    super.key,
    required this.child,
    this.radius = 28,
    this.opacity = .85,
    this.blurBackground = true,
  });
  final Widget child;
  final double radius, opacity;
  final bool blurBackground;
  static final _blur = ImageFilter.blur(sigmaX: 20, sigmaY: 20);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: theme.cardColor.withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: .09),
          width: .7,
        ),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: blurBackground
          ? BackdropFilter(filter: _blur, child: surface)
          : surface,
    );
  }
}

/// Mutually exclusive views of the same data, for example day and week.
class HarmonySegment<T> extends StatelessWidget {
  const HarmonySegment({
    super.key,
    required this.values,
    required this.value,
    required this.label,
    required this.select,
  });
  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> select;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.onSurface.withValues(alpha: .065),
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final item in values)
              Expanded(
                child: Semantics(
                  selected: value == item,
                  button: true,
                  child: Material(
                    color: value == item ? theme.cardColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => select(item),
                      child: Container(
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minHeight: 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          label(item),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: value == item
                                ? colors.primary
                                : colors.onSurfaceVariant,
                            fontWeight: value == item
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Anchors choices to the field. Used for filters, campuses and course sections.
class HarmonyChoice<T> extends StatelessWidget {
  const HarmonyChoice({
    super.key,
    required this.title,
    required this.values,
    required this.value,
    required this.label,
    required this.select,
    this.hint,
  });
  final String title;
  final List<T> values;
  final T? value;
  final String Function(T) label;
  final ValueChanged<T> select;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = value;
    final display = current == null ? hint ?? title : label(current);
    return Semantics(
      button: true,
      label: title == display ? null : title,
      enabled: values.isNotEmpty,
      child: Material(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: values.isEmpty
              ? null
              : () async {
                  final choice = await showHarmonyMenu<T>(context, [
                    for (final option in values)
                      HarmonyMenuItem(
                        option,
                        label(option),
                        checked: current == option,
                      ),
                  ]);
                  if (choice != null && context.mounted) select(choice);
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        display,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more_rounded, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HarmonyCampusChoice extends StatelessWidget {
  const HarmonyCampusChoice({
    super.key,
    required this.home,
    required this.selected,
    required this.select,
  });
  final Campus home, selected;
  final ValueChanged<Campus> select;

  @override
  Widget build(BuildContext context) => HarmonyChoice<Campus>(
    title: home == selected
        ? S.of(context).default_campus
        : S.of(context).board_switch_campus,
    values: Constant.CAMPUS_VALUES,
    value: selected,
    label: (campus) => campus.displayTitle(context),
    select: select,
  );
}

class HarmonySectionLabel extends StatelessWidget {
  const HarmonySectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 2),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class HarmonyWritingField extends StatelessWidget {
  const HarmonyWritingField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.fullscreen = false,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool fullscreen, autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        keyboardType: TextInputType.multiline,
        textAlignVertical: TextAlignVertical.top,
        expands: fullscreen,
        minLines: fullscreen ? null : 5,
        maxLines: null,
        style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
        decoration: InputDecoration(
          hintText: hint,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}

class HarmonyComposeArea extends StatefulWidget {
  const HarmonyComposeArea({
    super.key,
    required this.editLabel,
    required this.previewLabel,
    required this.field,
    required this.preview,
    required this.tools,
  });
  final String editLabel, previewLabel;
  final Widget field, preview, tools;

  @override
  State<HarmonyComposeArea> createState() => _HarmonyComposeAreaState();
}

class _HarmonyComposeAreaState extends State<HarmonyComposeArea> {
  bool previewing = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(
          width: 184,
          child: HarmonySegment<bool>(
            values: const [false, true],
            value: previewing,
            label: (preview) =>
                preview ? widget.previewLabel : widget.editLabel,
            select: (value) {
              if (value) FocusScope.of(context).unfocus();
              setState(() => previewing = value);
            },
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (previewing)
        Material(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            alignment: AlignmentDirectional.topStart,
            constraints: const BoxConstraints(minHeight: 160),
            padding: const EdgeInsets.all(16),
            child: widget.preview,
          ),
        )
      else ...[
        widget.field,
        widget.tools,
      ],
    ],
  );
}

class HarmonyPublishBar extends StatelessWidget {
  const HarmonyPublishBar({
    super.key,
    required this.label,
    required this.onPublish,
    required this.child,
  });
  final String label;
  final VoidCallback? onPublish;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: child),
      SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton.icon(
            onPressed: onPublish,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
              minimumSize: const Size(100, 44),
              shape: const StadiumBorder(),
            ),
          ),
        ),
      ),
    ],
  );
}

class HarmonyReadingRow extends StatelessWidget {
  const HarmonyReadingRow({
    super.key,
    required this.title,
    this.titleContent,
    this.titleMaxLines,
    this.subtitle,
    this.detail,
    this.trailing,
    this.onTap,
  });
  final String title;
  final Widget? titleContent;
  final int? titleMaxLines;
  final String? subtitle, detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.4,
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (detail?.isNotEmpty == true)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(detail!, style: secondary),
                            ),
                          titleContent ??
                              Text(
                                title,
                                maxLines: titleMaxLines,
                                overflow: titleMaxLines == null
                                    ? null
                                    : TextOverflow.ellipsis,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          if (subtitle?.isNotEmpty == true)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(subtitle!, style: secondary),
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null || onTap != null)
                      const SizedBox(width: 12),
                    if (trailing != null)
                      trailing!
                    else if (onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
              const Divider(),
            ],
          ),
        ),
      ),
    );
  }
}

class PlatformSettingSwitch extends StatelessWidget {
  const PlatformSettingSwitch({
    super.key,
    required this.title,
    this.subtitle,
    this.secondary,
    required this.value,
    required this.onChanged,
  });
  final Widget title;
  final Widget? subtitle, secondary;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (!PlatformX.isHarmonyOS)
      return SwitchListTile.adaptive(
        title: title,
        subtitle: subtitle,
        secondary: secondary,
        value: value,
        onChanged: onChanged,
      );
    final theme = Theme.of(context);
    final active = onChanged != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final track = value
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface.withValues(alpha: .27);
    return MergeSemantics(
      child: Semantics(
        toggled: value,
        enabled: active,
        child: ListTile(
          enabled: active,
          title: title,
          subtitle: subtitle,
          minTileHeight: 48,
          onTap: active ? () => onChanged!(!value) : null,
          trailing: ExcludeSemantics(
            child: Opacity(
              opacity: active ? 1 : .45,
              child: SizedBox(
                width: 40,
                height: 24,
                child: HarmonyView(
                  type: 'switch',
                  configuration: jsonEncode({
                    'accent': theme.colorScheme.primary.toARGB32(),
                    'on': value,
                    'enabled': active,
                    'dark': theme.brightness == Brightness.dark,
                  }),
                  onAction: (_, _) => onChanged?.call(!value),
                  fallback: AnimatedContainer(
                    duration: duration,
                    width: 40,
                    height: 24,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: track,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: AnimatedAlign(
                      duration: duration,
                      curve: Curves.easeOut,
                      alignment: value
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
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
