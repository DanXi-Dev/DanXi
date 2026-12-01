import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Single-layer HM Symbols read from the font installed with HarmonyOS.
enum HarmonySymbols {
  homeFilled(0xf0026, Icons.home_rounded),
  calendarFilled(0xf03d9, Icons.calendar_month_rounded),
  messageFilled(0xf008c, Icons.chat_bubble_rounded),
  bookFilled(0xf0183, Icons.menu_book_rounded),
  compose(0xf002f, Icons.send_rounded),
  back(0xf00ca, Icons.arrow_back_rounded),
  close(0xf0056, Icons.close_rounded),
  check(0xf0013, Icons.check_rounded),
  next(0xf00d9, Icons.chevron_right_rounded),
  previous(0xf00da, Icons.chevron_left_rounded),
  down(0xf00db, Icons.expand_more_rounded),
  up(0xf00d8, Icons.expand_less_rounded),
  search(0xf0029, Icons.search_rounded),
  more(0xf0061, Icons.more_horiz),
  sort(0xf0581, Icons.sort),
  add(0xf0035, Icons.add_rounded),
  calendar(0xf03da, Icons.calendar_today_outlined),
  clock(0xf03dd, Icons.schedule_rounded),
  remove(0xf002b, Icons.remove_circle_outline),
  announcement(0xf0048, Icons.campaign_outlined),
  edit(0xf006b, Icons.edit_outlined),
  notifications(0xf01d5, Icons.notifications_outlined),
  settings(0xf0020, Icons.settings_outlined),
  refresh(0xf00c7, Icons.refresh_rounded),
  share(0xf003d, Icons.share_outlined),
  star(0xf004e, Icons.star_outline_rounded),
  starFilled(0xf0009, Icons.star_rounded),
  bookmark(0xf000a, Icons.bookmark_outline),
  subscriptions(0xf0120, Icons.visibility_outlined),
  reply(0xf0235, Icons.reply),
  send(0xf0030, Icons.send_outlined),
  image(0xf0003, Icons.photo_outlined),
  expand(0xf00cd, Icons.fullscreen),
  collapse(0xf00c9, Icons.fullscreen_exit),
  wallet(0xf021f, Icons.account_balance_wallet_outlined),
  bolt(0xf0262, Icons.electric_bolt_outlined),
  shuttle(0xf0264, Icons.directions_bus_outlined),
  trash(0xf0001, Icons.delete_outline),
  drag(0xf013f, Icons.drag_handle_rounded),
  rooms(0xf0d0e, Icons.meeting_room_outlined),
  books(0xf0185, Icons.menu_book_rounded),
  dining(0xf00f6, Icons.restaurant_rounded),
  exercise(0xf071b, Icons.directions_run_rounded),
  qr(0xf0128, Icons.qr_code_rounded),
  link(0xf02a1, Icons.link_rounded),
  location(0xf01b2, Icons.location_on_outlined),
  access(0xf07c5, Icons.badge_outlined),
  report(0xf0109, Icons.report_outlined);

  const HarmonySymbols(this.code, this.fallback);
  final int code;
  final IconData fallback;
  static final _available = ValueNotifier(false);
  static final Future<void> _loading = _loadFont();

  static Future<void> load() => _loading;

  static Future<void> _loadFont() async {
    try {
      final bytes = await File('/system/fonts/HMSymbolVF.ttf').readAsBytes();
      final loader = FontLoader('DanXi HM Symbol')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _available.value = true;
    } on FileSystemException {
      // Older hosts can expose a smaller set of system fonts.
    }
  }
}

class HarmonyGlyph extends StatelessWidget {
  const HarmonyGlyph(this.symbol, {super.key, this.size = 22, this.color});
  final HarmonySymbols symbol;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    if (HarmonySymbols._available.value) return _systemGlyph(context);
    return ValueListenableBuilder<bool>(
      valueListenable: HarmonySymbols._available,
      builder: (context, ready, _) => ready
          ? _systemGlyph(context)
          : Icon(symbol.fallback, size: size, color: color),
    );
  }

  Widget _systemGlyph(BuildContext context) {
    return ExcludeSemantics(
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          String.fromCharCode(symbol.code),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'DanXi HM Symbol',
            height: 1,
            fontSize: size,
            color: color ?? IconTheme.of(context).color,
          ),
        ),
      ),
    );
  }
}

class HarmonyRoundButton extends StatelessWidget {
  const HarmonyRoundButton({
    super.key,
    required this.symbol,
    required this.tooltip,
    this.onPressed,
    this.emphasized = false,
    this.backgroundColor,
    this.foregroundColor,
  });
  final HarmonySymbols symbol;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool emphasized;
  final Color? backgroundColor, foregroundColor;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: SizedBox.square(
          dimension: 44,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        backgroundColor ??
                        (emphasized
                            ? colors.primary
                            : theme.cardColor.withValues(alpha: .88)),
                  ),
                  child: SizedBox.square(
                    dimension: 38,
                    child: Center(
                      child: HarmonyGlyph(
                        symbol,
                        size: 19,
                        color: onPressed == null
                            ? colors.onSurface.withValues(alpha: .32)
                            : foregroundColor ??
                                  (emphasized
                                      ? colors.onPrimary
                                      : colors.onSurface),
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
