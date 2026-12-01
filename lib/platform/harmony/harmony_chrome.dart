import 'dart:convert';
import 'dart:ui' show lerpDouble;
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

class HarmonyAction {
  const HarmonyAction({
    required this.label,
    required this.icon,
    this.onPressed,
    this.openMenu,
  });

  final String label;
  final String icon;
  final VoidCallback? onPressed;
  final void Function(BuildContext context, String? anchor)? openMenu;

  HarmonySymbols get symbol => switch (icon) {
    'notifications' => HarmonySymbols.notifications,
    'edit' => HarmonySymbols.edit,
    'settings' => HarmonySymbols.settings,
    'refresh' => HarmonySymbols.refresh,
    'sort' => HarmonySymbols.sort,
    'add' => HarmonySymbols.add,
    'share' => HarmonySymbols.share,
    'favorites' => HarmonySymbols.starFilled,
    'subscriptions' => HarmonySymbols.subscriptions,
    'reply' => HarmonySymbols.reply,
    'search' => HarmonySymbols.search,
    'send' => HarmonySymbols.send,
    'compose' => HarmonySymbols.compose,
    'image' => HarmonySymbols.image,
    'expand' => HarmonySymbols.expand,
    'collapse' => HarmonySymbols.collapse,
    'date' => HarmonySymbols.calendar,
    'report' => HarmonySymbols.report,
    _ => HarmonySymbols.more,
  };

  static String symbolFor(Widget? widget) =>
      switch ((widget is Icon) ? widget.icon : null) {
        Icons.notifications || Icons.notifications_outlined => 'notifications',
        Icons.create_outlined || Icons.edit => 'edit',
        Icons.settings || Icons.settings_outlined => 'settings',
        Icons.add || Icons.add_circle || Icons.add_circle_outline => 'add',
        Icons.share || Icons.share_outlined => 'share',
        Icons.filter_list => 'sort',
        Icons.visibility => 'subscriptions',
        Icons.star_outline || Icons.bookmark_outline => 'favorites',
        Icons.search => 'search',
        Icons.reply => 'reply',
        Icons.send_rounded => 'compose',
        Icons.send || Icons.done || Icons.check => 'send',
        Icons.fullscreen => 'expand',
        Icons.close_fullscreen || Icons.fullscreen_exit => 'collapse',
        Icons.photo || Icons.image => 'image',
        Icons.calendar_month || Icons.calendar_today => 'date',
        Icons.report_outlined => 'report',
        _ => 'more',
      };

  static HarmonyAction? fromToolbarWidget(BuildContext context, Widget widget) {
    final strings = S.of(context);
    final more = MaterialLocalizations.of(context).moreButtonTooltip;
    if (widget is PlatformPopupMenuX) {
      return HarmonyAction(
        label: more,
        icon: symbolFor(widget.icon),
        onPressed: () => widget.openFromTitleBar(context),
        openMenu: (button, anchor) =>
            widget.openFromTitleBar(button, anchor: anchor),
      );
    }
    final (
      Widget? icon,
      VoidCallback? callback,
      String? tooltip,
    ) = switch (widget) {
      PlatformIconButton button => (
        button.materialIcon ?? button.icon,
        button.onPressed,
        button.material?.call(context, platform(context))?.tooltip,
      ),
      IconButton button => (button.icon, button.onPressed, button.tooltip),
      _ => (null, null, null),
    };
    if (icon is! Icon) return null;
    final symbol = symbolFor(icon);
    if (symbol == 'more' &&
        icon.icon != Icons.more_vert &&
        icon.icon != Icons.more_horiz)
      return null;
    return HarmonyAction(
      icon: symbol,
      label:
          tooltip ??
          switch (symbol) {
            'add' || 'compose' => strings.new_post,
            'share' => strings.share,
            'edit' => strings.modify,
            'settings' => strings.settings,
            'sort' => strings.sort_order,
            'favorites' => strings.favorites,
            'subscriptions' => strings.subscriptions,
            'send' => strings.submit,
            'reply' => strings.harmony_reply,
            'image' => strings.harmony_photo,
            'expand' => strings.harmony_expand_editor,
            'collapse' => strings.harmony_collapse_editor,
            'date' => strings.date_range_select,
            'search' => strings.search,
            'report' => strings.reports,
            _ => more,
          },
      onPressed: callback,
    );
  }
}

class HarmonyTitleBar extends StatelessWidget implements PreferredSizeWidget {
  const HarmonyTitleBar({
    super.key,
    required this.title,
    required this.actions,
    this.onBack,
    this.prominent = false,
    this.transparent = false,
  });

  final String title;
  final List<HarmonyAction> actions;
  final VoidCallback? onBack;
  final bool prominent, transparent;
  static const height = 56.0;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final displayed = _displayedActions(context, actions);
    final toolbar = HarmonyToolbar(
      withSafeArea: false,
      transparent: transparent,
      decorateControls: false,
      title: Semantics(header: true, child: Text(title)),
      primaryTitle: prominent,
      leading: onBack == null
          ? null
          : HarmonyRoundButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              symbol: HarmonySymbols.back,
              onPressed: onBack,
            ),
      actions: [for (final action in displayed) _TitleAction(action)],
    );
    // Flutter owns the scrolling pixels and their blur. A full-width window
    // control here would composite its own backdrop over that same region.
    final Widget content;
    if (transparent) {
      content = toolbar;
    } else {
      final configuration = jsonEncode({
        'title': title,
        'prominent': prominent,
        if (onBack != null)
          'back': MaterialLocalizations.of(context).backButtonTooltip,
        'dark': dark,
        'accent': theme.colorScheme.primary.toARGB32(),
        'background': theme.scaffoldBackgroundColor.toARGB32(),
        'items': [
          for (final action in displayed)
            {
              'label': action.label,
              'icon': action.icon,
              'enabled': action.onPressed != null,
            },
        ],
      });
      content = HarmonyView(
        type: 'title',
        configuration: configuration,
        fallback: toolbar,
        onAction: (index, anchor) {
          if (index == -1) {
            onBack?.call();
          } else if (index >= 0 && index < displayed.length) {
            final action = displayed[index];
            if (action.openMenu != null) {
              action.openMenu!(context, anchor);
            } else {
              action.onPressed?.call();
            }
          }
        },
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: transparent ? Colors.transparent : theme.scaffoldBackgroundColor,
        child: SafeArea(
          bottom: false,
          child: SizedBox(height: preferredSize.height, child: content),
        ),
      ),
    );
  }
}

class _TitleAction extends StatelessWidget {
  const _TitleAction(this.action);
  final HarmonyAction action;

  @override
  Widget build(BuildContext context) => HarmonyRoundButton(
    tooltip: action.label,
    symbol: action.symbol,
    backgroundColor: action.icon == 'compose' ? HarmonyDesign.actionBlue : null,
    foregroundColor: action.icon == 'compose' ? Colors.white : null,
    onPressed: action.openMenu == null
        ? action.onPressed
        : () => action.openMenu!(context, null),
  );
}

class HarmonySystemTabs extends StatelessWidget {
  const HarmonySystemTabs({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
    required this.fallback,
    this.unreadCount = 0,
  });

  final int unreadCount;
  final List<BottomNavigationBarItem> items;
  final int currentIndex;
  final ValueChanged<int>? onSelected;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final maxWidth = switch (items.length) {
      2 => wide ? 184.0 : 168.0,
      3 => wide ? 272.0 : 248.0,
      4 => 328.0,
      _ => 360.0,
    };
    return Center(
      child: SizedBox(
        width: maxWidth,
        height: 56,
        child: HarmonyView(
          type: 'tabs',
          configuration: jsonEncode({
            'selected': currentIndex,
            'badgeColor': Theme.of(context).colorScheme.error.toARGB32(),
            'badgeTextColor': Theme.of(context).colorScheme.onError.toARGB32(),
            'accent': Theme.of(context).colorScheme.primary.toARGB32(),
            'dark': Theme.of(context).brightness == Brightness.dark,
            'items': [
              for (final item in items)
                {
                  'label': item.label,
                  if (item.icon is Icon &&
                      (item.icon as Icon).icon == Icons.forum)
                    'unread': unreadCount,
                  'icon': switch ((item.icon is Icon)
                      ? (item.icon as Icon).icon
                      : null) {
                    Icons.dashboard => 'home',
                    Icons.forum => 'chat',
                    Icons.egg_alt => 'review',
                    Icons.calendar_today => 'calendar',
                    _ => 'settings',
                  },
                },
            ],
          }),
          fallback: fallback,
          onAction: (index, anchor) {
            if (index >= 0 && index < items.length) onSelected?.call(index);
          },
        ),
      ),
    );
  }
}

List<HarmonyAction> _displayedActions(
  BuildContext context,
  List<HarmonyAction> actions,
) {
  if (actions.length <= 3) return actions;
  Future<void> more(BuildContext button, String? anchor) async {
    final action = await showHarmonyMenu(button, [
      for (final item in actions.skip(2))
        HarmonyMenuItem(item, item.label, enabled: item.onPressed != null),
    ], anchor: anchor);
    action?.onPressed?.call();
  }

  return [
    actions[0],
    actions[1],
    HarmonyAction(
      icon: 'more',
      label: MaterialLocalizations.of(context).moreButtonTooltip,
      onPressed: () => more(context, null),
      openMenu: more,
    ),
  ];
}

/// The same search surface follows the list from field to title action and back.
class HarmonyForumHeader extends StatelessWidget {
  const HarmonyForumHeader({
    super.key,
    required this.title,
    required this.actions,
    required this.progress,
    required this.searchHint,
    required this.search,
    this.personalActions = const [],
    this.hasUnread = false,
    this.hasSubscriptionUnread = false,
  });
  final String title, searchHint;
  final List<HarmonyAction> actions, personalActions;
  final bool hasUnread, hasSubscriptionUnread;
  final double progress;
  final VoidCallback search;
  static const searchExtent = 52.0;
  static double personalHeight(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(14) + 25)
          .clamp(46, 66)
          .toDouble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shown = _displayedActions(context, actions);
    return LayoutBuilder(
      builder: (context, box) {
        final t = progress;
        final trailing = 12 + shown.length * 44.0;
        final left = lerpDouble(
          16,
          (box.maxWidth - trailing - 44).clamp(12.0, double.infinity),
          t,
        )!;
        final right = lerpDouble(16, trailing + 3, t)!;
        final height = lerpDouble(44, 38, t)!;
        return Stack(
          children: [
            if (personalActions.isNotEmpty)
              Positioned(
                bottom: 0,
                left: 16,
                right: 16,
                height: personalHeight(context),
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Material(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(17),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      children: [
                        for (final action in personalActions)
                          Expanded(
                            child: Builder(
                              builder: (c) {
                                final unread =
                                    (action.icon == 'notifications' &&
                                        hasUnread) ||
                                    (action.icon == 'subscriptions' &&
                                        hasSubscriptionUnread);
                                return Semantics(
                                  button: true,
                                  label: unread
                                      ? '${action.label}，${S.of(c).harmony_unread}'
                                      : action.label,
                                  child: ExcludeSemantics(
                                    child: InkWell(
                                      onTap: action.onPressed,
                                      child: Center(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Badge(
                                                isLabelVisible: unread,
                                                backgroundColor: colors.error,
                                                child: HarmonyGlyph(
                                                  action.symbol,
                                                  size: 18,
                                                  color: colors.primary,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  action.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme
                                                      .labelLarge,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 16,
              right: trailing + 48 * t,
              top: 0,
              height: 56,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: lerpDouble(27, 23, t),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              top: 6,
              child: Row(
                children: [for (final action in shown) _TitleAction(action)],
              ),
            ),
            Positioned(
              left: left,
              right: right,
              top: lerpDouble(56, 9, t),
              height: height,
              child: Semantics(
                button: true,
                label: searchHint,
                child: Material(
                  color: Color.lerp(
                    colors.onSurface.withValues(alpha: .065),
                    theme.cardColor.withValues(alpha: .91),
                    t,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: search,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Positioned(
                          left: lerpDouble(14, 10, t),
                          child: HarmonyGlyph(
                            HarmonySymbols.search,
                            size: 20,
                            color: colors.onSurface,
                          ),
                        ),
                        if (t < .86)
                          Positioned(
                            left: 44,
                            right: 8,
                            child: ExcludeSemantics(
                              child: Opacity(
                                opacity: (1 - t / .86).clamp(0, 1),
                                child: Text(
                                  searchHint,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
