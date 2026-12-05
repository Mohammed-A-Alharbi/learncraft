import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/design/design.dart';
import 'lc_text.dart';

/// A LearnCraft keyboard shortcut you can change in Settings.
class LcKey {
  const LcKey(this.id, this.label, this.group, this.key, {this.ctrl = false, this.shift = false, this.alt = false});
  final String id, label, group;
  final LogicalKeyboardKey key;
  final bool ctrl, shift, alt;
  SingleActivator get activator => SingleActivator(key, control: ctrl, shift: shift, alt: alt);
}

/// Every changeable shortcut, with its default.
const lcKeyDefs = <LcKey>[
  // Formatting the selected text (or what you type next).
  LcKey('bold', 'Bold', 'Format', LogicalKeyboardKey.keyB, ctrl: true),
  LcKey('italic', 'Italic', 'Format', LogicalKeyboardKey.keyI, ctrl: true),
  LcKey('underline', 'Underline', 'Format', LogicalKeyboardKey.keyU, ctrl: true),
  LcKey('strike', 'Strikethrough', 'Format', LogicalKeyboardKey.keyX, ctrl: true, shift: true),
  LcKey('highlight', 'Highlight', 'Format', LogicalKeyboardKey.keyH, ctrl: true),
  LcKey('code', 'Inline code', 'Format', LogicalKeyboardKey.keyM, ctrl: true),
  LcKey('link', 'Link (web address)', 'Format', LogicalKeyboardKey.keyL, ctrl: true),
  LcKey('pagelink', 'Link to a page [[ ]]', 'Format', LogicalKeyboardKey.keyL, ctrl: true, shift: true),
  // The block you are on.
  LcKey('h1', 'Heading 1', 'Block', LogicalKeyboardKey.digit1, ctrl: true, alt: true),
  LcKey('h2', 'Heading 2', 'Block', LogicalKeyboardKey.digit2, ctrl: true, alt: true),
  LcKey('h3', 'Heading 3', 'Block', LogicalKeyboardKey.digit3, ctrl: true, alt: true),
  LcKey('paragraph', 'Normal text', 'Block', LogicalKeyboardKey.digit0, ctrl: true, alt: true),
  LcKey('bullet', 'Bullet list', 'Block', LogicalKeyboardKey.digit8, ctrl: true, shift: true),
  LcKey('numbered', 'Numbered list', 'Block', LogicalKeyboardKey.digit7, ctrl: true, shift: true),
  LcKey('equation', 'Insert equation', 'Block', LogicalKeyboardKey.keyE, ctrl: true),
  LcKey('codeblock', 'Insert code block', 'Block', LogicalKeyboardKey.backquote, ctrl: true),
  LcKey('table', 'Insert table', 'Block', LogicalKeyboardKey.keyT, ctrl: true, alt: true),
  // Page.
  LcKey('undo', 'Undo', 'Page', LogicalKeyboardKey.keyZ, ctrl: true),
  LcKey('redo', 'Redo', 'Page', LogicalKeyboardKey.keyY, ctrl: true),
  LcKey('recall', 'Recall first', 'Page', LogicalKeyboardKey.keyR, ctrl: true, shift: true),
  LcKey('toolbar', 'Show or hide the toolbar', 'Page', LogicalKeyboardKey.backslash, ctrl: true, shift: true),
  // Moving around.
  LcKey('search', 'Search / go to', 'Go', LogicalKeyboardKey.keyK, ctrl: true),
  LcKey('newpage', 'New page', 'Go', LogicalKeyboardKey.keyN, ctrl: true),
  LcKey('back', 'Back', 'Go', LogicalKeyboardKey.arrowLeft, alt: true),
  LcKey('forward', 'Forward', 'Go', LogicalKeyboardKey.arrowRight, alt: true),
  LcKey('focus', 'Focus mode (full screen)', 'Go', LogicalKeyboardKey.f11),
  LcKey('bigger', 'Bigger text', 'Go', LogicalKeyboardKey.equal, ctrl: true),
  LcKey('smaller', 'Smaller text', 'Go', LogicalKeyboardKey.minus, ctrl: true),
  LcKey('textsize', 'Normal text size', 'Go', LogicalKeyboardKey.digit0, ctrl: true),
  LcKey('keys', 'Show these shortcuts', 'Go', LogicalKeyboardKey.space, ctrl: true),
  LcKey('apphome', 'Switch vault', 'Go', LogicalKeyboardKey.backslash, ctrl: true),
];

/// Keys that always work the same way (shown in the list, not changeable).
const lcFixedKeys = <(String, String)>[
  ('Enter', 'New block · next field · save in pop-ups'),
  ('Shift+Enter', 'New line in the same block'),
  ('Tab / Shift+Tab', 'Indent / outdent (next / previous cell in tables)'),
  ('[[', 'Link to a page (closes itself, lists pages)'),
  ('/', 'Insert any block or plugin'),
  ('Ctrl+V on selected text', 'Pasting a web address makes the text a link'),
  ('Ctrl+Shift+Z', 'Redo'),
  ('Esc', 'Stop editing · leave focus mode · close pop-ups'),
];

/// The key itself, whatever Shift or the keyboard layout turns it into
/// (Shift+7 arrives as "&" on some layouts): what shortcuts compare.
final _base = <PhysicalKeyboardKey, LogicalKeyboardKey>{
  PhysicalKeyboardKey.keyA: LogicalKeyboardKey.keyA,
  PhysicalKeyboardKey.keyB: LogicalKeyboardKey.keyB,
  PhysicalKeyboardKey.keyC: LogicalKeyboardKey.keyC,
  PhysicalKeyboardKey.keyD: LogicalKeyboardKey.keyD,
  PhysicalKeyboardKey.keyE: LogicalKeyboardKey.keyE,
  PhysicalKeyboardKey.keyF: LogicalKeyboardKey.keyF,
  PhysicalKeyboardKey.keyG: LogicalKeyboardKey.keyG,
  PhysicalKeyboardKey.keyH: LogicalKeyboardKey.keyH,
  PhysicalKeyboardKey.keyI: LogicalKeyboardKey.keyI,
  PhysicalKeyboardKey.keyJ: LogicalKeyboardKey.keyJ,
  PhysicalKeyboardKey.keyK: LogicalKeyboardKey.keyK,
  PhysicalKeyboardKey.keyL: LogicalKeyboardKey.keyL,
  PhysicalKeyboardKey.keyM: LogicalKeyboardKey.keyM,
  PhysicalKeyboardKey.keyN: LogicalKeyboardKey.keyN,
  PhysicalKeyboardKey.keyO: LogicalKeyboardKey.keyO,
  PhysicalKeyboardKey.keyP: LogicalKeyboardKey.keyP,
  PhysicalKeyboardKey.keyQ: LogicalKeyboardKey.keyQ,
  PhysicalKeyboardKey.keyR: LogicalKeyboardKey.keyR,
  PhysicalKeyboardKey.keyS: LogicalKeyboardKey.keyS,
  PhysicalKeyboardKey.keyT: LogicalKeyboardKey.keyT,
  PhysicalKeyboardKey.keyU: LogicalKeyboardKey.keyU,
  PhysicalKeyboardKey.keyV: LogicalKeyboardKey.keyV,
  PhysicalKeyboardKey.keyW: LogicalKeyboardKey.keyW,
  PhysicalKeyboardKey.keyX: LogicalKeyboardKey.keyX,
  PhysicalKeyboardKey.keyY: LogicalKeyboardKey.keyY,
  PhysicalKeyboardKey.keyZ: LogicalKeyboardKey.keyZ,
  PhysicalKeyboardKey.digit0: LogicalKeyboardKey.digit0,
  PhysicalKeyboardKey.digit1: LogicalKeyboardKey.digit1,
  PhysicalKeyboardKey.digit2: LogicalKeyboardKey.digit2,
  PhysicalKeyboardKey.digit3: LogicalKeyboardKey.digit3,
  PhysicalKeyboardKey.digit4: LogicalKeyboardKey.digit4,
  PhysicalKeyboardKey.digit5: LogicalKeyboardKey.digit5,
  PhysicalKeyboardKey.digit6: LogicalKeyboardKey.digit6,
  PhysicalKeyboardKey.digit7: LogicalKeyboardKey.digit7,
  PhysicalKeyboardKey.digit8: LogicalKeyboardKey.digit8,
  PhysicalKeyboardKey.digit9: LogicalKeyboardKey.digit9,
  PhysicalKeyboardKey.backslash: LogicalKeyboardKey.backslash,
  PhysicalKeyboardKey.minus: LogicalKeyboardKey.minus,
  PhysicalKeyboardKey.equal: LogicalKeyboardKey.equal,
  PhysicalKeyboardKey.backquote: LogicalKeyboardKey.backquote,
  PhysicalKeyboardKey.bracketLeft: LogicalKeyboardKey.bracketLeft,
  PhysicalKeyboardKey.bracketRight: LogicalKeyboardKey.bracketRight,
  PhysicalKeyboardKey.semicolon: LogicalKeyboardKey.semicolon,
  PhysicalKeyboardKey.quote: LogicalKeyboardKey.quote,
  PhysicalKeyboardKey.comma: LogicalKeyboardKey.comma,
  PhysicalKeyboardKey.period: LogicalKeyboardKey.period,
  PhysicalKeyboardKey.slash: LogicalKeyboardKey.slash,
  PhysicalKeyboardKey.space: LogicalKeyboardKey.space,
};

LogicalKeyboardKey lcBaseKey(KeyEvent e) => _base[e.physicalKey] ?? e.logicalKey;

/// Combinations that keep their usual meaning everywhere.
const _reserved = <(LogicalKeyboardKey, bool, bool, bool, String)>[
  // key, ctrl, shift, alt, what it does
  (LogicalKeyboardKey.keyC, true, false, false, 'Copy'),
  (LogicalKeyboardKey.keyV, true, false, false, 'Paste'),
  (LogicalKeyboardKey.keyX, true, false, false, 'Cut'),
  (LogicalKeyboardKey.keyA, true, false, false, 'Select all'),
  (LogicalKeyboardKey.keyZ, true, true, false, 'Redo'),
  (LogicalKeyboardKey.keyC, true, true, false, 'Make a card'),
  (LogicalKeyboardKey.tab, false, false, false, 'Indent'),
  (LogicalKeyboardKey.enter, false, false, false, 'New block'),
];

/// Your shortcuts: the defaults with your changes (saved on this PC).
class LcKeys {
  LcKeys._(this._custom);
  static const _pref = 'lc.keys';
  static LcKeys _current = LcKeys._(const {});

  /// Bumped when shortcuts change, so key bindings rebuild.
  static final changed = ValueNotifier(0);

  final Map<String, SingleActivator> _custom;
  static LcKeys get current => _current;

  static void load(SharedPreferences prefs) {
    final raw = prefs.getString(_pref);
    final custom = <String, SingleActivator>{};
    if (raw != null) {
      try {
        for (final e in (jsonDecode(raw) as Map).entries) {
          final a = decode('${e.value}');
          if (a != null) custom['${e.key}'] = a;
        }
      } catch (_) {}
    }
    _current = LcKeys._(custom);
  }

  static Future<void> set(SharedPreferences prefs, String id, SingleActivator? activator) async {
    final custom = {..._current._custom};
    if (activator == null) {
      custom.remove(id);
    } else {
      custom[id] = activator;
    }
    _current = LcKeys._(custom);
    await prefs.setString(_pref, jsonEncode({for (final e in custom.entries) e.key: encode(e.value)}));
    changed.value++;
  }

  static Future<void> resetAll(SharedPreferences prefs) async {
    _current = LcKeys._(const {});
    await prefs.remove(_pref);
    changed.value++;
  }

  SingleActivator of(String id) => _custom[id] ?? lcKeyDefs.firstWhere((k) => k.id == id).activator;
  bool isCustom(String id) => _custom.containsKey(id);

  /// Bindings for [actions] (id → what it does).
  Map<ShortcutActivator, VoidCallback> bind(Map<String, VoidCallback> actions) => {for (final e in actions.entries) of(e.key): e.value};

  /// "Ctrl+B" for a tooltip.
  String label(String id) => describe(of(id));

  static String describe(SingleActivator a) => [if (a.control) 'Ctrl', if (a.alt) 'Alt', if (a.shift) 'Shift', _keyName(a.trigger)].join('+');

  static String _keyName(LogicalKeyboardKey k) => switch (k) {
    LogicalKeyboardKey.space => 'Space',
    LogicalKeyboardKey.backquote => '`',
    LogicalKeyboardKey.backslash => '\\',
    LogicalKeyboardKey.equal => '=',
    LogicalKeyboardKey.minus => '-',
    LogicalKeyboardKey.arrowLeft => '←',
    LogicalKeyboardKey.arrowRight => '→',
    LogicalKeyboardKey.arrowUp => '↑',
    LogicalKeyboardKey.arrowDown => '↓',
    _ => k.keyLabel.isEmpty ? (k.debugName ?? '?') : k.keyLabel.toUpperCase(),
  };

  static String encode(SingleActivator a) => '${a.control ? 'c' : ''}${a.alt ? 'a' : ''}${a.shift ? 's' : ''}:${a.trigger.keyId}';

  static SingleActivator? decode(String s) {
    final i = s.indexOf(':');
    if (i < 0) return null;
    final key = LogicalKeyboardKey.findKeyByKeyId(int.tryParse(s.substring(i + 1)) ?? -1);
    if (key == null) return null;
    final mods = s.substring(0, i);
    return SingleActivator(key, control: mods.contains('c'), alt: mods.contains('a'), shift: mods.contains('s'));
  }

  static bool _same(SingleActivator x, SingleActivator y) => x.trigger == y.trigger && x.control == y.control && x.alt == y.alt && x.shift == y.shift;

  /// Why [a] can't be used for [id] (another shortcut, a key with a fixed
  /// meaning, or a plain key you'd type), or null when it's free.
  String? clash(String id, SingleActivator a) {
    for (final k in lcKeyDefs) {
      if (k.id == id) continue;
      if (_same(of(k.id), a)) return k.label;
    }
    for (final (key, ctrl, shift, alt, what) in _reserved) {
      if (_same(SingleActivator(key, control: ctrl, shift: shift, alt: alt), a)) return what;
    }
    final fKey = a.trigger.keyLabel.startsWith('F') && a.trigger.keyLabel.length > 1;
    if (!a.control && !a.alt && !fKey) return 'typing (add Ctrl or Alt)';
    return null;
  }

  /// Does [e] press shortcut [id]? (By the key itself, so Shift and the
  /// keyboard layout don't matter.)
  bool pressed(String id, KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final a = of(id);
    final hw = HardwareKeyboard.instance;
    return lcBaseKey(e) == a.trigger && hw.isControlPressed == a.control && hw.isShiftPressed == a.shift && hw.isAltPressed == a.alt;
  }

  /// The first of [ids] that [e] presses.
  String? match(Iterable<String> ids, KeyEvent e) => ids.where((id) => pressed(id, e)).firstOrNull;
}

/// A key cap ("Ctrl" "B").
class LcKeyCaps extends StatelessWidget {
  const LcKeyCaps(this.text, {super.key, this.dim = false});
  final String text;
  final bool dim;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final parts = text.split('+');
    return Wrap(
      spacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, part) in parts.indexed) ...[
          if (i > 0) Text('+', style: TextStyle(color: p.mute, fontSize: 11)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: p.line),
              boxShadow: [BoxShadow(color: p.line, offset: const Offset(0, 1.5))],
            ),
            child: Text(
              part,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: dim ? p.mute : p.ink, fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas']),
            ),
          ),
        ],
      ],
    );
  }
}

/// Ctrl+Space: every shortcut at a glance; Space, Esc or a click closes it.
Future<void> lcShowKeys(BuildContext context) {
  final t = LcText.read(context);
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .35),
    builder: (context) {
      final p = context.palette;
      final keys = LcKeys.current;
      final groups = <String, List<LcKey>>{};
      for (final k in lcKeyDefs) {
        (groups[k.group] ??= []).add(k);
      }
      Widget row(String label, String keysText, {bool dim = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(t(label), style: TextStyle(color: p.ink, fontSize: 13)),
            ),
            LcKeyCaps(keysText, dim: dim),
          ],
        ),
      );
      Widget column(String title, List<Widget> rows) => SizedBox(
        width: 300,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4, top: 10),
              child: Text(
                t(title).toUpperCase(),
                style: TextStyle(color: p.mute, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6),
              ),
            ),
            ...rows,
          ],
        ),
      );
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.space): () => Navigator.pop(context), keys.of('keys'): () => Navigator.pop(context)},
        child: Focus(
          autofocus: true,
          child: Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rCard)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680, maxHeight: 640),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(K.s22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.keyboard_outlined, color: p.ink),
                        const SizedBox(width: K.s12),
                        Expanded(
                          child: Text(
                            t('Keyboard shortcuts'),
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.ink),
                          ),
                        ),
                        Text(t('Space to close · change them in Settings'), style: TextStyle(color: p.mute, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: K.s6),
                    Wrap(
                      spacing: K.s32,
                      children: [
                        for (final g in groups.entries) column(g.key, [for (final k in g.value) row(k.label, keys.label(k.id))]),
                        column('Always', [for (final (k, what) in lcFixedKeys) row(what, k, dim: true)]),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Settings: every shortcut, click one to set new keys.
class LcKeySettings extends StatelessWidget {
  const LcKeySettings({super.key, required this.prefs});
  final SharedPreferences prefs;

  Future<void> _record(BuildContext context, LcKey k) async {
    final t = LcText.read(context);
    final picked = await showDialog<SingleActivator>(
      context: context,
      builder: (context) {
        final p = context.palette;
        return Focus(
          autofocus: true,
          onKeyEvent: (node, e) {
            if (e is! KeyDownEvent) return KeyEventResult.handled;
            final key = e.logicalKey;
            final mods = {
              LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlRight, LogicalKeyboardKey.shiftLeft, //
              LogicalKeyboardKey.shiftRight, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight,
              LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight,
            };
            if (mods.contains(key)) return KeyEventResult.handled;
            final hw = HardwareKeyboard.instance;
            if (key == LogicalKeyboardKey.escape && !hw.isControlPressed) {
              Navigator.pop(context);
              return KeyEventResult.handled;
            }
            Navigator.pop(context, SingleActivator(lcBaseKey(e), control: hw.isControlPressed, shift: hw.isShiftPressed, alt: hw.isAltPressed));
            return KeyEventResult.handled;
          },
          child: AlertDialog(
            backgroundColor: p.surface,
            title: Text(t('New keys for "{k}"', {'k': t(k.label)})),
            content: Text(t('Press the keys now (for example Ctrl+Shift+B). Esc cancels.'), style: TextStyle(color: p.mute)),
          ),
        );
      },
    );
    if (picked == null || !context.mounted) return;
    final clash = LcKeys.current.clash(k.id, picked);
    if (clash != null) {
      Dewdrop.show(context, kind: DewKind.error, icon: LcIcons.error, semantics: t('{keys} is taken: "{k}". Pick another.', {'keys': LcKeys.describe(picked), 'k': t(clash)}));
      return;
    }
    await LcKeys.set(prefs, k.id, picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    return ValueListenableBuilder<int>(
      valueListenable: LcKeys.changed,
      builder: (context, _, _) {
        final keys = LcKeys.current;
        String? group;
        return Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final k in lcKeyDefs) ...[
                if (k.group != group) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: K.s12, bottom: 2),
                    child: Text(
                      t(group = k.group).toUpperCase(),
                      style: TextStyle(color: p.mute, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6),
                    ),
                  ),
                ],
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _record(context, k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(t(k.label), style: TextStyle(color: p.ink)),
                        ),
                        LcKeyCaps(keys.label(k.id)),
                        SizedBox(
                          width: 36,
                          child: keys.isCustom(k.id)
                              ? IconButton(
                                  tooltip: t('Back to {k}', {'k': LcKeys.describe(k.activator)}),
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(LcIcons.undo, size: 16, color: p.mute),
                                  onPressed: () => LcKeys.set(prefs, k.id, null),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: K.s12),
              Wrap(
                spacing: K.s12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(onPressed: () => LcKeys.resetAll(prefs), icon: const Icon(Icons.restart_alt_rounded, size: 18), label: Text(t('Reset all'))),
                  Text(t('Click a shortcut to change it. Ctrl+Space shows them all while you work.'), style: TextStyle(color: p.mute, fontSize: 12.5)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
