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

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter/material.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:material_color_generator/material_color_generator.dart';

/// A dialog allowing user to choose a swatch color from the list [Constant.TAG_COLOR_LIST].
class SwatchPickerDialog extends StatefulWidget {
  final int initialSelectedColor;

  const SwatchPickerDialog({super.key, required this.initialSelectedColor});

  @override
  State<SwatchPickerDialog> createState() => _SwatchPickerDialogState();
}

class _SwatchPickerDialogState extends State<SwatchPickerDialog> {
  // To create [currentSelected] and [finalSelected] is a temporary solution to a curious bug.
  late MaterialColor _currentSelected;
  late MaterialColor _finalSelected;

  @override
  void initState() {
    super.initState();
    _currentSelected =
        generateMaterialColor(color: Color(widget.initialSelectedColor));
    _finalSelected = _currentSelected;
  }

  void onColorChanged(Color color) {
    _currentSelected = generateMaterialColor(color: color);
  }

  void onWheel(_) {
    setState(() => _finalSelected = _currentSelected);
  }

  @override
  Widget build(BuildContext context) {
    if (PlatformX.isHarmonyOS) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        HarmonySheetHeader(title: S.of(context).theme_color, close: () => Navigator.of(context).pop(),
          confirm: () => Navigator.of(context).pop(_finalSelected), confirmLabel: MaterialLocalizations.of(context).saveButtonLabel),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12), children: [
          Wrap(spacing: 5, runSpacing: 5, children: [for (final name in Constant.TAG_COLOR_LIST)
            Builder(builder: (c) {
              final color = Constant.getColorFromString(name);
              final selected = color.toARGB32() == _finalSelected.toARGB32();
              return Semantics(selected: selected, button: true, label: '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                child: InkWell(customBorder: const CircleBorder(), onTap: () => setState(() => _finalSelected = _currentSelected = color),
                  child: Padding(padding: const EdgeInsets.all(5), child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                    child: SizedBox.square(dimension: 36, child: selected ? Center(child: HarmonyGlyph(HarmonySymbols.check,
                      size: 19, color: color.computeLuminance() > .4 ? Colors.black : Colors.white)) : null)))));
            })]),
          const SizedBox(height: 20),
          Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 280),
            child: AspectRatio(aspectRatio: 1, child: ColorWheelPicker(color: _finalSelected,
              onChanged: onColorChanged, onWheel: onWheel, shouldUpdate: true, wheelSquarePadding: 8)))),
        ])),
      ]);
    }
    return PlatformAlertDialog(
      title: ListTile(
        title: Text(S.of(context).theme_color),
        subtitle: Text(S.of(context).theme_color_description_detail),
      ),
      actions: [
        PlatformDialogAction(
            child: Text(S.of(context).ok),
            onPressed: () => Navigator.pop(context, _finalSelected)),
        PlatformDialogAction(
            child: Text(S.of(context).cancel),
            onPressed: () => Navigator.pop(context, null))
      ],
      content: Column(
        children: [
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: Constant.TAG_COLOR_LIST
                    .map((e) => GestureDetector(
                          onTap: () => setState(() =>
                              _finalSelected = Constant.getColorFromString(e)),
                          child: CircleAvatar(
                            backgroundColor: Constant.getColorFromString(e),
                            child:
                                _finalSelected == Constant.getColorFromString(e)
                                    ? const Icon(Icons.done)
                                    : null,
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: ColorWheelPicker(
              color: _finalSelected,
              onChanged: onColorChanged,
              onWheel: onWheel,
              shouldUpdate: true,
              wheelSquarePadding: 8.0,
            ),
          )
        ],
      ),
    );
  }
}
