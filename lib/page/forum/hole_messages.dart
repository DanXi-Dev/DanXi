/*
 *     Copyright (C) 2021  DanXi-Dev
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     This program is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/forum/forum_widgets.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lazy_load_indexed_stack/lazy_load_indexed_stack.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hole_messages.g.dart';

DateTime? _lastMessageCursor(List<OTMessage> items, DateTime? fallback) {
  if (items.isEmpty) return fallback;
  final raw = items.last.time_created;
  return raw != null ? DateTime.tryParse(raw) ?? fallback : fallback;
}

List<OTMessage> _mergeMessages(
    List<OTMessage> existing, List<OTMessage> incoming) {
  final seen = <int?>{for (final m in existing) m.message_id};
  return List<OTMessage>.unmodifiable([
    ...existing,
    for (final m in incoming)
      if (m.message_id == null || seen.add(m.message_id)) m,
  ]);
}

@Riverpod(retry: forumNoRetry)
class ForumMessages extends _$ForumMessages {
  int _generation = 0;

  @override
  Future<PagedState<OTMessage, DateTime>> build(bool unreadOnly) =>
      _fetchFirstPage(unreadOnly);

  Future<PagedState<OTMessage, DateTime>> _fetchFirstPage(
      bool unreadOnly) async {
    final items = await ForumRepository.getInstance()
            .loadMessages(startTime: DateTime.now(), unreadOnly: unreadOnly) ??
        const <OTMessage>[];
    // Automatically clear all messages after loading, assuming that the user has already read them.
    unawaited(ForumRepository.getInstance().clearMessages());
    return PagedState<OTMessage, DateTime>(
      items: List<OTMessage>.unmodifiable(items),
      cursor: _lastMessageCursor(items, null),
      hasMore: items.isNotEmpty,
    );
  }

  Future<void> loadMore() {
    final gen = _generation;
    return runLoadMore<OTMessage, DateTime>(
      readState: () => state,
      writeState: (next) => state = next,
      isActive: () => ref.mounted && gen == _generation,
      merge: _mergeMessages,
      fetchNext: (current) async {
        final items = await ForumRepository.getInstance().loadMessages(
              startTime: current.cursor ?? DateTime.now(),
              unreadOnly: unreadOnly,
            ) ??
            const <OTMessage>[];
        unawaited(ForumRepository.getInstance().clearMessages());
        return (
          items: items,
          nextCursor: _lastMessageCursor(items, current.cursor),
          hasMore: items.isNotEmpty,
        );
      },
    );
  }

  Future<void> refresh() async {
    final fresh = await _fetchFirstPage(unreadOnly);
    if (!ref.mounted) return;
    _generation++;
    state = AsyncData(fresh);
  }
}

class _MessageCategoryBar extends HookWidget {
  final OTMessageCategory? selected;
  final ValueChanged<OTMessageCategory?> onChanged;

  const _MessageCategoryBar({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const categories = OTMessageCategory.values;
    const spacing = 8.0;
    final s = S.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);

    // Measure once per locale and text scale, independently of the selection.
    final style = Theme.of(context).textTheme.labelLarge!.copyWith(
      fontSize: _MessageCategoryButton.fontSize,
      fontWeight: FontWeight.w600,
    );
    final labelWidths = useMemoized(
      () => [
        for (final item in categories)
          TextPainter.computeWidth(
                text: TextSpan(text: item.label(s), style: style),
                textDirection: direction,
                textScaler: scaler,
              ) +
              _MessageCategoryButton.contentPadding.horizontal,
      ],
      [s, style, scaler, direction],
    );

    Widget buildButtons(BuildContext context, BoxConstraints constraints) {
      final available = constraints.maxWidth - spacing * (categories.length - 1);
      const iconSpace =
          _MessageCategoryButton.iconSize + _MessageCategoryButton.gap;
      final equalWidth = available / categories.length;
      final useEqualWidths = labelWidths.max + iconSpace <= equalWidth;
      final showIcons =
          labelWidths.sum + iconSpace * categories.length <= available;

      // Share spare space between labels before falling back to scrolling.
      final minimums = [
        for (final width in labelWidths)
          math.max(
            kMinInteractiveDimension,
            width + (showIcons ? iconSpace : 0),
          ),
      ];
      final extra = math.max(0.0, (available - minimums.sum) / categories.length);

      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: Row(
          spacing: spacing,
          children: [
            for (final (i, item) in categories.indexed)
              SizedBox(
                width: useEqualWidths ? equalWidth : minimums[i] + extra,
                child: _MessageCategoryButton(
                  category: item,
                  showIcon: showIcons,
                  selected: selected == item,
                  onPressed: () => onChanged(selected == item ? null : item),
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        spacing: spacing,
        children: [
          Icon(
            Icons.filter_alt_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          Expanded(child: LayoutBuilder(builder: buildButtons)),
        ],
      ),
    );
  }
}

class _MessageCategoryButton extends StatelessWidget {
  static const fontSize = 14.0;
  static const iconSize = 17.0;
  static const gap = 4.0;
  static const contentPadding = EdgeInsets.all(4);

  final OTMessageCategory category;
  final bool showIcon;
  final bool selected;
  final VoidCallback onPressed;

  const _MessageCategoryButton({
    required this.category,
    required this.showIcon,
    required this.selected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ChoiceChip(
      selected: selected,
      selectedColor: colors.primary,
      showCheckmark: false,
      labelPadding: EdgeInsets.zero,
      padding: contentPadding,
      label: Center(
        heightFactor: 1,
        child: _label(context, selected ? colors.onPrimary : colors.onSurface),
      ),
      onSelected: (_) => onPressed(),
    );
  }

  Widget _label(BuildContext context, Color color) {
    final label = category.label(S.of(context));
    final style = TextStyle(
      color: color,
      fontSize: fontSize,
      fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
    );

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: selected
          ? Text.rich(
              TextSpan(text: label, children: [_clearIcon(context, color)]),
              style: style,
              semanticsLabel: label,
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: gap,
              children: [
                if (showIcon)
                  Icon(category.icon(context), size: iconSize, color: color),
                Text(label, style: style),
              ],
            ),
    );
  }

  WidgetSpan _clearIcon(BuildContext context, Color color) => WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: gap),
      child: Icon(
        PlatformX.isMaterial(context)
            ? Icons.cancel
            : CupertinoIcons.xmark_circle_fill,
        size: 16,
        color: color,
      ),
    ),
  );
}

/// A list page showing notifications.
class OTMessagesPage extends HookConsumerWidget {
  final Map<String, dynamic>? arguments;

  const OTMessagesPage({super.key, this.arguments});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A null category shows all messages, including unrecognized codes.
    const tabs = <OTMessageCategory?>[null, ...OTMessageCategory.values];
    final s = S.of(context);
    final category = useState<OTMessageCategory?>(null);
    final showUnreadOnly = useState<bool>(false);
    final provider = forumMessagesProvider(showUnreadOnly.value);
    final messages = ref.watch(provider);
    final controllers = {
      for (final tab in tabs) tab: useScrollController(),
    };

    Widget buildList(OTMessageCategory? tab) {
      final messagesAsync = messages.whenData((page) {
        if (tab == null) return page;
        // An empty category can still have matches on later pages.
        return page.copyWith(
          items: page.items
              .where((message) => OTMessageCategory.fromCode(message.code) == tab)
              .toList(),
        );
      });

      return PagedListViewV2<OTMessage>(
        asyncState: messagesAsync,
        withScrollbar: true,
        scrollController: controllers[tab],
        onLoadMore: () async {
          if (tab != category.value) return;
          await ref.read(provider.notifier).loadMore();
        },
        onRetryInitial: () => ref.invalidate(provider),
        onRefresh: () async {
          HapticFeedback.mediumImpact();
          try {
            await ref.read(provider.notifier).refresh();
          } catch (e, st) {
            if (context.mounted) {
              Noticing.showErrorDialog(context, e, trace: st);
            }
          }
        },
        itemBuilder: (_, _, message) => OTMessageItem(message: message),
        endWidget: Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(S.of(context).end_reached),
          ),
        ),
        emptyWidget: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              showUnreadOnly.value
                  ? s.no_unread_messages
                  : tab?.emptyLabel(s) ?? s.no_data,
            ),
          ),
        ),
      );
    }

    final scaffold = PlatformScaffold(
      iosContentPadding: false,
      iosContentBottomPadding: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PlatformAppBarX(
        title: TopController(child: Text(s.messages)),
        trailingActions: [
          PlatformIconButton(
            padding: EdgeInsets.zero,
            icon: Text(
              showUnreadOnly.value ? s.show_all : s.show_unread,
              softWrap: true,
              textScaler: MediaQuery.textScalerOf(context),
            ),
            onPressed: () {
              showUnreadOnly.value = !showUnreadOnly.value;
            },
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _MessageCategoryBar(
              selected: category.value,
              onChanged: (value) => category.value = value,
            ),
            Expanded(
              child: LazyLoadIndexedStack(
                key: ValueKey(showUnreadOnly.value),
                index: tabs.indexOf(category.value),
                children: [
                  for (final tab in tabs)
                    Builder(
                      builder: (context) => TickerMode(
                        enabled: Visibility.of(context),
                        child: buildList(tab),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return PrimaryScrollController(
      controller: controllers[category.value]!,
      child: scaffold,
    ).withWatermarkRegion();
  }
}
