import 'dart:async';

import 'package:flutter/material.dart';
import 'package:learncraft/ui/icons/lc_icons.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'palette.dart';
import 'tokens.dart';

/// Lists longer than this collapse (docs/DESIGN.md §8.1).
const collapseAfter = 4;

/// A labelled list that collapses when it gets long (docs/DESIGN.md §8.1).
///
/// The header (label · count + chevron) toggles it. Collapsed, it shows the
/// first [preview] items and a "Show all N" row; short lists show
/// everything with no chevron.
class CollapsibleList extends StatefulWidget {
  const CollapsibleList({super.key, required this.label, required this.children, this.preview = 2, this.threshold = collapseAfter, this.empty, this.initiallyOpen = false, this.showCount = true});
  final String label;

  /// Adds the item count ("· 12", "Show all 12"); off when the label
  /// already says how many (e.g. rows include day headings).
  final bool showCount;
  final List<Widget> children;

  /// Items still visible while collapsed.
  final int preview;

  /// Collapsible only above this many items.
  final int threshold;

  /// Shown when there are no items.
  final Widget? empty;
  final bool initiallyOpen;
  @override
  State<CollapsibleList> createState() => _CollapsibleListState();
}

class _CollapsibleListState extends State<CollapsibleList> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = widget.children;
    final collapsible = items.length > widget.threshold;
    final shown = !collapsible || _open ? items : items.take(widget.preview).toList();
    void toggle() {
      Haptic.select();
      setState(() => _open = !_open);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: collapsible,
          expanded: collapsible ? _open : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(K.rChip),
            onTap: collapsible ? toggle : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: K.s6),
              child: Row(
                children: [
                  Expanded(child: SectionLabel(items.isEmpty || !widget.showCount ? widget.label : '${widget.label} · ${items.length}', padding: EdgeInsets.zero)),
                  if (collapsible)
                    AnimatedRotation(
                      turns: _open ? .5 : 0,
                      duration: K.state,
                      curve: K.ease,
                      child: Icon(LcIcons.chevronDown, color: p.mute),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: K.s6),
        if (items.isEmpty && widget.empty != null) widget.empty!,
        AnimatedSize(
          duration: K.state,
          curve: K.ease,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...shown,
              if (collapsible)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: toggle,
                    icon: Icon(_open ? LcIcons.chevronUp : LcIcons.chevronDown),
                    label: Text(
                      _open
                          ? 'Show less'
                          : widget.showCount
                          ? 'Show all ${items.length}'
                          : 'Show all',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Visible feedback while a list changes (docs/DESIGN.md §8.2): the list fades
/// out, a pill says what is happening ("Adding note…"), then the list fades
/// back in with the change. Pair with a Dewdrop when it finishes.
class ActivitySwap extends StatelessWidget {
  const ActivitySwap({super.key, required this.activity, required this.child, this.gradient});

  /// What is happening, or null when idle.
  final String? activity;
  final Widget child;
  final List<Color>? gradient;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final g = gradient ?? p.highlight;
    final label = activity;
    return AnimatedSwitcher(
      duration: K.state,
      switchInCurve: K.ease,
      switchOutCurve: K.ease,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(sizeFactor: animation, alignment: Alignment.topCenter, child: child),
      ),
      child: label == null ? KeyedSubtree(key: const ValueKey('content'), child: child) : ActivityPill(label, key: ValueKey(label), gradient: g),
    );
  }
}

/// The status pill [ActivitySwap] shows ("Adding task…"); usable on its own
/// where a list is a sliver.
class ActivityPill extends StatelessWidget {
  const ActivityPill(this.label, {super.key, this.gradient});
  final String label;
  final List<Color>? gradient;
  @override
  Widget build(BuildContext context) {
    final g = gradient ?? context.palette.highlight;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: K.s22),
      child: Center(
        child: Semantics(
          liveRegion: true,
          label: label,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: K.s18, vertical: K.s12),
            decoration: BoxDecoration(gradient: K.grad(g), borderRadius: BorderRadius.circular(40), boxShadow: K.glow(g)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Palette.on(g[1]))),
                const SizedBox(width: K.s12),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(color: Palette.on(g[1]), fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hold a card to delete it (docs/DESIGN.md §8.3): a long press lays "Cancel" and
/// "Delete" over the card itself. Tapping elsewhere, Cancel, or a few
/// seconds of nothing puts it back. Only one card is armed at a time.
class HoldToDelete extends StatefulWidget {
  const HoldToDelete({
    super.key,
    required this.child,
    required this.onDelete,
    this.what = 'item',
    this.action = 'Delete',
    this.cancelLabel = 'Cancel',
    this.destructive,
    this.radius = K.rTile,
    this.enabled = true,
  });
  final Widget child;

  /// Runs the delete; the list's activity pill and Dewdrop follow (§8.2).
  final Future<void> Function() onDelete;

  /// For screen readers: "Delete task".
  final String what;

  /// The button's word: "Delete", or "Remove" when nothing is destroyed.
  final String action;

  /// Translated words for the buttons (Arabic screens); [destructive]
  /// picks the delete icon when [action] isn't the English "Delete".
  final String cancelLabel;
  final bool? destructive;
  final double radius;
  final bool enabled;
  @override
  State<HoldToDelete> createState() => _HoldToDeleteState();
}

class _HoldToDeleteState extends State<HoldToDelete> {
  static final _armed = ValueNotifier<Object?>(null);
  final _token = Object();
  final _cancelFocus = FocusNode(debugLabel: 'hold-to-delete cancel');
  Timer? _timeout;
  bool _busy = false;

  bool get _isArmed => _armed.value == _token;

  @override
  void initState() {
    super.initState();
    _armed.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _arm() {
    Haptic.primary();
    _armed.value = _token;
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 6), _disarm);
    // Keyboard users land on Cancel; Esc puts the card back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isArmed) _cancelFocus.requestFocus();
    });
  }

  void _disarm() {
    _timeout?.cancel();
    if (_isArmed && !_busy) _armed.value = null;
  }

  Future<void> _delete() async {
    _timeout?.cancel();
    setState(() => _busy = true);
    try {
      await widget.onDelete();
    } finally {
      if (_isArmed) _armed.value = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _cancelFocus.dispose();
    _armed.removeListener(_changed);
    if (_isArmed) _armed.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final p = context.palette;
    final armed = _isArmed;
    return CallbackShortcuts(
      bindings: {if (armed) const SingleActivator(LogicalKeyboardKey.escape): _disarm},
      child: TapRegion(
        onTapOutside: armed ? (_) => _disarm() : null,
        child: Semantics(
          customSemanticsActions: {CustomSemanticsAction(label: '${widget.action} ${widget.what}'): _arm},
          child: GestureDetector(
            onLongPress: armed ? null : _arm,
            // Right-click on the web / a laptop does the same (§8.4).
            onSecondaryTap: armed ? null : _arm,
            child: Stack(
              children: [
                widget.child,
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !armed,
                    child: AnimatedOpacity(
                      opacity: armed ? 1 : 0,
                      duration: K.press,
                      curve: K.ease,
                      child: Container(
                        decoration: BoxDecoration(color: p.surface.withAlpha(235), borderRadius: BorderRadius.circular(widget.radius)),
                        padding: const EdgeInsets.symmetric(horizontal: K.s14),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(focusNode: _cancelFocus, onPressed: _busy ? null : _disarm, child: Text(widget.cancelLabel)),
                              const SizedBox(width: K.s12),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: p.error[1], foregroundColor: Palette.on(p.error[1])),
                                onPressed: _busy ? null : _delete,
                                icon: _busy
                                    ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.on(p.error[1])))
                                    : Icon(widget.destructive ?? widget.action == 'Delete' ? LcIcons.delete : Icons.remove_circle_outline_rounded),
                                label: Text(widget.action),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
