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

import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'dart:async';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:provider/provider.dart';
import 'package:dan_xi/widget/libraries/paged_listview.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:dan_xi/widget/forum/forum_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

/// A list page showing notifications.
class OTMessagesPage extends StatefulWidget {
  final Map<String, dynamic>? arguments;

  const OTMessagesPage({super.key, this.arguments});

  @override
  OTMessagesPageState createState() => OTMessagesPageState();
}

class OTMessagesPageState extends State<OTMessagesPage> {
  final PagedListViewController<OTMessage> _listViewController =
      PagedListViewController();

  final TimeBasedLoadAdaptLayer<OTMessage> adaptLayer = TimeBasedLoadAdaptLayer(
    Constant.POST_COUNT_PER_PAGE,
    1,
  );

  final GlobalKey<DanxiRefreshState> indicatorKey =
      GlobalKey<DanxiRefreshState>();

  bool get discussionUpdates => widget.arguments?['discussionUpdates'] == true;
  late bool showUnreadOnly = discussionUpdates;
  bool _markingAll = false;
  int _query = 0;
  final _seenIds = <int>{};

  @override
  void initState() {
    super.initState();
    if (PlatformX.isHarmonyOS)
      unawaited(ForumRepository.getInstance().refreshUnread());
  }

  Future<void> _markAllRead() async {
    if (_markingAll) return;
    setState(() => _markingAll = true);
    try {
      await ForumRepository.getInstance().clearMessages();
      if (!mounted) return;
      for (var i = 0; i < _listViewController.length(); i++) {
        _listViewController.getElementAt(i).has_read = true;
      }
      await refreshSelf();
    } catch (error, stack) {
      if (mounted) Noticing.showErrorDialog(context, error, trace: stack);
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  /// Reload/load the (new) content and set the [_content] future.
  Future<List<OTMessage>?> _loadContent(int page) {
    if (!PlatformX.isHarmonyOS) {
      return adaptLayer.generateReceiver(_listViewController, (last) async {
        final time = last == null ? DateTime.now() : DateTime.parse(last.time_created!);
        final repo = ForumRepository.getInstance();
        final messages = await repo.loadMessages(startTime: time, unreadOnly: showUnreadOnly);
        unawaited(repo.clearMessages());
        return messages;
      }).call(page);
    }
    final query = _query;
    return adaptLayer
        .generateReceiver(_listViewController, (last) async {
          final time =
              DateTime.tryParse(last?.time_created ?? '') ?? DateTime.now();
          final repo = ForumRepository.getInstance();
          final page = await repo.loadMessages(
            startTime: time,
            unreadOnly: showUnreadOnly,
          );
          if (!mounted || query != _query || page == null) return page;
          adaptLayer.updateCursor(page);
          // Some deployments return their entire inbox regardless of the cursor.
          return page
              .where((message) => !discussionUpdates || message.isDiscussionUpdate)
              .where(
                (message) =>
                    message.message_id == null ||
                    _seenIds.add(message.message_id!),
              )
              .toList();
        })
        .call(page);
  }

  /// Rebuild everything and refresh itself.
  Future<void> refreshSelf() async {
    if (PlatformX.isHarmonyOS) {
      _query++;
      _seenIds.clear();
      adaptLayer.reset();
      unawaited(ForumRepository.getInstance().refreshUnread());
    }
    await _listViewController.notifyUpdate(
      useInitialData: false,
      queueDataClear: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final timeline = _timeline(context);
    return PlatformReadingScaffold(
      iosContentPadding: false,
      iosContentBottomPadding: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PlatformAppBarX(
        title: TopController(
          controller: PrimaryScrollController.of(context),
          child: Text(discussionUpdates ? S.of(context).harmony_subscription_activity : S.of(context).messages),
        ),
        trailingActions: [
          if (!PlatformX.isHarmonyOS)
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Text(
                showUnreadOnly
                    ? S.of(context).show_all
                    : S.of(context).show_unread,
                softWrap: true,
                textScaler: MediaQuery.textScalerOf(context),
              ),
              onPressed: () async {
                setState(() {
                  showUnreadOnly = !showUnreadOnly;
                });
                await indicatorKey.currentState?.show();
              },
            ),
        ],
      ),
      body: timeline,
    ).withWatermarkRegion();
  }

  Widget _timeline(BuildContext context) => Builder(
    // The builder widget updates context so that MediaQuery below can use the correct context (that is, Scaffold considered)
    builder: (context) => DanxiRefresh(
      key: indicatorKey,
      edgeOffset: MediaQuery.of(context).padding.top,
      color: Theme.of(context).colorScheme.secondary,
      backgroundColor: DialogTheme.of(context).backgroundColor,
      onRefresh: () async {
        if (!PlatformX.isHarmonyOS) HapticFeedback.mediumImpact();
        await refreshSelf();
      },
      child: PagedListView<OTMessage>(
        startPage: 1,
        pagedController: _listViewController,
        withScrollbar: true,
        scrollController: PrimaryScrollController.of(context),
        headBuilder: PlatformX.isHarmonyOS
            ? (context) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: HarmonySegment<bool>(
                        values: const [false, true],
                        value: showUnreadOnly,
                        label: (onlyUnread) => onlyUnread
                            ? S.of(context).harmony_unread
                            : S.of(context).all,
                        select: (value) {
                          if (showUnreadOnly != value) {
                            setState(() => showUnreadOnly = value);
                            refreshSelf();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (!discussionUpdates) Selector<ForumProvider, bool>(
                      selector: (_, f) => f.hasUnread,
                      builder: (c, unread, _) => TextButton(
                        onPressed:
                            !_markingAll &&
                                (unread ||
                                    List.generate(
                                      _listViewController.length(),
                                      _listViewController.getElementAt,
                                    ).any((m) => m.has_read == false))
                            ? _markAllRead
                            : null,
                        child: Text(S.of(c).harmony_mark_all_read),
                      ),
                    ),
                  ],
                ),
              )
            : null,
        dataReceiver: _loadContent,
        builder: (_, __, ___, message) => OTMessageItem(
          message: message,
          onRead: (read) {
            if (showUnreadOnly) _listViewController.removeItem(read);
          },
        ),
        loadingBuilder: (BuildContext context) => Container(
          padding: const EdgeInsets.all(8),
          child: Center(child: DanxiLoading()),
        ),
        endBuilder: (context) => Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(S.of(context).end_reached),
          ),
        ),
        emptyBuilder: (context) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(S.of(context).no_data),
          ),
        ),
      ),
    ),
  );
}
