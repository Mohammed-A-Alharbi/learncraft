import 'dart:async';

/// Feedback for adds and deletes (docs/DESIGN.md §8.2), shared by every service:
/// while something is added or deleted, the affected list shows what is
/// happening ("Adding task…"), and a Dewdrop confirms when it's done.

/// Labels of work in progress, by key (a service, a list). A label stays up
/// for at least [minimum] so instant (offline) saves still read as "something
/// happened"; the work's result is returned as soon as it finishes.
class ActivityState {
  ActivityState(this._onChange, {this.minimum = const Duration(milliseconds: 900)});
  final void Function() _onChange;
  final Duration minimum;
  final _labels = <String, String>{};
  final _timers = <String, Timer>{};
  bool _disposed = false;

  String? of(String key) => _labels[key];

  Future<T> run<T>(String key, String label, Future<T> Function() work) async {
    final started = DateTime.now();
    _timers.remove(key)?.cancel();
    _set(key, label);
    try {
      return await work();
    } finally {
      final left = minimum - DateTime.now().difference(started);
      if (left > Duration.zero && !_disposed) {
        _timers[key] = Timer(left, () {
          _timers.remove(key);
          _set(key, null);
        });
      } else {
        _set(key, null);
      }
    }
  }

  void _set(String key, String? label) {
    if (_disposed) return;
    if (label == null) {
      _labels.remove(key);
    } else {
      _labels[key] = label;
    }
    _onChange();
  }

  void dispose() {
    _disposed = true;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }
}

/// Something was added or deleted. The app shell turns each into a Dewdrop.
class ActivityDone {
  const ActivityDone({required this.added, required this.what});
  final bool added;

  /// What changed, e.g. "task", "note".
  final String what;
}

abstract final class ActivityBus {
  static final _done = StreamController<ActivityDone>.broadcast();
  static Stream<ActivityDone> get done => _done.stream;
  static void report(ActivityDone event) => _done.add(event);
}
