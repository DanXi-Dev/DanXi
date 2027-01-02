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

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/audit.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/forum/report.dart';
import 'package:dan_xi/page/forum/hole_detail.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/browser_util.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/forum/human_duration.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:flutter_progress_dialog/flutter_progress_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lazy_load_indexed_stack/lazy_load_indexed_stack.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hole_reports.g.dart';

DateTime _endOfDay(DateTime date) =>
    DateTime(date.year, date.month, date.day, 23, 59, 59);

DateTime? _lastAuditCursor(List<OTAudit> items, DateTime? fallback) {
  if (items.isEmpty) return fallback;
  final raw = items.last.time_created;
  return raw != null ? DateTime.tryParse(raw) ?? fallback : fallback;
}

List<OTAudit> _mergeAudits(List<OTAudit> existing, List<OTAudit> incoming) {
  final seen = <int>{for (final a in existing) a.id};
  return List<OTAudit>.unmodifiable([
    ...existing,
    for (final a in incoming)
      if (seen.add(a.id)) a,
  ]);
}

@Riverpod(retry: forumNoRetry)
class ForumReports extends _$ForumReports {
  static const int _pageSize = 10;
  int _generation = 0;

  @override
  Future<PagedState<OTReport, int>> build() => _fetchFirstPage();

  Future<PagedState<OTReport, int>> _fetchFirstPage() async {
    final items =
        await ForumRepository.getInstance().adminGetReports(0, _pageSize) ??
            const <OTReport>[];
    return PagedState<OTReport, int>(
      items: List<OTReport>.unmodifiable(items),
      cursor: items.length,
      hasMore: items.isNotEmpty,
    );
  }

  Future<void> loadMore() {
    final gen = _generation;
    return runLoadMore<OTReport, int>(
      readState: () => state,
      writeState: (next) => state = next,
      isActive: () => ref.mounted && gen == _generation,
      fetchNext: (current) async {
        final offset = current.cursor ?? current.items.length;
        final items = await ForumRepository.getInstance()
                .adminGetReports(offset, _pageSize) ??
            const <OTReport>[];
        return (
          items: items,
          nextCursor: offset + items.length,
          hasMore: items.isNotEmpty,
        );
      },
    );
  }

  Future<void> refresh() async {
    final fresh = await _fetchFirstPage();
    if (!ref.mounted) return;
    _generation++;
    state = AsyncData(fresh);
  }
}

@Riverpod(retry: forumNoRetry)
class ForumAudits extends _$ForumAudits {
  int _generation = 0;

  @override
  Future<PagedState<OTAudit, DateTime>> build(bool open, DateTime startDate) =>
      _fetchFirstPage(open, startDate);

  Future<PagedState<OTAudit, DateTime>> _fetchFirstPage(
      bool open, DateTime startDate) async {
    final items = await ForumRepository.getInstance().adminGetAuditFloors(
            startDate, open, Constant.POST_COUNT_PER_PAGE) ??
        const <OTAudit>[];
    return PagedState<OTAudit, DateTime>(
      items: List<OTAudit>.unmodifiable(items),
      cursor: _lastAuditCursor(items, null),
      hasMore: items.isNotEmpty,
    );
  }

  Future<void> loadMore() {
    final gen = _generation;
    return runLoadMore<OTAudit, DateTime>(
      readState: () => state,
      writeState: (next) => state = next,
      isActive: () => ref.mounted && gen == _generation,
      merge: _mergeAudits,
      fetchNext: (current) async {
        final items = await ForumRepository.getInstance().adminGetAuditFloors(
                current.cursor ?? startDate,
                open,
                Constant.POST_COUNT_PER_PAGE) ??
            const <OTAudit>[];
        return (
          items: items,
          nextCursor: _lastAuditCursor(items, current.cursor),
          hasMore: items.isNotEmpty,
        );
      },
    );
  }

  Future<void> refresh() async {
    final fresh = await _fetchFirstPage(open, startDate);
    if (!ref.mounted) return;
    _generation++;
    state = AsyncData(fresh);
  }

  /// Replaces [target] with its processed copy after an admin sensitivity mark.
  void markProcessed(OTAudit target) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(
      items: List<OTAudit>.unmodifiable([
        for (final item in current.items)
          if (item == target) item.processed() else item,
      ]),
    ));
  }
}

/// A list page showing the reports for administrators.
class BBSReportDetail extends HookConsumerWidget {
  final Map<String, dynamic>? arguments;

  const BBSReportDetail({super.key, this.arguments});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabIndex = useState<int>(1);

    return PlatformScaffold(
        material: (_, _) =>
            MaterialScaffoldData(resizeToAvoidBottomInset: false),
        cupertino: (_, _) =>
            CupertinoPageScaffoldData(resizeToAvoidBottomInset: false),
        iosContentPadding: false,
        iosContentBottomPadding: false,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: PlatformAppBarX(
            title: TopController(
          controller: PrimaryScrollController.of(context),
          child: Text(S.of(context).reports),
        )),
        body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: CupertinoSlidingSegmentedControl<int>(
                    onValueChanged: (int? value) {
                      tabIndex.value = value!;
                    },
                    groupValue: tabIndex.value,
                    children: ["Report", "Audit", "Audit (dealt)"]
                        .map((t) => Text(t))
                        .toList()
                        .asMap(),
                  ),
                ),
                Expanded(
                  child: LazyLoadIndexedStack(index: tabIndex.value, children: [
                    _buildReportPage(context, ref),
                    const AuditList(true),
                    const AuditList(false)
                  ]),
                ),
              ],
            )));
  }

  Widget _buildReportPage(BuildContext context, WidgetRef ref) {
    final reportsAsync = ref.watch(forumReportsProvider);
    return PagedListViewV2<OTReport>(
      asyncState: reportsAsync,
      withScrollbar: true,
      scrollController: PrimaryScrollController.of(context),
      onLoadMore: () => ref.read(forumReportsProvider.notifier).loadMore(),
      onRetryInitial: () => ref.invalidate(forumReportsProvider),
      onRefresh: () async {
        HapticFeedback.mediumImpact();
        try {
          await ref.read(forumReportsProvider.notifier).refresh();
        } catch (e, st) {
          if (context.mounted) {
            Noticing.showErrorDialog(context, e, trace: st);
          }
        }
      },
      itemBuilder: (context, index, item) =>
          _getReportListItems(context, ref, item),
      emptyWidget: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(S.of(context).no_data),
        ),
      ),
      endWidget: Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(S.of(context).end_reached),
        ),
      ),
    );
  }

  Future<void> _banReporter(BuildContext context, OTReport e) async {
    final result = await showPlatformDialog<(int, String)?>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _BanReporterDialog(reportId: e.report_id!);
      },
    );
    if (result == null || !context.mounted) return;

    final (days, reason) = result;
    try {
      final response = await ForumRepository.getInstance()
          .adminBanReporter(e.report_id!, days, reason);
      if (response != null && response < 300 && context.mounted) {
        Noticing.showModalNotice(context,
            message: S.of(context).operation_successful);
      }
    } catch (error, st) {
      if (context.mounted) {
        Noticing.showErrorDialog(context, error, trace: st);
      }
    }
  }

  List<Widget> _buildReportContextMenu(BuildContext pageContext,
          BuildContext menuContext, WidgetRef ref, OTReport e) =>
      [
        PlatformContextMenuItem(
          menuContext: menuContext,
          child: Text(S.of(pageContext).mark_as_dealt),
          onPressed: () async {
            int? result = await ForumRepository.getInstance()
                .adminSetReportDealt(e.report_id!);
            if (result != null && result < 300 && pageContext.mounted) {
              Noticing.showModalNotice(pageContext,
                  message: S.of(pageContext).operation_successful);
              await ref.read(forumReportsProvider.notifier).refresh();
            }
          },
        ),
        PlatformContextMenuItem(
          menuContext: menuContext,
          isDestructive: true,
          child: Text(S.of(pageContext).ban_reporter),
          onPressed: () => _banReporter(pageContext, e),
        ),
      ];

  Widget _getReportListItems(BuildContext context, WidgetRef ref, OTReport e) {
    void onLinkTap(String? url) {
      BrowserUtil.openUrl(url!, context);
    }

    void onImageTap(String? url, Object heroTag) {
      smartNavigatorPush(context, '/image/detail', arguments: {
        'preview_url': url,
        'hd_url':
            ForumRepository.getInstance().extractHighDefinitionImageUrl(url!),
        'hero_tag': heroTag
      });
    }

    return GestureDetector(
      onLongPress: () {
        showPlatformModalSheet(
            context: context,
            builder: (BuildContext cxt) => PlatformContextMenu(
                  actions: _buildReportContextMenu(context, cxt, ref, e),
                  cancelButton: CupertinoActionSheetAction(
                    child: Text(S.of(cxt).cancel),
                    onPressed: () => Navigator.of(cxt).pop(),
                  ),
                ));
      },
      child: Card(
        child: ListTile(
            dense: true,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                    alignment: Alignment.topLeft,
                    child: smartRender(
                        context, e.reason!, false,
                        onTapLink: onLinkTap, onTapImage: onImageTap)),
                const Divider(),
                Align(
                    alignment: Alignment.topLeft,
                    child: Text(e.floor?.content ?? "?", maxLines: 5)),
              ],
            ),
            subtitle: Column(children: [
              const SizedBox(
                height: 8,
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(
                  "#${e.hole_id} (##${e.floor?.floor_id})",
                  style: TextStyle(
                      color: Theme.of(context).hintColor, fontSize: 12),
                ),
                Text(
                  HumanDuration.tryFormat(
                      context, DateTime.parse(e.time_created!)),
                  style: TextStyle(
                      color: Theme.of(context).hintColor, fontSize: 12),
                ),
                GestureDetector(
                  child: Text(S.of(context).mark_as_dealt,
                      style: TextStyle(
                          color: Theme.of(context).hintColor, fontSize: 12)),
                  onTap: () async {
                    int? result = await ForumRepository.getInstance()
                        .adminSetReportDealt(e.report_id!);
                    if (result != null && result < 300 && context.mounted) {
                      Noticing.showModalNotice(context,
                          message: S.of(context).operation_successful);
                      await ref.read(forumReportsProvider.notifier).refresh();
                    }
                  },
                ),
              ]),
            ]),
            onTap: () async {
              ProgressFuture progressDialog = showProgressDialog(
                  loadingText: S.of(context).loading, context: context);
              try {
                final OTHole? post = await ForumRepository.getInstance()
                    .loadHoleById(e.hole_id!);
                if (!context.mounted) return;
                smartNavigatorPush(context, "/bbs/postDetail",
                    arguments: {"post": post!, "locate": e.floor});
              } catch (error, st) {
                if (context.mounted) {
                  Noticing.showErrorDialog(context, error, trace: st);
                }
              } finally {
                progressDialog.dismiss(showAnim: false);
              }
            }),
      ),
    );
  }
}

class AuditList extends HookConsumerWidget {
  final bool open;

  const AuditList(this.open, {super.key});

  Future<void> _selectDate(
      BuildContext context, ValueNotifier<DateTime> startDateTime) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: startDateTime.value,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      final normalized = _endOfDay(picked);
      if (normalized != startDateTime.value) {
        startDateTime.value = normalized;
      }
    }
  }

  List<Widget> _buildAuditContextMenu(BuildContext pageContext,
          BuildContext menuContext, OTAudit e, VoidCallback onProcessed) =>
      [
        PlatformContextMenuItem(
          menuContext: menuContext,
          child: const Text("标记为敏感"),
          onPressed: () async {
            int? result = await ForumRepository.getInstance()
                .adminSetAuditFloor(e.id, true);
            if (result != null && result < 300 && pageContext.mounted) {
              Noticing.showModalNotice(pageContext,
                  message: S.of(pageContext).operation_successful);
              onProcessed();
            }
          },
        ),
        PlatformContextMenuItem(
          menuContext: menuContext,
          child: const Text("标记为不敏感"),
          onPressed: () async {
            int? result = await ForumRepository.getInstance()
                .adminSetAuditFloor(e.id, false);
            if (result != null && result < 300 && pageContext.mounted) {
              Noticing.showModalNotice(pageContext,
                  message: S.of(pageContext).operation_successful);
              onProcessed();
            }
          },
        )
      ];

  String processStringForAudit(String content, String? detail) {
    if (detail == null) {
      return content;
    }
    // Workaround for flutter_markdown not supporting \n\n inside tags
    while (content.contains('\n\n')) {
      content = content.replaceAll('\n\n', '\n');
    }
    while (detail!.contains('\n\n')) {
      detail = detail.replaceAll('\n\n', '\n');
    }
    // New audit data with labels
    if (detail[0] == '{' && detail.contains('\n')) {
      final int sepLabelIndex = detail.indexOf('\n');
      final String detailContent = detail.substring(sepLabelIndex + 1);
      final int matchIndex = content.indexOf(detailContent);
      if (matchIndex != -1) {
        final String sensitiveLabel = detail.substring(0, sepLabelIndex);
        final String prefix = content.substring(0, matchIndex);
        final String suffix =
            content.substring(matchIndex + detailContent.length);
        return '<audit>$sensitiveLabel</audit>\n$prefix<audit>$detailContent</audit>$suffix';
      }
      // Old data without labels
    } else {
      final int matchIndex = content.indexOf(detail);
      if (matchIndex != -1) {
        final String prefix = content.substring(0, matchIndex);
        final String suffix = content.substring(matchIndex + detail.length);
        return '$prefix<audit>$detail</audit>$suffix';
      }
    }
    return '<audit>$detail</audit>\n$content';
  }

  Widget _getAuditFloorsListItems(
      BuildContext context, OTAudit e, VoidCallback onProcessed) {
    void onLinkTap(String? url) {
      BrowserUtil.openUrl(url!, context);
    }

    void onImageTap(String? url, Object heroTag) {
      smartNavigatorPush(context, '/image/detail', arguments: {
        'preview_url': url,
        'hd_url':
            ForumRepository.getInstance().extractHighDefinitionImageUrl(url!),
        'hero_tag': heroTag
      });
    }

    return GestureDetector(
      onLongPress: () {
        showPlatformModalSheet(
            context: context,
            builder: (BuildContext cxt) => PlatformContextMenu(
                  actions: _buildAuditContextMenu(context, cxt, e, onProcessed),
                  cancelButton: CupertinoActionSheetAction(
                    child: Text(S.of(cxt).cancel),
                    onPressed: () => Navigator.of(cxt).pop(),
                  ),
                ));
      },
      child: Card(
          child: ListTile(
              dense: true,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(
                      alignment: Alignment.topLeft,
                      child: smartRender(
                          context,
                          processStringForAudit(e.content, e.sensitive_detail),
                          false,
                          onTapLink: onLinkTap,
                          onTapImage: onImageTap)),
                  const Divider(),
                ],
              ),
              subtitle: Column(children: [
                const SizedBox(
                  height: 8,
                ),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "#${e.hole_id} (##${e.id})",
                        style: TextStyle(
                            color: Theme.of(context).hintColor, fontSize: 12),
                      ),
                      Text(
                        HumanDuration.tryFormat(
                            context, DateTime.parse(e.time_created!)),
                        style: TextStyle(
                            color: Theme.of(context).hintColor, fontSize: 12),
                      ),
                      if (e.is_actual_sensitive != null)
                        Text(
                          e.is_actual_sensitive!
                              ? "Sensitive"
                              : "Not Sensitive",
                          style: TextStyle(
                              color: Theme.of(context).hintColor, fontSize: 12),
                        )
                    ]),
              ]),
              onTap: () async {
                ProgressFuture progressDialog = showProgressDialog(
                    loadingText: S.of(context).loading, context: context);
                try {
                  final OTHole? post = await ForumRepository.getInstance()
                      .loadHoleById(e.hole_id);
                  final OTFloor? floor = await ForumRepository.getInstance()
                      .loadFloorById(e.id);
                  if (!context.mounted) return;
                  smartNavigatorPush(context, "/bbs/postDetail",
                      arguments: {"post": post!, "locate": floor!});
                } catch (error, st) {
                  if (context.mounted) {
                    Noticing.showErrorDialog(context, error, trace: st);
                  }
                } finally {
                  progressDialog.dismiss(showAnim: false);
                }
              })),
    );
  }

  Widget _getDatePicker(
      BuildContext context, ValueNotifier<DateTime> startDateTime) {
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      PlatformElevatedButton(
          onPressed: () => _selectDate(context, startDateTime),
          child: const Text("Select Date")),
      Text(DateFormat('yyyy-MM-dd').format(startDateTime.value))
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final startDateTime = useState<DateTime>(_endOfDay(DateTime.now()));
    final scrollController = useScrollController();
    final provider = forumAuditsProvider(open, startDateTime.value);
    final auditsAsync = ref.watch(provider);

    return PagedListViewV2<OTAudit>(
      asyncState: auditsAsync,
      withScrollbar: true,
      scrollController: scrollController,
      header: _getDatePicker(context, startDateTime),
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
      itemBuilder: (context, _, audit) => _getAuditFloorsListItems(
        context,
        audit,
        () => ref.read(provider.notifier).markProcessed(audit),
      ),
      emptyWidget: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(S.of(context).no_data),
        ),
      ),
      endWidget: Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(S.of(context).end_reached),
        ),
      ),
    );
  }
}

class _BanReporterDialog extends HookConsumerWidget {
  final int reportId;

  const _BanReporterDialog({required this.reportId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = useState<int>(1);
    final reasonController = useTextEditingController();

    return PlatformAlertDialog(
      title: Text(S.of(context).ban_reporter),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 20,
                      color: Theme.of(context).colorScheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      S.of(context).ban_reporter_tip,
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context)
                              .colorScheme
                              .onErrorContainer),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.remove),
                onPressed:
                    days.value > 1 ? () => days.value-- : null,
              ),
              Text(
                S.of(context).ban_reporter_days(days.value),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              IconButton(
                icon: const Icon(Icons.add),
                onPressed:
                    days.value < 10000 ? () => days.value++ : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          PlatformTextField(
            controller: reasonController,
            hintText: S.of(context).ban_reporter_reason_hint,
            maxLines: 2,
          ),
        ],
      ),
      actions: [
        PlatformDialogAction(
          cupertino: (_, _) =>
              CupertinoDialogActionData(isDefaultAction: true),
          child: PlatformText(S.of(context).cancel),
          onPressed: () => Navigator.pop(context, null),
        ),
        PlatformDialogAction(
          cupertino: (_, _) =>
              CupertinoDialogActionData(isDestructiveAction: true),
          material: (_, _) => MaterialDialogActionData(
              style: ButtonStyle(
                  foregroundColor:
                      WidgetStateProperty.all<Color>(Colors.red))),
          child: PlatformText(S.of(context).confirm),
          onPressed: () =>
              Navigator.pop(context, (days.value, reasonController.text)),
        ),
      ],
    );
  }
}
