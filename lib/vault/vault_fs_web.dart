import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'vault_fs.dart';

// ---------------------------------------------------------------------------
// IndexedDB: browser storage vaults and the remembered folder handle.
// ---------------------------------------------------------------------------

const _dbName = 'learncraft';
const _filesStore = 'files';
const _handlesStore = 'handles';

Future<web.IDBDatabase>? _db;

Future<web.IDBDatabase> _openDb() => _db ??= () {
  final done = Completer<web.IDBDatabase>();
  final request = web.window.indexedDB.open(_dbName, 1);
  request.onupgradeneeded = ((web.Event _) {
    final db = request.result as web.IDBDatabase;
    if (!db.objectStoreNames.contains(_filesStore)) db.createObjectStore(_filesStore);
    if (!db.objectStoreNames.contains(_handlesStore)) db.createObjectStore(_handlesStore);
  }).toJS;
  request.onsuccess = ((web.Event _) => done.complete(request.result as web.IDBDatabase)).toJS;
  request.onerror = ((web.Event _) => done.completeError(StateError('Browser storage is not available.'))).toJS;
  return done.future;
}();

Future<JSAny?> _await(web.IDBRequest request) {
  final done = Completer<JSAny?>();
  request.onsuccess = ((web.Event _) => done.complete(request.result)).toJS;
  request.onerror = ((web.Event _) => done.completeError(StateError('Browser storage failed.'))).toJS;
  return done.future;
}

Future<web.IDBObjectStore> _store(String name, {bool write = false}) async {
  final db = await _openDb();
  return db.transaction(name.toJS, write ? 'readwrite' : 'readonly').objectStore(name);
}

/// The folder handle remembered for [key] (null when none).
Future<JSObject?> loadHandle(String key) async {
  try {
    final value = await _await((await _store(_handlesStore)).get(key.toJS));
    return value.isA<JSObject>() ? value as JSObject : null;
  } catch (_) {
    return null;
  }
}

Future<void> saveHandle(String key, JSObject? handle) async {
  final store = await _store(_handlesStore, write: true);
  await _await(handle == null ? store.delete(key.toJS) : store.put(handle, key.toJS));
}

/// A vault kept in the browser's storage (IndexedDB), for browsers without
/// folder access. Its files exist only in this browser profile.
class WebStorageVaultFs extends VaultFs {
  WebStorageVaultFs._(this.name, this._keys);
  final String name;
  final Set<String> _keys;

  static Future<WebStorageVaultFs> open(String name) async {
    final store = await _store(_filesStore);
    final prefix = '$name|';
    final range = web.IDBKeyRange.bound(prefix.toJS, '$prefix￿'.toJS);
    final keys = await _await(store.getAllKeys(range));
    final set = <String>{for (final k in (keys as JSArray<JSString>).toDart) k.toDart.substring(prefix.length)};
    return WebStorageVaultFs._(name, set);
  }

  String _key(String path) => '$name|$path';

  @override
  String get label => '$name (browser storage)';
  @override
  String? get nativePath => null;

  @override
  Future<Uint8List?> readBytes(String path) async {
    if (!_keys.contains(path)) return null;
    final value = await _await((await _store(_filesStore)).get(_key(path).toJS));
    if (value == null || !value.isA<JSUint8Array>()) return null;
    return (value as JSUint8Array).toDart;
  }

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    final store = await _store(_filesStore, write: true);
    await _await(store.put(bytes.toJS, _key(path).toJS));
    _keys.add(path);
  }

  @override
  Future<void> delete(String path) async {
    final gone = [
      for (final k in _keys)
        if (k == path || k.startsWith('$path/')) k,
    ];
    if (gone.isEmpty) return;
    final store = await _store(_filesStore, write: true);
    for (final k in gone) {
      await _await(store.delete(_key(k).toJS));
      _keys.remove(k);
    }
  }

  @override
  Future<bool> exists(String path) async => _keys.contains(path) || _keys.any((k) => k.startsWith('$path/'));

  @override
  Future<List<VaultEntry>> list(String dir) async {
    final prefix = dir.isEmpty ? '' : '$dir/';
    final names = <String, bool>{};
    for (final k in _keys) {
      if (!k.startsWith(prefix)) continue;
      final rest = k.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash < 0) {
        names.putIfAbsent(rest, () => false);
      } else {
        names[rest.substring(0, slash)] = true;
      }
    }
    return [for (final e in names.entries) VaultEntry(e.key, isDir: e.value)];
  }

  /// Names of the browser storage vaults in this browser.
  static Future<List<String>> names() async {
    try {
      final keys = await _await((await _store(_filesStore)).getAllKeys());
      return {
        for (final k in (keys as JSArray<JSString>).toDart)
          if (k.toDart.endsWith('|learncraft.json')) k.toDart.split('|').first,
      }.toList()..sort();
    } catch (_) {
      return const [];
    }
  }
}

// ---------------------------------------------------------------------------
// File System Access API: a real folder, chosen in Chrome or Edge.
// ---------------------------------------------------------------------------

extension type _DirHandle(JSObject _) implements JSObject {
  external String get name;
  external JSPromise<_FileHandle> getFileHandle(String name, [JSObject? options]);
  external JSPromise<_DirHandle> getDirectoryHandle(String name, [JSObject? options]);
  external JSPromise<JSAny?> removeEntry(String name, [JSObject? options]);
  external JSPromise<JSString> queryPermission([JSObject? descriptor]);
  external JSPromise<JSString> requestPermission([JSObject? descriptor]);
  external JSObject values();
}

extension type _FileHandle(JSObject _) implements JSObject {
  external JSPromise<web.File> getFile();
  external JSPromise<_Writable> createWritable([JSObject? options]);
}

extension type _Writable(JSObject _) implements JSObject {
  external JSPromise<JSAny?> write(JSAny data);
  external JSPromise<JSAny?> close();
}

extension type _IterResult(JSObject _) implements JSObject {
  external bool get done;
  external JSObject? get value;
}

/// Whether this browser can open a real folder.
bool get webFolderSupported => web.window.has('showDirectoryPicker');

JSObject _opts(Map<String, Object> values) {
  final o = JSObject();
  for (final e in values.entries) {
    final v = e.value;
    o[e.key] = switch (v) {
      final bool b => b.toJS,
      final String s => s.toJS,
      _ => null,
    };
  }
  return o;
}

/// Asks the user for a folder. Null when they cancel.
Future<JSObject?> pickWebFolder() async {
  try {
    final promise = web.window.callMethod<JSPromise<JSObject>>('showDirectoryPicker'.toJS, _opts({'mode': 'readwrite', 'id': 'learncraft-vault'}));
    return await promise.toDart;
  } catch (_) {
    return null;
  }
}

/// Whether the app may still write to [handle] without asking. When it
/// can't, [requestWebFolderAccess] must be called from a button press.
Future<bool> webFolderAccessGranted(JSObject handle) async {
  try {
    final state = await _DirHandle(handle).queryPermission(_opts({'mode': 'readwrite'})).toDart;
    return state.toDart == 'granted';
  } catch (_) {
    return false;
  }
}

Future<bool> requestWebFolderAccess(JSObject handle) async {
  try {
    final state = await _DirHandle(handle).requestPermission(_opts({'mode': 'readwrite'})).toDart;
    return state.toDart == 'granted';
  } catch (_) {
    return false;
  }
}

String webFolderName(JSObject handle) => _DirHandle(handle).name;

class WebFolderVaultFs extends VaultFs {
  WebFolderVaultFs(JSObject handle) : _root = _DirHandle(handle);
  final _DirHandle _root;

  @override
  String get label => '${_root.name} (folder)';
  @override
  String? get nativePath => null;

  Future<_DirHandle?> _dir(List<String> parts, {bool create = false}) async {
    var dir = _root;
    for (final part in parts) {
      if (part.isEmpty) continue;
      try {
        dir = await dir.getDirectoryHandle(part, _opts({'create': create})).toDart;
      } catch (_) {
        return null;
      }
    }
    return dir;
  }

  (List<String>, String) _split(String path) {
    final parts = path.split('/');
    return (parts.sublist(0, parts.length - 1), parts.last);
  }

  @override
  Future<Uint8List?> readBytes(String path) async {
    final (dirs, name) = _split(path);
    final dir = await _dir(dirs);
    if (dir == null) return null;
    try {
      final handle = await dir.getFileHandle(name).toDart;
      final file = await handle.getFile().toDart;
      final buffer = await file.arrayBuffer().toDart;
      return buffer.toDart.asUint8List();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    final (dirs, name) = _split(path);
    final dir = await _dir(dirs, create: true);
    if (dir == null) throw StateError('Could not open the folder for $path.');
    final handle = await dir.getFileHandle(name, _opts({'create': true})).toDart;
    // The browser writes to a temporary copy and swaps it in on close.
    final writable = await handle.createWritable().toDart;
    await writable.write(bytes.toJS).toDart;
    await writable.close().toDart;
  }

  @override
  Future<void> delete(String path) async {
    final (dirs, name) = _split(path);
    final dir = await _dir(dirs);
    if (dir == null) return;
    try {
      await dir.removeEntry(name, _opts({'recursive': true})).toDart;
    } catch (_) {
      // Already gone.
    }
  }

  @override
  Future<bool> exists(String path) async {
    final (dirs, name) = _split(path);
    final dir = await _dir(dirs);
    if (dir == null) return false;
    return (await list(dirs.join('/'))).any((e) => e.name == name);
  }

  @override
  Future<List<VaultEntry>> list(String dir) async {
    final handle = await _dir(dir.isEmpty ? const [] : dir.split('/'));
    if (handle == null) return const [];
    final out = <VaultEntry>[];
    final iterator = handle.values();
    while (true) {
      final step = _IterResult(await iterator.callMethod<JSPromise<JSObject>>('next'.toJS).toDart);
      if (step.done) break;
      final entry = step.value;
      if (entry == null) continue;
      final name = (entry['name'] as JSString).toDart;
      final kind = (entry['kind'] as JSString).toDart;
      if (name.endsWith('.crswap')) continue; // Chrome's in-progress copies
      out.add(VaultEntry(name, isDir: kind == 'directory'));
    }
    return out;
  }
}
