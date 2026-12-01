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
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/announcement.dart';
import 'package:dan_xi/repository/app/announcement_repository.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/lazy_future.dart';
import 'package:dan_xi/util/forum/human_duration.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/future_widget.dart';
import 'package:dan_xi/widget/libraries/linkify_x.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/with_scrollbar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';

/// A list page showing announcement from developers.
class AnnouncementList extends StatefulWidget {
  final Map<String, dynamic>? arguments;

  @override
  AnnouncementListState createState() => AnnouncementListState();

  const AnnouncementList({super.key, this.arguments});
}

class AnnouncementListState extends State<AnnouncementList> {
  bool _showingLatest = true;
  late Future<bool?> _future;
  Future<bool?> _load() =>
      LazyFuture.pack(AnnouncementRepository.getInstance().loadAnnouncements());

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  Widget build(BuildContext context) {
    return PlatformReadingScaffold(
      iosContentBottomPadding: false,
      iosContentPadding: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PlatformAppBarX(
        title: Text(S.of(context).developer_announcement('').trim()),
        trailingActions: [
          if (!PlatformX.isHarmonyOS)
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Text(
                _showingLatest
                    ? S.of(context).older_announcement
                    : S.of(context).latest_announcement,
                softWrap: true,
                textScaler: MediaQuery.textScalerOf(context),
              ),
              onPressed: () => setState(() => _showingLatest = !_showingLatest),
            ),
        ],
      ),
      body: FutureWidget<bool?>(
        future: _future,
        successBuilder: (_, snapShot) {
          final repo = AnnouncementRepository.getInstance();
          final notices =
              (PlatformX.isHarmonyOS || _showingLatest
                  ? repo.getAnnouncements()
                  : repo.getAllAnnouncements()) ??
              [];
          if (PlatformX.isHarmonyOS)
            return HarmonyAnnouncementRows(notices: notices);
          return Column(
            children: [
              Expanded(
                child: WithScrollbar(
                  controller: PrimaryScrollController.of(context),
                  child: ListView(children: _getListWidgets(notices)),
                ),
              ),
            ],
          );
        },
        loadingBuilder: Center(child: DanxiLoading()),
        errorBuilder: (BuildContext context, AsyncSnapshot<bool?> snapShot) =>
            ErrorPageWidget.buildWidget(
              context,
              snapShot.error,
              stackTrace: snapShot.stackTrace,
              onTap: () => setState(() => _future = _load()),
            ),
      ),
    );
  }

  List<Widget> _getListWidgets(List<Announcement> notices) {
    List<Widget> widgets = [];
    for (var value in notices) {
      void openNotice() {
        showPlatformDialog(
          context: context,
          builder: (BuildContext context) => PlatformAlertDialog(
            title: Text(
              S.of(context).developer_announcement(value.createdAt ?? ""),
            ),
            content: SingleChildScrollView(
              child: LinkifyX(
                text: value.content!,
                onOpen: (element) => BrowserUtil.openUrl(element.url, context),
              ),
            ),
            actions: <Widget>[
              PlatformDialogAction(
                child: PlatformText(S.of(context).i_see),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        );
      }

      widgets.add(
        ListTile(
          leading: PlatformX.isMaterial(context)
              ? const Icon(Icons.info)
              : const Icon(CupertinoIcons.info_circle_fill),
          title: Text(
            value.content!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            HumanDuration.tryFormat(
              context,
              DateTime.tryParse(value.updatedAt!)!,
            ),
          ),
          onTap: openNotice,
        ),
      );
    }

    return widgets;
  }
}

class HarmonyAnnouncementRows extends StatefulWidget {
  const HarmonyAnnouncementRows({super.key, required this.notices});
  final List<Announcement> notices;
  @override
  State<HarmonyAnnouncementRows> createState() =>
      _HarmonyAnnouncementRowsState();
}

class _HarmonyAnnouncementRowsState extends State<HarmonyAnnouncementRows> {
  (String?, String?)? _expanded;
  @override
  Widget build(BuildContext context) {
    if (widget.notices.isEmpty)
      return Center(child: Text(S.of(context).board_no_announcements));
    return ListView.builder(
      primary: true,
      itemCount: widget.notices.length,
      itemBuilder: (c, i) {
        final notice = widget.notices[i];
        final id = (notice.objectId, notice.content);
        final expanded = _expanded == id;
        final content = notice.content?.trim() ?? '';
        final date = DateTime.tryParse(
          notice.updatedAt ?? notice.createdAt ?? '',
        );
        final duration = MediaQuery.disableAnimationsOf(c)
            ? Duration.zero
            : const Duration(milliseconds: 180);
        return Semantics(
          expanded: expanded,
          button: true,
          child: AnimatedSize(
            duration: duration,
            alignment: Alignment.topCenter,
            child: HarmonyReadingRow(
              title: content.split('\n').first.trim(),
              titleMaxLines: 2,
              titleContent: expanded
                  ? LinkifyX(
                      text: content,
                      style: Theme.of(c).textTheme.bodyLarge,
                      onOpen: (link) => BrowserUtil.openUrl(link.url, c),
                    )
                  : null,
              detail: date == null
                  ? null
                  : MaterialLocalizations.of(
                      c,
                    ).formatMediumDate(date.toLocal()),
              trailing: AnimatedRotation(
                turns: expanded ? .5 : 0,
                duration: duration,
                child: HarmonyGlyph(
                  HarmonySymbols.down,
                  size: 17,
                  color: Theme.of(c).colorScheme.onSurfaceVariant,
                ),
              ),
              onTap: () => setState(() => _expanded = expanded ? null : id),
            ),
          ),
        );
      },
    );
  }
}
