/*
 *     Copyright (C) 2026  DanXi-Dev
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

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

/// Immutable local filter query supporting plain substring and regex matching.
class PostFilterQuery {
  final String keyword;
  final String _lowerKeyword;
  final bool useRegex;
  final RegExp? _regex;
  final bool isInvalidRegex;

  const PostFilterQuery._({
    required this.keyword,
    required String lowerKeyword,
    required this.useRegex,
    required RegExp? regex,
    required this.isInvalidRegex,
  }) : _lowerKeyword = lowerKeyword,
       _regex = regex;

  const PostFilterQuery.empty()
    : keyword = '',
      _lowerKeyword = '',
      useRegex = false,
      _regex = null,
      isInvalidRegex = false;

  factory PostFilterQuery({String keyword = '', bool useRegex = false}) {
    if (!useRegex || keyword.isEmpty) {
      return PostFilterQuery._(
        keyword: keyword,
        lowerKeyword: keyword.toLowerCase(),
        useRegex: useRegex,
        regex: null,
        isInvalidRegex: false,
      );
    }
    try {
      return PostFilterQuery._(
        keyword: keyword,
        lowerKeyword: '',
        useRegex: true,
        regex: RegExp(keyword, caseSensitive: false),
        isInvalidRegex: false,
      );
    } on FormatException {
      return PostFilterQuery._(
        keyword: keyword,
        lowerKeyword: '',
        useRegex: true,
        regex: null,
        isInvalidRegex: true,
      );
    }
  }

  bool get isEmpty => keyword.isEmpty;

  bool get isActive => keyword.isNotEmpty && !isInvalidRegex;

  bool _matchesText(String? text) {
    if (!isActive) return true;
    final content = text ?? '';
    if (_regex != null) return _regex.hasMatch(content);
    return content.toLowerCase().contains(_lowerKeyword);
  }

  bool matchesHole(OTHole hole) {
    if (!isActive) return true;
    if (_matchesText(hole.floors?.first_floor?.filteredContent)) return true;
    if (hole.hole_id != null && _matchesText('#${hole.hole_id}')) return true;
    if (hole.tags != null) {
      for (final tag in hole.tags!) {
        if (_matchesText(tag.name)) return true;
      }
    }
    return false;
  }

  bool matchesFloor(OTFloor floor) {
    if (!isActive) return true;
    if (_matchesText(floor.filteredContent)) return true;
    if (_matchesText(floor.anonyname)) return true;
    if (floor.floor_id != null && _matchesText('##${floor.floor_id}')) {
      return true;
    }
    return false;
  }
}

/// Compact local search bar with optional regex toggle.
class PostFilterBar extends StatefulWidget {
  final PostFilterQuery query;
  final ValueChanged<PostFilterQuery> onChanged;
  final VoidCallback onClose;
  final bool isLoading;
  final bool topSafeArea;

  const PostFilterBar({
    super.key,
    required this.query,
    required this.onChanged,
    required this.onClose,
    this.isLoading = false,
    this.topSafeArea = false,
  });

  @override
  State<PostFilterBar> createState() => _PostFilterBarState();
}

class _PostFilterBarState extends State<PostFilterBar> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query.keyword,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _emit({String? keyword, bool? useRegex}) {
    widget.onChanged(
      PostFilterQuery(
        keyword: keyword ?? _controller.text,
        useRegex: useRegex ?? widget.query.useRegex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool invalid = widget.query.isInvalidRegex;
    final bool useRegex = widget.query.useRegex;

    final Widget bar = Material(
      color: theme.scaffoldBackgroundColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: PlatformTextField(
                    controller: _controller,
                    autofocus: true,
                    hintText: S.of(context).search,
                    onChanged: (value) => _emit(keyword: value),
                    material: (_, _) => MaterialTextFieldData(
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        border: const OutlineInputBorder(),
                        enabledBorder: invalid
                            ? OutlineInputBorder(
                                borderSide: BorderSide(
                                  color: theme.colorScheme.error,
                                ),
                              )
                            : null,
                        focusedBorder: invalid
                            ? OutlineInputBorder(
                                borderSide: BorderSide(
                                  color: theme.colorScheme.error,
                                  width: 2,
                                ),
                              )
                            : null,
                      ),
                    ),
                    cupertino: (_, _) => CupertinoTextFieldData(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: invalid
                              ? theme.colorScheme.error
                              : CupertinoColors.systemGrey4.resolveFrom(
                                  context,
                                ),
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                PlatformIconButton(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  onPressed: () => _emit(useRegex: !useRegex),
                  icon: Text(
                    '.*',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      color: invalid
                          ? theme.colorScheme.error
                          : useRegex
                          ? theme.colorScheme.primary
                          : theme.hintColor,
                    ),
                  ),
                ),
                PlatformIconButton(
                  padding: EdgeInsets.zero,
                  onPressed: widget.onClose,
                  icon: Icon(
                    PlatformX.isMaterial(context)
                        ? Icons.close
                        : CupertinoIcons.clear,
                  ),
                ),
              ],
            ),
          ),
          if (widget.isLoading) const LinearProgressIndicator(minHeight: 2),
          const Divider(height: 1),
        ],
      ),
    );

    if (!widget.topSafeArea) return bar;
    return SafeArea(bottom: false, child: bar);
  }
}

/// AppBar button that opens or closes a [PostFilterBar] backed by [query].
class PostFilterToggleButton extends StatelessWidget {
  final ValueNotifier<PostFilterQuery?> query;

  const PostFilterToggleButton({super.key, required this.query});

  @override
  Widget build(BuildContext context) {
    final isOpen = query.value != null;
    return PlatformIconButton(
      padding: EdgeInsets.zero,
      icon: Icon(
        PlatformX.isMaterial(context)
            ? (isOpen ? Icons.search_off : Icons.search)
            : (isOpen ? CupertinoIcons.xmark_circle : CupertinoIcons.search),
      ),
      onPressed: () =>
          query.value = isOpen ? null : const PostFilterQuery.empty(),
    );
  }
}

/// Wraps [child] with a collapsible [PostFilterBar] driven by [query].
///
/// The bar is shown whenever [query] holds a non-null [PostFilterQuery];
/// closing it resets [query] back to `null`.
class PostFilterBody extends StatelessWidget {
  final ValueNotifier<PostFilterQuery?> query;
  final bool isLoading;
  final Widget child;

  const PostFilterBody({
    super.key,
    required this.query,
    this.isLoading = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final active = query.value;
    final removeTop = active != null && PlatformX.isCupertino(context);
    return Column(
      children: [
        if (active != null)
          PostFilterBar(
            query: active,
            onChanged: (next) => query.value = next,
            onClose: () => query.value = null,
            isLoading: isLoading,
            topSafeArea: PlatformX.isCupertino(context),
          ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: removeTop,
            child: child,
          ),
        ),
      ],
    );
  }
}
