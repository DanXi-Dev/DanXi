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
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/danke/course_review.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/danke/curriculum_board_repository.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/danke/course_list_widget.dart';
import 'package:dan_xi/widget/danke/course_search_bar.dart';
import 'package:dan_xi/widget/danke/random_review_widgets.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/future_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:provider/provider.dart';

class DankeSubPage extends PlatformSubpage<DankeSubPage> {
  @override
  DankeSubPageState createState() => DankeSubPageState();

  const DankeSubPage({super.key});

  @override
  bool get prominentHarmonyTitle => true;

  @override
  Create<Widget> get title => (cxt) => Text(S.of(cxt).curriculum);

  @override
  void onFirstShownAsHomepage(BuildContext parentContext) {
    if (PlatformX.isHarmonyOS) return;
    // Add watermark when first shown as homepage
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Watermark.addWatermark(parentContext);
    });
  }

  @override
  void onViewStateChanged(BuildContext parentContext, SubpageViewState state) {
    super.onViewStateChanged(parentContext, state);
    if (PlatformX.isHarmonyOS) return;
    switch (state) {
      case SubpageViewState.VISIBLE:
        // Subpage is always mounted even if it is invisible.
        // Monitoring within State lifecycle methods like `initState` and `dispose` isn't effective.
        // So we have to count on the onViewStateChanged hook to add/remove watermark.
        Watermark.addWatermark(parentContext);
        break;
      case SubpageViewState.INVISIBLE:
        Watermark.remove();
        break;
    }
  }
}

class DankeSubPageState extends PlatformSubpageState<DankeSubPage> {
  // When searching is idle, show random reviews
  bool idle = true;
  String searchText = '';
  final _searchKey = GlobalKey<CourseSearchBarState>();
  CourseReview? _randomReview;
  Future<CourseReview?>? _spotlight;

  Future<void> _nextReview() async {
    if (PlatformX.isHarmonyOS) {
      final request = _loadRandomReview(forceRefetch: true);
      setState(() => _spotlight = request);
      await request.then<void>((_) {}, onError: (Object _) {});
      return;
    }
    await _loadRandomReview(forceRefetch: true);
    if (mounted) setState(() {});
  }

  FileImage? _backgroundImage;
  final GlobalKey<DanxiRefreshState> indicatorKey =
      GlobalKey<DanxiRefreshState>();

  @override
  Widget buildPage(BuildContext context) {
    _backgroundImage = SettingsProvider.getInstance().backgroundImage;
    return Container(
      // padding top
      decoration: _backgroundImage == null
          ? null
          : BoxDecoration(
              image:
                  DecorationImage(image: _backgroundImage!, fit: BoxFit.cover)),
      child: DanxiRefresh(
          key: indicatorKey,
          edgeOffset: PlatformX.isHarmonyOS ? HarmonyScrollInsets.topOf(context) : MediaQuery.paddingOf(context).top,
          color: Theme.of(context).colorScheme.secondary,
          backgroundColor: DialogTheme.of(context).backgroundColor,
          onRefresh: () async {
            if (!PlatformX.isHarmonyOS) HapticFeedback.mediumImpact();
            await _nextReview();
          },
          child: PlatformX.isHarmonyOS ? _buildPageContent(context) : Column(children: [
            _search(), Expanded(child: _buildPageContent(context)),
          ])),
    );
  }

  Widget _search() => CourseSearchBar(key: _searchKey, onSearch: (text) {
    if (text != searchText) setState(() { idle = text.isEmpty; searchText = text; });
  });

  Future<CourseReview?> _loadRandomReview({bool forceRefetch = false}) async {
    if (!context.read<ForumProvider>().isUserInitialized) {
      await ForumRepository.getInstance().initializeUser();
    }

    if (forceRefetch) {
      _randomReview =
          await CurriculumBoardRepository.getInstance().getRandomReview();
    } else {
      _randomReview ??=
          await CurriculumBoardRepository.getInstance().getRandomReview();
    }

    return _randomReview;
  }

  Widget _buildPageContent(BuildContext context) {
    return idle
        ? ListView(physics: const AlwaysScrollableScrollPhysics(),
          padding: PlatformX.isHarmonyOS ? EdgeInsets.only(top: HarmonyScrollInsets.topOf(context), bottom: MediaQuery.paddingOf(context).bottom + 12) : null,
          children: [
            if (PlatformX.isHarmonyOS) _search(),
            if (PlatformX.isHarmonyOS)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
                child: HarmonySectionHeading(S.of(context).harmony_review_spotlight,
                  action: TextButton.icon(onPressed: _nextReview,
                    icon: const Icon(Icons.refresh_rounded, size: 17), label: Text(S.of(context).harmony_another_review)))),
            FutureWidget<CourseReview?>(
                future: PlatformX.isHarmonyOS ? (_spotlight ??= _loadRandomReview()) : _loadRandomReview(),
                successBuilder: (context, snapshot) => RandomReviewWidgets(
                    review: snapshot.data!,
                    onTap: () async => await smartNavigatorPush(
                            context, "/danke/courseDetail", arguments: {
                          "group_id": snapshot.data!.groupId,
                          "locate": snapshot.data
                        })),
                errorBuilder: (BuildContext context,
                    AsyncSnapshot<CourseReview?> snapshot) {
                  if (snapshot.error is NotLoginError) {
                    return Column(children: [
                      Text(S.of(context).require_login),
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: PlatformElevatedButton(
                          onPressed: () async {
                            await smartNavigatorPush(context, "/bbs/login",
                                arguments: {
                                  "info": StateProvider.personInfo.value
                                });
                            _spotlight = null;
                            onLogin();
                          },
                          child: Text(S.of(context).login),
                        ),
                      ),
                    ]);
                  } else {
                    return ErrorPageWidget.buildWidget(context, snapshot.error,
                        stackTrace: snapshot.stackTrace,
                        onTap: () => setState(() => _spotlight = null));
                  }
                },
                loadingBuilder: Center(
                  child: DanxiLoading(),
                ))
          ])
        : CourseListWidget(searchKeyword: searchText, header: PlatformX.isHarmonyOS ? _search : null,
            padding: PlatformX.isHarmonyOS ? EdgeInsets.only(top: HarmonyScrollInsets.topOf(context), bottom: MediaQuery.paddingOf(context).bottom + 12) : null);
  }
}
