import 'dart:ui' show FontFeature;
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:flutter/material.dart';

class CampusCard extends StatelessWidget {
  const CampusCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.fill,
    this.minHeight = 0,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final Color? fill;
  final double minHeight;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    container: true,
    child: Material(
      color: fill ?? Theme.of(context).cardColor,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(padding: padding, child: child),
        ),
      ),
    ),
  );
}

class CampusCardHeading extends StatelessWidget {
  const CampusCardHeading(
    this.symbol,
    this.title, {
    super.key,
    this.detail,
    this.chevron = false,
  });
  final HarmonySymbols symbol;
  final String title;
  final String? detail;
  final bool chevron;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        HarmonyGlyph(symbol, size: 19, color: colors.primary),
        const SizedBox(width: 7),
        Expanded(
          flex: 3,
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              height: 1.18,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
        ),
        if (detail != null && detail!.isNotEmpty) ...[
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                detail!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
        if (chevron) ...[
          const SizedBox(width: 4),
          HarmonyGlyph(
            HarmonySymbols.next,
            size: 13,
            color: colors.onSurfaceVariant,
          ),
        ],
      ],
    );
  }
}

class CampusReading extends StatelessWidget {
  const CampusReading({
    super.key,
    required this.title,
    required this.symbol,
    required this.value,
    required this.caption,
    this.footnote,
    this.unit = '',
    this.numeric = true,
    this.onTap,
    this.onLongPress,
  });
  final String title, value, unit, caption;
  final String? footnote;
  final bool numeric;
  final HarmonySymbols symbol;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return CampusCard(
      onTap: onTap,
      onLongPress: onLongPress,
      minHeight: 131,
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          CampusCardHeading(symbol, title),
          const SizedBox(height: 15),
          if (numeric)
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: value,
                        style: TextStyle(
                          fontSize: 33,
                          height: 1.12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -.8,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: colors.onSurface,
                        ),
                      ),
                      if (unit.isNotEmpty)
                        TextSpan(
                          text: '  $unit',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            )
          else
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 21,
                height: 1.20,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.25,
              color: colors.onSurfaceVariant,
            ),
          ),
          if (footnote != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                footnote!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
