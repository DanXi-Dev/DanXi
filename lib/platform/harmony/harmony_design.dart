import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';

import 'package:dan_xi/generated/l10n.dart';
import 'package:flutter/material.dart';

abstract final class HarmonyDesign {
  static const actionBlue = Color(0xFF0A59F7);
  static Color linkBlue(Brightness brightness) =>
      brightness == Brightness.dark ? const Color(0xFF78AAFF) : actionBlue;

  static const double cardRadius = 20;
  static const gutter = 16.0;
  static const panelInsets = EdgeInsets.symmetric(horizontal: gutter, vertical: 6);

  static ThemeData apply(ThemeData base, {Color? brand}) {
    final dark = base.brightness == Brightness.dark;
    final defaultScheme = ColorScheme.fromSeed(seedColor: Colors.blue, brightness: base.brightness);
    final systemAccent = base.colorScheme.primary == defaultScheme.primary;
    final requested = brand ?? (systemAccent ? linkBlue(base.brightness) : base.colorScheme.primary);
    final luminance = requested.computeLuminance();
    final accent = (dark ? luminance < .18 : luminance > .40) ? base.colorScheme.primary : requested;
    final background = dark ? const Color(0xFF101113) : const Color(0xFFF2F3F5);
    final card = dark ? const Color(0xFF202124) : const Color(0xFFFFFFFF);
    final colors = base.colorScheme.copyWith(
      primary: accent,
      onPrimary: accent.computeLuminance() > .18 ? const Color(0xFF101113) : Colors.white,
      surface: background,
      onSurface: dark ? const Color(0xFFF2F3F5) : const Color(0xFF181A1D),
      onSurfaceVariant: dark ? const Color(0xFFB5B8BD) : const Color(0xFF565B64),
      surfaceContainerLow: card,
      surfaceContainer: dark ? const Color(0xFF2A2C30) : const Color(0xFFE8EAED),
      surfaceContainerHigh: dark ? const Color(0xFF2D323E) : const Color(0xFFE0E3E7),
      outlineVariant: dark ? const Color(0xFF3B4150) : const Color(0xFFDCE3EF),
    );
    final text = base.textTheme.apply(
      fontFamily: 'HarmonyOS Sans',
      fontFamilyFallback: const ['HarmonyOS Sans SC', 'sans-serif'],
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(cardRadius));
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide.none,
    );
    return base.copyWith(
      platform: TargetPlatform.android,
      colorScheme: colors,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      cardColor: card,
      dividerColor: colors.outlineVariant,
      textTheme: text,
      splashFactory: NoSplash.splashFactory,
      dividerTheme: DividerThemeData(
        color: colors.onSurface.withValues(alpha: 0.10),
        thickness: 0.6,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        iconColor: colors.onSurfaceVariant,
        titleTextStyle: text.bodyLarge?.copyWith(fontSize: 16, color: colors.onSurface),
        subtitleTextStyle: text.bodyMedium?.copyWith(fontSize: 14, color: colors.onSurfaceVariant),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        elevation: 5,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: background,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(
          fontSize: 23,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: colors.onSurface.withValues(alpha: .08),
          elevation: 0,
          minimumSize: const Size(64, 44),
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primary,
          minimumSize: const Size(64, 44),
          side: BorderSide(color: colors.onSurface.withValues(alpha: .16)),
          shape: const StadiumBorder(),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(24, 6, 24, 14),
        backgroundColor: colors.onSurface.withValues(alpha: .94),
        contentTextStyle: text.bodyMedium?.copyWith(color: background),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide.none,
        shape: const StadiumBorder(),
        backgroundColor: card,
        selectedColor: colors.primary.withValues(alpha: .12),
      ),
      checkboxTheme: base.checkboxTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      cardTheme: base.cardTheme.copyWith(
        margin: panelInsets,
        color: card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: shape,
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: colors.onSurface.withValues(alpha: .048),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
      ),
    );
  }
}

class HarmonyLoginHeader extends StatelessWidget {
  const HarmonyLoginHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = S.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: colors.outlineVariant),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(colors.primary.withValues(alpha: 0.14), colors.surfaceContainerLow),
            colors.surfaceContainerLow,
            colors.surfaceContainer,
          ],
          stops: const [0, 0.58, 1],
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.asset(
              'assets/graphics/danxi_icon.png',
              width: 64,
              height: 64,
              excludeFromSemantics: true,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.harmony_app_title,
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.harmony_login_subtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HarmonyIconBadge extends StatelessWidget {
  const HarmonyIconBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.095),
        borderRadius: BorderRadius.circular(13),
      ),
      child: IconTheme(
        data: IconThemeData(color: colors.primary, size: 20),
        child: child,
      ),
    );
  }
}

/// Both the course query field and the forum search entry share this surface.
class HarmonySearchField extends StatelessWidget {
  const HarmonySearchField({
    super.key,
    required this.hint,
    this.controller,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
    this.onTap,
    this.onTapOutside,
    this.onClear,
    this.autofocus = false,
  });
  final String hint;
  final bool autofocus;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted, onChanged;
  final VoidCallback? onTap, onTapOutside, onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shape = BorderRadius.circular(24);
    final background = colors.onSurface.withValues(
      alpha: theme.brightness == Brightness.dark ? .10 : .055,
    );
    final icon = Icon(Icons.search_rounded, size: 21, color: colors.onSurfaceVariant);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 16,
      color: colors.onSurfaceVariant,
    );
    if (controller == null) {
      return Material(
        color: background,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  icon,
                  const SizedBox(width: 9),
                  Expanded(child: Text(hint, style: style)),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final border = OutlineInputBorder(borderRadius: shape, borderSide: BorderSide.none);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      onTap: onTap,
      textInputAction: TextInputAction.search,
      onTapOutside: (_) => onTapOutside?.call(),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        hintText: hint,
        hintStyle: style,
        filled: true,
        fillColor: background,
        border: border,
        enabledBorder: border,
        focusedBorder: border,
        prefixIcon: icon,
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        suffixIcon: onClear == null
            ? null
            : IconButton(
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                onPressed: onClear,
                icon: const Icon(Icons.cancel_outlined, size: 19),
              ),
      ),
    );
  }
}

class HarmonySectionHeading extends StatelessWidget {
  const HarmonySectionHeading(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(4, 10, 4, 6),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class HarmonyNavigation extends StatelessWidget {
  const HarmonyNavigation({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
    this.unreadCount = 0,
  });

  final List<BottomNavigationBarItem> items;
  final int currentIndex, unreadCount;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return HarmonyGlass(
      blurBackground: false,
      child: Row(
        children: [
          for (int i = 0; i < items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == currentIndex,
                child: InkResponse(
                  onTap: onSelected == null ? null : () => onSelected!(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconTheme(
                        data: IconThemeData(
                          size: 23,
                          color: i == currentIndex ? colors.primary : colors.onSurface,
                        ),
                        child: switch (items[i].icon) {
                          Icon(icon: Icons.dashboard) => const HarmonyGlyph(HarmonySymbols.homeFilled),
                          Icon(icon: Icons.forum) => Badge.count(
                            count: unreadCount, maxCount: 99,
                            isLabelVisible: unreadCount > 0,
                            child: const HarmonyGlyph(HarmonySymbols.messageFilled),
                          ),
                          Icon(icon: Icons.egg_alt) => const HarmonyGlyph(HarmonySymbols.bookFilled),
                          Icon(icon: Icons.calendar_today) => const HarmonyGlyph(HarmonySymbols.calendarFilled),
                          _ => i == currentIndex ? items[i].activeIcon : items[i].icon,
                        },
                      ),
                      Text(
                        items[i].label ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: i == currentIndex ? colors.primary : colors.onSurface,
                          fontWeight: FontWeight.w500,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
