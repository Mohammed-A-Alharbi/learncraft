import 'package:flutter/material.dart';

import '../../ui/design/design.dart';

/// A small choice chip: outlined when off, filled with ink when on.
class SoftPill extends StatelessWidget {
  const SoftPill({super.key, required this.label, required this.tooltip, this.selected = false, this.icon, this.onTap, this.onLongPress, this.gradient});
  final String label, tooltip;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap, onLongPress;
  final List<Color>? gradient;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = selected ? p.onInk : p.ink;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        onLongPress: onLongPress,
        label: tooltip,
        selected: selected,
        radius: K.rChip,
        child: AnimatedContainer(
          duration: K.state,
          curve: K.ease,
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? p.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(K.rChip),
            border: Border.all(color: selected ? p.ink : p.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 15, color: selected ? fg : p.mute), const SizedBox(width: K.s6)],
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w500, fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
