import 'lc_models.dart';

/// Undo/redo for page edits, kept in memory only: it is gone when the app
/// closes, steps older than [maxAge] are dropped, and each page keeps at most
/// [depth] steps. Typing is grouped: a pause of [group] or a change in the
/// page's blocks (added, deleted, moved, retyped) starts a new step.
class LcHistory {
  LcHistory({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const depth = 9;
  static const maxAge = Duration(hours: 3);
  static const group = Duration(milliseconds: 900);
  static const _pages = 20;

  final DateTime Function() _clock;
  final _stacks = <String, _Stack>{};

  _Stack _of(String page) {
    final s = _stacks.remove(page) ?? _Stack();
    _stacks[page] = s; // most recent last
    while (_stacks.length > _pages) {
      _stacks.remove(_stacks.keys.first);
    }
    return s;
  }

  void _expire(_Stack s) {
    final cutoff = _clock().subtract(maxAge);
    s.undo.removeWhere((e) => e.at.isBefore(cutoff));
    s.redo.removeWhere((e) => e.at.isBefore(cutoff));
  }

  /// Records that the page is about to change from [before] to [after].
  void record(LcPageDoc before, LcPageDoc after) {
    if (identical(before, after)) return;
    final s = _of(before.page);
    final now = _clock();
    final structural = !_sameShape(before, after);
    final typingOn = !structural && s.last != null && now.difference(s.last!) < group && s.undo.isNotEmpty && !s.lastStructural;
    s.last = now;
    s.lastStructural = structural;
    s.redo.clear();
    if (typingOn) return; // same step as the typing before it
    s.undo.add(_Entry(before, now));
    if (s.undo.length > depth) s.undo.removeAt(0);
    _expire(s);
  }

  bool canUndo(String page) {
    final s = _stacks[page];
    if (s == null) return false;
    _expire(s);
    return s.undo.isNotEmpty;
  }

  bool canRedo(String page) {
    final s = _stacks[page];
    if (s == null) return false;
    _expire(s);
    return s.redo.isNotEmpty;
  }

  /// The page as it was before the last step, or null.
  LcPageDoc? undo(LcPageDoc current) {
    final s = _of(current.page);
    _expire(s);
    if (s.undo.isEmpty) return null;
    final back = s.undo.removeLast();
    s.redo.add(_Entry(current, _clock()));
    s.last = null;
    return back.doc;
  }

  /// The page as it was before the last undo, or null.
  LcPageDoc? redo(LcPageDoc current) {
    final s = _of(current.page);
    _expire(s);
    if (s.redo.isEmpty) return null;
    final forward = s.redo.removeLast();
    s.undo.add(_Entry(current, _clock()));
    if (s.undo.length > depth) s.undo.removeAt(0);
    s.last = null;
    return forward.doc;
  }

  void forget(String page) => _stacks.remove(page);
  void clear() => _stacks.clear();

  static bool _sameShape(LcPageDoc a, LcPageDoc b) {
    if (a.blocks.length != b.blocks.length) return false;
    for (var i = 0; i < a.blocks.length; i++) {
      final x = a.blocks[i], y = b.blocks[i];
      if (x.id != y.id || x.type != y.type || x.style != y.style || x.indent != y.indent) return false;
    }
    return true;
  }
}

class _Stack {
  final undo = <_Entry>[];
  final redo = <_Entry>[];
  DateTime? last;
  bool lastStructural = false;
}

class _Entry {
  _Entry(this.doc, this.at);
  final LcPageDoc doc;
  final DateTime at;
}
