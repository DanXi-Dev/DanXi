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

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/forum/forum_widgets.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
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

/// A list page showing notifications.
class OTMessagesPage extends HookConsumerWidget {
  final Map<String, dynamic>? arguments;

  const OTMessagesPage({super.key, this.arguments});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showUnreadOnly = useState<bool>(false);
    final provider = forumMessagesProvider(showUnreadOnly.value);
    final messagesAsync = ref.watch(provider);

    return PlatformScaffold(
      iosContentPadding: false,
      iosContentBottomPadding: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PlatformAppBarX(
        title: TopController(
          controller: PrimaryScrollController.of(context),
          child: Text(S.of(context).messages),
        ),
        trailingActions: [
          PlatformIconButton(
            padding: EdgeInsets.zero,
            icon: Text(
              showUnreadOnly.value
                  ? S.of(context).show_all
                  : S.of(context).show_unread,
              softWrap: true,
              textScaler: MediaQuery.textScalerOf(context),
            ),
            onPressed: () {
              showUnreadOnly.value = !showUnreadOnly.value;
            },
          ),
        ],
      ),
      body: Builder(
        // The builder widget updates context so that MediaQuery below can use the correct context (that is, Scaffold considered)
        builder: (context) => PagedListViewV2<OTMessage>(
          asyncState: messagesAsync,
          withScrollbar: true,
          scrollController: PrimaryScrollController.of(context),
          onLoadMore: () => ref.read(provider.notifier).loadMore(),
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
              child: Text(S.of(context).no_data),
            ),
          ),
        ),
      ),
    ).withWatermarkRegion();
  }
}
