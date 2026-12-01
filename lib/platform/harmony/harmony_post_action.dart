import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:flutter/material.dart';

class HarmonyPostAction extends StatefulWidget {
  const HarmonyPostAction({
    super.key,
    required this.label,
    required this.selectedLabel,
    required this.symbol,
    this.selectedSymbol,
    this.successMessage,
    required this.load,
    required this.save,
    this.count,
  });
  final String label, selectedLabel;
  final HarmonySymbols symbol;
  final HarmonySymbols? selectedSymbol;
  final String? successMessage;
  final int? count;
  final Future<bool> Function() load;
  final Future<void> Function(bool) save;

  @override
  State<HarmonyPostAction> createState() => _HarmonyPostActionState();
}

class _HarmonyPostActionState extends State<HarmonyPostAction> {
  bool? _selected;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final selected = await widget.load();
      if (mounted) setState(() => _selected = selected);
    } catch (_) {
      // The button can retry loading its own membership.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final previous = _selected;
    if (previous == null) {
      await _load();
      return;
    }
    try {
      await widget.save(!previous);
      if (!mounted) return;
      setState(() => _selected = !previous);
      if (!previous && widget.successMessage != null) {
        await Noticing.showNotice(context, widget.successMessage!);
      }
    } catch (error, stack) {
      if (mounted) Noticing.showErrorDialog(context, error, trace: stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected == true;
    final retry = _selected == null && !_busy;
    final label = retry
        ? S.of(context).retry
        : selected
        ? widget.selectedLabel
        : widget.label;
    return Semantics(
      toggled: _selected,
      value: widget.count?.toString(),
      child: HarmonyRoundButton(
        symbol: selected
            ? widget.selectedSymbol ?? widget.symbol
            : widget.symbol,
        tooltip: retry ? '${widget.label} · $label' : label,
        emphasized: selected,
        onPressed: _busy ? null : _activate,
      ),
    );
  }
}
