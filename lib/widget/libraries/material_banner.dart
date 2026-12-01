/*
 *     Copyright (C) 2022  DanXi-Dev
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

import 'package:dan_xi/util/platform_universal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

/// An implementation of [Banner](https://material.io/components/banners).
class SlimMaterialBanner extends StatelessWidget {
  final Widget? icon;
  final String title;
  final String? actionName;
  final VoidCallback? onTapAction;
  final VoidCallback? onDismissed;
  final bool dismissible;

  const SlimMaterialBanner(
      {super.key,
      this.icon,
      required this.title,
      this.actionName,
      this.onTapAction,
      this.dismissible = false,
      this.onDismissed})
      : assert(!dismissible || key != null);

  @override
  Widget build(BuildContext context) {
    Widget body = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null)
            Padding(
                padding: const EdgeInsets.only(right: 16),
                child: SizedBox(width: 32, height: 32, child: icon)),
          Expanded(child: Text(title)),
          if (actionName != null)
            Padding(
                padding: const EdgeInsets.only(left: 8),
                child: PlatformTextButton(
                    onPressed: onTapAction, child: Text(actionName!)))
        ],
      ),
    );
    if (PlatformX.isHarmonyOS) {
      final theme = Theme.of(context);
      body = Material(color: theme.cardColor, borderRadius: BorderRadius.circular(16), clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTapAction, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            if (icon != null) SizedBox(width: 32, child: IconTheme(data: IconThemeData(size: 20,
              color: theme.colorScheme.primary), child: icon!)),
            const SizedBox(width: 6), Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium)),
            if (onTapAction != null) ...[const SizedBox(width: 4),
              if (actionName?.isNotEmpty == true) Flexible(child: Text(actionName!, maxLines: 1,
                overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary))),
              const Icon(Icons.chevron_right_rounded, size: 16)],
          ]))));
      body = Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2), child: body);
    } else if (PlatformX.isCupertino(context)) {
      body = Card(child: body);
    } else {
      body = Container(
        color: Theme.of(context).colorScheme.surface,
        child: body,
      );
    }
    if (dismissible) {
      return Dismissible(
        key: key ?? UniqueKey(),
        child: body,
        onDismissed: (_) => onDismissed?.call(),
      );
    } else {
      return body;
    }
  }
}
