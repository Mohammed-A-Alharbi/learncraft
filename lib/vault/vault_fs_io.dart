import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'vault_fs.dart';

/// A vault in a real folder. Writes go to `<file>.part` and are renamed
/// into place, so a crash never leaves half a file. On Windows and macOS the
/// folder is watched: edits made by other programs or by a sync tool
/// (OneDrive, Dropbox, Syncthing, git) are picked up while the app runs.
class IoVaultFs extends VaultFs {
  IoVaultFs(this.root, {bool watch = false}) {
    if (watch && FileSystemEntity.isWatchSupported) _watch();
  }
  final String root;

  @override
  String get label => root;
  @override
  String? get nativePath => root;

  File _file(String path) => File(p.joinAll([root, ...path.split('/')]));
  Directory _dir(String path) => Directory(path.isEmpty ? root : p.joinAll([root, ...path.split('/')]));

  /// Paths this app wrote moments ago: their watch events are our own.
  final Map<String, DateTime> _ownWrites = {};
  final _changes = StreamController<String>.broadcast();
  StreamSubscription<FileSystemEvent>? _watcher;

  void _own(String path) {
    final now = DateTime.now();
    _ownWrites[path] = now;
    _ownWrites.removeWhere((_, t) => now.difference(t) > const Duration(seconds: 5));
  }

  void _watch() {
    try {
      _watcher = Directory(root).watch(recursive: true).listen((event) {
        final rel = p.relative(event.path, from: root).replaceAll(r'\', '/');
        if (rel.startsWith('..') || rel.endsWith('.part')) return;
        final own = _ownWrites[rel];
        if (own != null && DateTime.now().difference(own) < const Duration(seconds: 3)) return;
        _changes.add(rel);
      }, onError: (_) {});
    } catch (_) {
      // Watching is a bonus; the app works without it.
    }
  }

  @override
  Stream<String> get externalChanges => _changes.stream;

  @override
  Future<Uint8List?> readBytes(String path) async {
    final f = _file(path);
    try {
      return await f.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    final f = _file(path);
    _own(path);
    await f.parent.create(recursive: true);
    final temp = File('${f.path}.part');
    await temp.writeAsBytes(bytes, flush: true);
    try {
      await temp.rename(f.path);
    } on FileSystemException {
      // Windows can refuse to replace a file another program holds open
      // for a moment; write in place instead.
      await f.writeAsBytes(bytes, flush: true);
      try {
        await temp.delete();
      } catch (_) {}
    }
    _own(path);
  }

  @override
  Future<void> delete(String path) async {
    _own(path);
    final type = await FileSystemEntity.type(_file(path).path);
    try {
      if (type == FileSystemEntityType.directory) {
        await _dir(path).delete(recursive: true);
      } else if (type != FileSystemEntityType.notFound) {
        await _file(path).delete();
      }
    } on FileSystemException {
      // Already gone.
    }
  }

  @override
  Future<bool> exists(String path) async => await FileSystemEntity.type(_file(path).path) != FileSystemEntityType.notFound;

  @override
  Future<List<VaultEntry>> list(String dir) async {
    final d = _dir(dir);
    if (!await d.exists()) return const [];
    final out = <VaultEntry>[];
    await for (final e in d.list(followLinks: false)) {
      final name = p.basename(e.path);
      if (name.endsWith('.part')) continue;
      out.add(VaultEntry(name, isDir: e is Directory));
    }
    return out;
  }

  @override
  Future<void> close() async {
    await _watcher?.cancel();
    await _changes.close();
  }
}
