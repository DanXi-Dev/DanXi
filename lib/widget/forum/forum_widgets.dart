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

import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/model/forum/report.dart';
import 'package:dan_xi/page/forum/hole_detail.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/app/announcement_repository.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/forum/human_duration.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:dan_xi/util/viewport_utils.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/forum/render/base_render.dart';
import 'package:dan_xi/widget/libraries/chip_widgets.dart';
import 'package:dan_xi/widget/libraries/future_widget.dart';
import 'package:dan_xi/widget/libraries/linkify_x.dart';
import 'package:dan_xi/widget/libraries/material_x.dart';
import 'package:dan_xi/widget/libraries/paged_listview.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:flutter_progress_dialog/flutter_progress_dialog.dart';
import 'package:provider/provider.dart';

/// The ellipsis char. From packages/flutter/lib/src/rendering/paragraph.dart.
const String _kEllipsis = '\u2026';

Color? getDefaultCardBackgroundColor(
        BuildContext context, bool hasBackgroundImage) =>
    hasBackgroundImage
        ? Theme.of(context).cardTheme.color?.withValues(alpha: 0.8)
        : null;

enum ActionItem { Modify, Delete, Report }

void launchUrlWithNotice(BuildContext context, LinkableElement link) async {
  try {
    await BrowserUtil.openUrl(link.url, context);
  } catch (_) {
    if (context.mounted) {
      Noticing.showNotice(context, S.of(context).cannot_launch_url);
    }
  }
}

/// Turn tags into Widgets
Widget generateTagWidgets(BuildContext context, OTHole? e,
    void Function(String?) onTap, bool useAccessibilityColoring) {
  if (e == null || e.tags == null) return const SizedBox.shrink();
  List<Widget> tags = [];
  for (var element in e.tags!) {
    if (element.name == KEY_NO_TAG) continue;
    tags.add(RectangularChip(
      onTap: () => onTap(element.name),
      label: Constant.withZwb(element.name),
      color: useAccessibilityColoring
          ? Theme.of(context).textTheme.bodyLarge!.color
          : element.color,
      highlighted: AnnouncementRepository.getInstance()
          .getHighlightedTagIds()
          .contains(element.tag_id),
    ));
  }
  return Wrap(
    direction: Axis.horizontal,
    spacing: 4,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: tags,
  );
}

/// Generates status chips for a hole or floor card.
///
/// [floor] should be null if this is called to generate chips for a hole card.
/// [hole] is usually not null.
List<Widget> generateChipWidgets(
  BuildContext context,
  OTHole? hole,
  OTFloor? floor,
  bool isPinned,
) {
  final inHoleCard = floor == null;
  final isOp = inHoleCard || hole?.floors?.first_floor == floor;
  floor ??= hole?.floors?.first_floor;
  return [
    if (!inHoleCard && floor?.deleted == true)
      LeadingChip(
        color: Theme.of(context).colorScheme.primary,
        label: S.of(context).deleted,
      ),

    if (floor?.special_tag?.isNotEmpty == true)
      LeadingChip(color: Colors.red, label: floor?.special_tag!),

    // We will only show the hidden tag if this hole is hidden
    // and this floor is the first floor.
    if (isOp && hole?.hidden == true)
      LeadingChip(color: Colors.red, label: S.of(context).hole_hidden),

    // Ditto.
    if (isOp && hole?.isForceDeleted == true)
      LeadingChip(color: Colors.red, label: S.of(context).hole_force_deleted),

    // Show locked tag if the hole is locked and this is the first floor
    if (isOp && hole?.locked == true)
      LeadingChip(
        color: Theme.of(context).colorScheme.primary,
        label: S.of(context).hole_locked,
      ),

    // Show frozen tag if the hole is frozen and this is the first floor
    if (isOp && hole?.frozen == true)
      LeadingChip(
        color: Theme.of(context).colorScheme.primary,
        label: S.of(context).hole_frozen,
      ),

    // Show pinned tag if this hole is in the pinned list and this is the first floor
    if (isOp && isPinned)
      LeadingChip(
        color: Theme.of(context).colorScheme.primary,
        label: S.of(context).pinned,
      ),
  ];
}

class OTHoleWidget extends StatelessWidget {
  final OTHole postElement;
  final bool translucent;
  final bool isPinned;
  final bool isFolded;

  const OTHoleWidget(
      {super.key,
      required this.postElement,
      this.translucent = false,
      this.isPinned = false,
      this.isFolded = false});

  @override
  Widget build(BuildContext context) {
    Linkify postContentWidget = LinkifyX(
      text: renderText(
          // if the floor has been folded, do not show the content directly!
          postElement.floors!.first_floor!.foldReason ??
              postElement.floors!.first_floor!.filteredContent!,
          S.of(context).image_tag,
          S.of(context).formula,
          S.of(context).sticker_tag),
      style: const TextStyle(fontSize: 16),
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
      onOpen: (link) => launchUrlWithNotice(context, link),
    );
    final TextStyle infoStyle =
        TextStyle(color: Theme.of(context).hintColor, fontSize: 12);

    final chips = generateChipWidgets(context, postElement, null, isPinned);

    if (PlatformX.isHarmonyOS) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final date = DateTime.tryParse(postElement.time_created ?? '')?.toLocal();
      final time = date == null ? '' : HumanDuration.tryFormat(context, date);
      final labels = generateTagWidgets(context, postElement, (tag) => smartNavigatorPush(
        context, '/bbs/discussions', arguments: {'tagFilter': tag}, forcePushOnMainNavigator: true),
        context.read<SettingsProvider>().useAccessibilityColoring);
      return Material(
        color: translucent ? theme.cardColor.withValues(alpha: .86) : Colors.transparent,
        child: InkWell(
          onTap: () => smartNavigatorPush(context, '/bbs/postDetail', arguments: {'post': postElement}),
          child: Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center,
                children: [labels, ...chips]),
              const SizedBox(height: 6),
              if (isFolded) ExpansionTileX(tilePadding: EdgeInsets.zero,
                title: Text(S.of(context).folded, style: infoStyle), children: [postContentWidget])
              else postContentWidget,
              if (!isFolded && postElement.floors?.last_floor != postElement.floors?.first_floor)
                _buildCommentView(context, postElement),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: Text('#${postElement.hole_id}   $time', style: infoStyle)),
                Icon(Icons.chat_bubble_outline_rounded, size: 14, color: colors.onSurfaceVariant),
                const SizedBox(width: 5), Text('${postElement.reply ?? 0}', style: infoStyle),
              ]),
              const SizedBox(height: 12), const Divider(),
            ]),
          ),
        ),
      );
    }
    return Card(
      color: translucent
          ? Theme.of(context).cardTheme.color?.withValues(alpha: 0.8)
          : null,
      child: Column(
        children: [
          ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 0),
              dense: false,
              title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            flex: postElement.tags?.length.clamp(1, 4) ?? 1,
                            child: generateTagWidgets(context, postElement,
                                (String? tagName) {
                                  smartNavigatorPush(context,
                                      '/bbs/discussions',
                                      arguments: {"tagFilter": tagName},
                                      forcePushOnMainNavigator: true);
                                },
                                context
                                    .read<SettingsProvider>()
                                    .useAccessibilityColoring)),
                          Expanded(
                            flex: chips.length.clamp(1, 4),
                            child: Wrap(
                              direction: Axis.horizontal,
                              alignment: WrapAlignment.end,
                              spacing: 4,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: chips,
                            ),
                          ),
                        ]),
                    const SizedBox(height: 4),
                    isFolded
                        ? ExpansionTileX(
                            expandedCrossAxisAlignment:
                                CrossAxisAlignment.start,
                            expandedAlignment: Alignment.topLeft,
                            childrenPadding:
                                const EdgeInsets.symmetric(vertical: 4),
                            tilePadding: EdgeInsets.zero,
                            title: Text(S.of(context).folded, style: infoStyle),
                            children: [postContentWidget])
                        : postContentWidget,
                    const SizedBox(height: 4),
                    if (!isFolded &&
                        postElement.floors?.last_floor !=
                            postElement.floors?.first_floor)
                      _buildCommentView(context, postElement)
                  ]),
              subtitle:
                  Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                const SizedBox(height: 12),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text("#${postElement.hole_id}", style: infoStyle),
                      Text(
                          HumanDuration.tryFormat(
                              context,
                              DateTime.parse(postElement.time_created!)
                                  .toLocal()),
                          style: infoStyle),
                      Row(children: [
                        Text("${postElement.reply} ", style: infoStyle),
                        Icon(
                            PlatformX.isMaterial(context)
                                ? Icons.sms_outlined
                                : CupertinoIcons.ellipses_bubble,
                            size: infoStyle.fontSize,
                            color: infoStyle.color),
                      ]),
                    ]),
              ]),
              onTap: () {
                HapticFeedbackUtil.light();
                smartNavigatorPush(context, "/bbs/postDetail",
                  arguments: {"post": postElement});
                  }),
        ],
      ),
    );
  }

  Widget _buildCommentView(BuildContext context, OTHole postElement) {
    final String lastReplyContent = renderText(
        // if the floor has been folded, do not show the content directly!
        postElement.floors!.last_floor!.foldReason ??
            postElement.floors!.last_floor!.filteredContent!,
        S.of(context).image_tag,
        S.of(context).formula,
        S.of(context).sticker_tag);
    return InkWell(
        onTap: () async {
          ProgressFuture dialog = showDanxiProgressDialog(
              loadingText: S.of(context).loading, context: context);
          try {
            smartNavigatorPush(context, "/bbs/postDetail",
                arguments: {"post": postElement, "scroll_to_end": true});
          } catch (error, st) {
            Noticing.showErrorDialog(context, error, trace: st);
          } finally {
            dialog.dismiss(showAnim: false);
          }
        },
        // Use IntrinsicHeight to make the row stretch to the height of the child with the largest height,
        // so that the ColoredBox below can be stretched to the height of that child.
        child: PlatformX.isHarmonyOS ? Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 9), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .043),
            borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.of(context).latest_reply(postElement.floors!.last_floor!.anonyname ?? '?',
              HumanDuration.tryFormat(context, DateTime.parse(postElement.floors!.last_floor!.time_created!).toLocal())),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 3), LinkifyX(text: lastReplyContent, onOpen: (link) => launchUrlWithNotice(context, link),
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45)),
          ]),
        ) : IntrinsicHeight(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ColoredBox(
                        color: Theme.of(context).hintColor,
                        child: const SizedBox(width: 2)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          S.of(context).latest_reply(
                              postElement.floors!.last_floor!.anonyname ?? "?",
                              HumanDuration.tryFormat(
                                  context,
                                  DateTime.parse(postElement
                                          .floors!.last_floor!.time_created!)
                                      .toLocal())),
                          style: TextStyle(color: Theme.of(context).hintColor),
                        ),
                        const SizedBox(height: 4),
                        LinkifyX(
                            text: lastReplyContent,
                            style: TextStyle(
                                fontSize: 14,
                                color: Theme.of(context).hintColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            onOpen: (link) =>
                                launchUrlWithNotice(context, link)),
                      ],
                    ))
                  ],
                ))));
  }
}

class OTFloorWidget extends StatelessWidget {
  final OTFloor floor;

  /// Whether this widget is called as a result of [mention]
  final bool isInMention;
  final bool hasBackgroundImage;
  final bool showToolBars;

  final bool showBottomBar;
  final OTHole? parentHole;
  final int? index;
  final void Function()? onTap;
  final void Function()? onLongPress;
  final ImageTapCallback? onTapImage;
  final String? searchKeyWord;

  const OTFloorWidget({
    super.key,
    required this.floor,
    this.isInMention = false,
    this.showToolBars = true,

    /// If [null], the default value is [showToolBars].
    bool? showBottomBar,
    this.index,
    this.onTap,
    this.onLongPress,
    this.parentHole,
    required this.hasBackgroundImage,
    this.onTapImage,
    this.searchKeyWord,
  }) : showBottomBar = showBottomBar ?? showToolBars;

  @override
  Widget build(BuildContext context) {
    const int foldLimit = 500;
    const int showCharCount = 15;
    String? fullContent;
    String? subContent;
    // Use renderText to remove latex, image links and mentions
    if (searchKeyWord != null && floor.content != null) {
      fullContent = renderText(floor.content!, S.of(context).image_tag,
              S.of(context).formula, S.of(context).sticker_tag)
          .replaceAll('\n', ' ');
    }
    final bool foldLongFloor =
        fullContent != null && fullContent.length > foldLimit;

    void onLinkTap(String? url) {
      BrowserUtil.openUrl(url!, context);
    }

    void defaultOnImageTap(String? url, Object heroTag) {
      smartNavigatorPush(context, '/image/detail', arguments: {
        'preview_url': url,
        'hd_url':
            ForumRepository.getInstance().extractHighDefinitionImageUrl(url!),
        'hero_tag': heroTag
      });
    }

    final isPinned = context.read<ForumProvider>().divisionCache.any(
        (division) =>
            division.pinned?.any(
                (pinnedHole) => pinnedHole.hole_id == parentHole?.hole_id) ==
            true);

    final nameColor = floor.anonyname?.hashColor() ?? Colors.red;

    Linkify? foldedWidget;

    if (foldLongFloor) {
      final int keywordIndex = fullContent.indexOf(searchKeyWord!);
      int startIndex = keywordIndex - showCharCount;
      if (startIndex > 0) {
        subContent = "$_kEllipsis${fullContent.substring(startIndex)}";
      } else {
        subContent = fullContent;
      }
      foldedWidget = LinkifyX(
        text: subContent,
        style: TextStyle(fontSize: 16, color: Theme.of(context).hintColor),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      );
    }

    final cardChild = InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: PlatformX.isHarmonyOS ? 16 : 12, horizontal: PlatformX.isHarmonyOS ? 20 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      direction: Axis.horizontal,
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!PlatformX.isHarmonyOS) ColoredBox(
                            color: nameColor,
                            child: const SizedBox(width: 2, height: 12)),
                        const SizedBox(),
                        if (floor.anonyname ==
                            parentHole?.floors?.first_floor?.anonyname)
                          LeadingChip(color: nameColor),
                        Text(
                          floor.anonyname!,
                          style: TextStyle(
                              fontWeight: FontWeight.bold, color: nameColor),
                        ),
                        const SizedBox(),
                        ...generateChipWidgets(
                          context,
                          parentHole,
                          floor,
                          isPinned,
                        ),
                      ],
                    ),
                  ),
                  if (showToolBars && !floor.deleted!)
                    OTFloorToolBar(
                        floor: floor, index: index, onClickMore: onLongPress)
                ],
              ),
            ),
            Align(
                alignment: Alignment.topLeft,
                child: isInMention
                    // If content is being quoted, limit its height so that the view won't be too long.
                    ? LinkifyX(
                        text: renderText(
                                floor.filteredContent!,
                                S.of(context).image_tag,
                                S.of(context).formula,
                                S.of(context).sticker_tag)
                            .trim(),
                        textScaleFactor: 0.8,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        onOpen: (link) {
                          launchUrlWithNotice(context, link);
                        })
                    : smartRender(
                        context,
                        floor.filteredContent ?? S.of(context).fatal_error,
                        hasBackgroundImage,
                        onTapLink: onLinkTap,
                        onTapImage: onTapImage ?? defaultOnImageTap)),
            if (showBottomBar) ...[
              const SizedBox(height: 5),
              OTFloorWidgetBottomBar(floor: floor, index: index),
            ]
          ],
        ),
      ),
    );

    final floorBody = (foldLongFloor ||
                floor.deleted == true ||
                floor.fold?.isNotEmpty == true)
            ? ExpansionTileX(
                title: foldLongFloor
                    ? foldedWidget!
                    : Text(
                        floor.deleteReason ??
                            floor.foldReason ??
                            "_error_incomplete_data_",
                        style: TextStyle(color: Theme.of(context).hintColor),
                      ),
                children: [cardChild],
              )
            : cardChild;
    final theme = Theme.of(context);
    final card = GestureDetector(
      onLongPress: onLongPress == null ? null : () {
        HapticFeedbackUtil.medium();
        onLongPress?.call();
      },
      child: PlatformX.isHarmonyOS
          ? Material(
              color: isInMention ? theme.colorScheme.onSurface.withValues(alpha: .05)
                  : hasBackgroundImage ? theme.cardColor.withValues(alpha: .86) : Colors.transparent,
              borderRadius: isInMention ? BorderRadius.circular(12) : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                floorBody,
                if (!isInMention) const Divider(indent: 20, endIndent: 20),
              ]))
          : Card(
              color: isInMention && PlatformX.isCupertino(context)
                  ? theme.dividerColor.withValues(alpha: .05)
                  : getDefaultCardBackgroundColor(context, hasBackgroundImage),
              child: floorBody),
    );

    // If first floor, we shall include the tags before the card
    if (index == 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
              // Since [Card] has a margin on top of 8 units,
              // Remove padding on buttom, in order to keep the tags appear vertically aligned to the center
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: generateTagWidgets(context, parentHole, (String? tagName) {
                smartNavigatorPush(context, '/bbs/discussions',
                    arguments: {"tagFilter": tagName},
                    forcePushOnMainNavigator: true);
              }, SettingsProvider.getInstance().useAccessibilityColoring)),
          card,
        ],
      );
    } else {
      return card;
    }
  }
}

class OTMentionPreviewWidget extends StatefulWidget {
  final int id;
  final OTMentionType type;
  final bool showBottomBar;
  final bool hasBackgroundImage;

  const OTMentionPreviewWidget({
    super.key,
    required this.id,
    required this.type,
    this.showBottomBar = false,
    required this.hasBackgroundImage,
  });

  @override
  OTMentionPreviewWidgetState createState() => OTMentionPreviewWidgetState();
}

class OTMentionPreviewWidgetState extends State<OTMentionPreviewWidget> {
  bool isShowingPreview = false;

  @override
  void didUpdateWidget(OTMentionPreviewWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    isShowingPreview = false;
  }

  @override
  Widget build(BuildContext context) {
    if (isShowingPreview) {
      return OTFloorMentionWidget(
        future: widget.type == OTMentionType.FLOOR
            ? ForumRepository.getInstance().loadFloorById(widget.id)
            : ForumRepository.getInstance()
                .loadHoleById(widget.id)
                .then((value) => value?.floors?.first_floor),
        hasBackgroundImage: widget.hasBackgroundImage,
        showBottomBar: widget.showBottomBar,
      );
    } else {
      return OTFloorWidget(
        hasBackgroundImage: widget.hasBackgroundImage,
        floor: OTFloor.special(
            S.of(context).quote, S.of(context).tap_to_show_preview),
        isInMention: true,
        showToolBars: widget.showBottomBar,
        onTap: () => setState(() => isShowingPreview = true),
      );
    }
  }
}

class OTFloorMentionWidget extends StatelessWidget {
  final Future<OTFloor?> future;
  final bool showBottomBar;
  final bool hasBackgroundImage;

  const OTFloorMentionWidget({
    super.key,
    required this.future,
    this.showBottomBar = false,
    required this.hasBackgroundImage,
  });

  /// Jump to the post which has [floor] in a new page.
  /// If the floor is in the same hole, it will STILL open a new page.
  static Future<void> jumpToFloorInNewPage(
    BuildContext context,
    OTFloor floor,
  ) async {
    ProgressFuture progressDialog = showDanxiProgressDialog(
        loadingText: S.of(context).loading, context: context);
    try {
      OTHole? hole =
          await ForumRepository.getInstance().loadHoleById(floor.hole_id!);
      if (context.mounted) {
        smartNavigatorPush(context, "/bbs/postDetail",
            arguments: {"post": hole, "locate": floor});
      }
    } catch (e, st) {
      Noticing.showErrorDialog(context, e, trace: st);
    } finally {
      progressDialog.dismiss(showAnim: false);
    }
  }

  static Future<bool?> showFloorDetail(BuildContext context, OTFloor floor,
      [String? extraTips]) {
    final scope = FloorHighlightScope.of(context);
    final pagedListViewController = context
        .findAncestorWidgetOfExactType<PagedListView<OTFloor>>()
        ?.pagedController;
    final inThatFloorPage = pagedListViewController != null &&
        pagedListViewController.indexOf(floor) != -1;

    return showPlatformModalSheet<bool?>(
        context: context,
        builder: (BuildContext cxt) {
          final maxHeightRatio = PlatformX.isMaterial(context) ? 0.3 : 0.85;
          final Widget cardBody = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (extraTips != null)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(extraTips),
                ),
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: ViewportUtils.getViewportHeight(context) *
                        maxHeightRatio),
                child: SingleChildScrollView(
                  primary: false,
                  child: OTFloorWidget(
                    hasBackgroundImage: false,
                    floor: floor,
                    showToolBars: false,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // Only show "locate" button if the floor is valid
                    if (floor.valid)
                      TextButton(
                        onPressed: () async {
                          // Note how this code use [cxt] for some context but [context] for others.
                          // This is to prevent looking up deactivated context after [pop].
                          Navigator.pop(cxt);
                          // If this floor is directly in the hole
                          if (inThatFloorPage) {
                            // Scroll to the corresponding post, then highlight
                            pagedListViewController.scheduleLoadedCallback(
                                () async {
                              await pagedListViewController
                                  .scrollToItem(floor);
                              if (floor.floor_id != null) {
                                scope?.onHighlight(floor.floor_id!);
                              }
                            }, rebuild: true);
                          } else if (scope?.onLocate != null) {
                            // Fallback: use scope to scroll + highlight
                            // (e.g. from inside a modal that can't find PagedListView)
                            await scope!.onLocate!(floor);
                          } else {
                            // If this floor is in another hole
                            await jumpToFloorInNewPage(context, floor);
                          }
                        },
                        child: Text(S.of(cxt).jump_to_hole),
                      ),
                    TextButton(
                      child: Text(S.of(cxt).ok),
                      onPressed: () {
                        Navigator.of(cxt).pop(true);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ).withWatermarkRegion();
          // Propagate the scope so nested showFloorDetail calls at any depth
          // can still scroll + highlight instead of opening a new page.
          final Widget content = scope != null
              ? FloorHighlightScope(
                  onHighlight: scope.onHighlight,
                  onLocate: scope.onLocate,
                  child: cardBody)
              : cardBody;
          if (PlatformX.isCupertino(context)) {
            return SafeArea(child: Card(child: content));
          } else {
            return SafeArea(child: content);
          }
        });
  }

  @override
  Widget build(BuildContext context) {
    return FutureWidget<OTFloor?>(
        future: future,
        successBuilder:
            (BuildContext context, AsyncSnapshot<OTFloor?> snapshot) {
          if (snapshot.data!.content?.isEmpty ?? true) {
            return const SizedBox.shrink();
          }
          return OTFloorWidget(
            hasBackgroundImage: hasBackgroundImage,
            floor: snapshot.data!,
            isInMention: true,
            showToolBars: showBottomBar,
            onTap: () => showFloorDetail(context, snapshot.data!),
          );
        },
        errorBuilder: OTFloorWidget(
          hasBackgroundImage: hasBackgroundImage,
          floor: OTFloor.special(
              S.of(context).fatal_error, S.of(context).unable_to_find_quote),
          isInMention: true,
          showToolBars: showBottomBar,
        ),
        loadingBuilder: OTFloorWidget(
          hasBackgroundImage: hasBackgroundImage,
          floor: OTFloor.special(S.of(context).loading, S.of(context).loading),
          isInMention: true,
          showToolBars: showBottomBar,
        ));
  }
}

class OTFloorWidgetBottomBar extends StatelessWidget {
  final OTFloor floor;
  final int? index;
  final TextStyle? prebuiltStyle;

  const OTFloorWidgetBottomBar(
      {super.key,
      required this.floor,
      required this.index,
      this.prebuiltStyle});

  @override
  Widget build(BuildContext context) {
    final style = prebuiltStyle ??
        TextStyle(color: Theme.of(context).hintColor, fontSize: 12);
    return DefaultTextStyle(
      style: style,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (index == null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  "#${floor.hole_id}",
                  style: TextStyle(color: Theme.of(context).hintColor),
                ),
                Text(
                  "  (##${floor.floor_id})",
                  style: TextStyle(
                      color: Theme.of(context).hintColor, fontSize: 10),
                ),
              ],
            ),
          if (index != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  "${index! + 1}F",
                  style: TextStyle(
                      color: Theme.of(context).hintColor,
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                ),
                Text(
                  "  (##${floor.floor_id})",
                  style: TextStyle(
                      color: Theme.of(context).hintColor, fontSize: 10),
                ),
              ],
            ),
          if ((floor.modified ?? 0) > 0)
            Text(S.of(context).modified,
                style: TextStyle(
                    color: Theme.of(context).hintColor, fontSize: 12)),
          Text(
            HumanDuration.tryFormat(
                context, DateTime.tryParse(floor.time_created ?? "")),
            style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class OTFloorToolBar extends StatefulWidget {
  final OTFloor floor;
  final int? index;

  // The callback when modify or delete is invoked
  final Function()? onClickMore;

  const OTFloorToolBar(
      {super.key, required this.floor, required this.index, this.onClickMore});

  @override
  OTFloorToolBarState createState() => OTFloorToolBarState();
}

class OTFloorToolBarState extends State<OTFloorToolBar> {
  late OTFloor floor;
  TextStyle? prebuiltStyle;
  ActionItem? selectedActionItem;

  @override
  void initState() {
    super.initState();
    floor = widget.floor;
  }

  @override
  void didUpdateWidget(OTFloorToolBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    floor = widget.floor;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        OTFloorWidgetBottomBarButton(
          text: "${floor.like}",
          onTap: () async {
            HapticFeedbackUtil.light();
            try {
              floor.liked ??= false;
              setState(() {
                floor.liked = !floor.liked!;
              });
              floor = (await ForumRepository.getInstance()
                  .likeFloor(floor.floor_id!, (floor.liked ?? false) ? 1 : 0))!;
              setState(() {});
            } catch (e, st) {
              Noticing.showErrorDialog(context, e, trace: st);
            }
          },
          icon: Icon(
            (floor.liked ?? false)
                ? CupertinoIcons.hand_thumbsup_fill
                : CupertinoIcons.hand_thumbsup,
            color: Theme.of(context).textTheme.bodyLarge!.color,
            size: 14,
          ),
        ),
        const SizedBox(width: 5),
        OTFloorWidgetBottomBarButton(
          text: "${floor.dislike}",
          onTap: () async {
            HapticFeedbackUtil.light();
            try {
              floor.disliked ??= false;
              setState(() {
                floor.disliked = !floor.disliked!;
              });
              floor = (await ForumRepository.getInstance().likeFloor(
                  floor.floor_id!, (floor.disliked ?? false) ? -1 : 0))!;
              setState(() {});
            } catch (e, st) {
              Noticing.showErrorDialog(context, e, trace: st);
            }
          },
          icon: Icon(
            (floor.disliked ?? false)
                ? CupertinoIcons.hand_thumbsdown_fill
                : CupertinoIcons.hand_thumbsdown,
            color: Theme.of(context).textTheme.bodyLarge!.color,
            size: 14,
          ),
        ),
        const SizedBox(width: 5),
        InkWell(
          onTap: widget.onClickMore,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(
              CupertinoIcons.ellipsis_circle,
              color: Theme.of(context).textTheme.bodyLarge!.color,
              size: 14,
            ),
          ),
        )
      ],
    );
  }
}

class OTFloorWidgetBottomBarButton extends StatelessWidget {
  final VoidCallback? onTap;
  final String text;
  final Icon icon;

  const OTFloorWidgetBottomBarButton(
      {super.key, this.onTap, required this.text, required this.icon});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 4),
            Text(
              text,
              style: TextStyle(
                  color: Theme.of(context).hintColor,
                  fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}

class OTMessageItem extends StatefulWidget {
  final OTMessage message;

  final ValueChanged<OTMessage>? onRead;
  const OTMessageItem({super.key, required this.message, this.onRead});

  static Future<void> dispatchMessageByCode(
    BuildContext context,
    String? code,
    Map<String, dynamic>? data,
    int? id,
    String? description, {
    OTMessage? item,
  }) async {
    if (!PlatformX.isHarmonyOS) {
      await _openStandardMessage(context, code, data, description);
      return;
    }
    final repo = ForumRepository.getInstance();
    final message = item ?? OTMessage(id, description, code, null, false, data);
    final account = repo.provider.userInfo?.user_id;
    final s = S.of(context);
    OTFloor? floor;
    String? reason;
    switch (code) {
      case 'report':
      case 'report_dealt':
        if (data != null) {
          final report = OTReport.fromJson(data);
          floor = report.floor;
          reason = report.reason;
        }
      case 'mention':
      case 'favorite':
      case 'modify':
      case 'reply':
      case 'subscription':
        if (data != null) floor = OTFloor.fromJson(data);
    }
    Future<dynamic>? view;
    if (PlatformX.isHarmonyOS &&
        reason == null &&
        floor?.hole_id != null &&
        floor!.hole_id! > 0) {
      final hole = await repo.loadHoleById(floor.hole_id!);
      if (!context.mounted ||
          ModalRoute.isCurrentOf(context) == false ||
          account != repo.provider.userInfo?.user_id)
        return;
      if (hole != null) {
        view = smartNavigatorPush(
          context,
          '/bbs/postDetail',
          arguments: {'post': hole, if (floor.valid) 'locate': floor},
        );
      }
    }
    view ??= OTFloorMentionWidget.showFloorDetail(
      context,
      floor?.floor_id == null
          ? OTFloor.special(
              s.forum_message,
              description ?? message.message ?? '',
            )
          : floor!,
      reason,
    );
    // The destination is on screen while the read receipt is being saved.
    await Future.wait<void>([
      view.then<void>((_) {}),
      if (message.message_id != null && message.has_read != true)
        repo.markMessageRead(message),
    ]);
  }

  static Future<void> _openStandardMessage(BuildContext context, String? code,
      Map<String, dynamic>? data, String? description) async {
    try {
      OTFloor? floor;
      String? reason;
      switch (code) {
        case 'mention':
        case 'favorite':
        case 'modify':
        case 'reply':
          floor = OTFloor.fromJson(data!);
        case 'report':
        case 'report_dealt':
          final report = OTReport.fromJson(data!);
          floor = report.floor;
          reason = report.reason;
        case 'mail':
          await OTFloorMentionWidget.showFloorDetail(context,
            OTFloor.special(S.of(context).forum_message, description ?? 'null'));
          return;
      }
      if (floor?.floor_id != null) {
        await OTFloorMentionWidget.showFloorDetail(context, floor!, reason);
      }
    } catch (_) {
      // The standard message view supports posts, reports and mail.
    }
  }

  @override
  OTMessageItemState createState() => OTMessageItemState();
}

class OTMessageItemState extends State<OTMessageItem> {
  bool _opening = false;
  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    final message = widget.message;
    final wasUnread = message.has_read != true;
    try {
      await OTMessageItem.dispatchMessageByCode(
        context,
        message.code,
        message.data,
        message.message_id,
        message.description,
        item: message,
      );
      if (mounted && wasUnread && message.has_read == true)
        widget.onRead?.call(message);
    } catch (error, stack) {
      if (mounted) Noticing.showErrorDialog(context, error, trace: stack);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message, s = S.of(context);
    if (!PlatformX.isHarmonyOS) {
      return Card(child: ListTile(
        leading: PlatformX.isMaterial(context)
            ? const Icon(Icons.developer_board)
            : const Icon(CupertinoIcons.info_circle),
        title: Text(message.message ?? 'null', style: message.has_read == false
            ? TextStyle(color: Theme.of(context).colorScheme.primary)
            : null),
        subtitle: Text(HumanDuration.tryFormat(context, DateTime.tryParse(message.time_created ?? ''))),
        onTap: () {
          if (message.has_read != true) {
            message.has_read = true;
            unawaited(ForumRepository.getInstance().modifyMessage(message).then((_) {
              if (mounted) setState(() {});
            }));
          }
          unawaited(OTMessageItem.dispatchMessageByCode(
              context, message.code, message.data, message.message_id, message.description));
        },
      ));
    }
    final unread = message.has_read != true;
    final tile = ListTile(
      leading: Badge(
        isLabelVisible: unread,
        backgroundColor: Theme.of(context).colorScheme.error,
        child: const HarmonyGlyph(HarmonySymbols.notifications),
      ),
      title: Text(
        message.message ?? message.description ?? s.forum_message,
        style: unread ? const TextStyle(fontWeight: FontWeight.w600) : null,
      ),
      subtitle: Text(
        HumanDuration.tryFormat(
          context,
          DateTime.tryParse(message.time_created ?? ''),
        ),
      ),
      trailing: _opening
          ? SizedBox.square(dimension: 18, child: DanxiLoading())
          : null,
      onTap: _opening ? null : _open,
    );
    return Semantics(
        value: unread ? s.harmony_unread : null,
        child: Column(
          children: [tile, const Divider(indent: 56, endIndent: 16)],
        ),
      );
  }
}

enum OTMentionType { FLOOR, HOLE }

/// Provides callbacks for scrolling to and highlighting a floor.
/// Place this above the [PagedListView] in the widget tree.
/// Also wrap modal content with this so nested [showFloorDetail] calls
/// can scroll + highlight even without direct [PagedListView] access.
class FloorHighlightScope extends InheritedWidget {
  final void Function(int floorId) onHighlight;
  final Future<void> Function(OTFloor floor)? onLocate;

  const FloorHighlightScope({
    super.key,
    required this.onHighlight,
    this.onLocate,
    required super.child,
  });

  static FloorHighlightScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FloorHighlightScope>();

  @override
  bool updateShouldNotify(FloorHighlightScope oldWidget) =>
      onHighlight != oldWidget.onHighlight || onLocate != oldWidget.onLocate;
}
