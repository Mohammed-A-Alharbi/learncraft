import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// One entry of a vault folder.
class VaultEntry {
  const VaultEntry(this.name, {this.isDir = false});
  final String name;
  final bool isDir;
}

/// The folder a vault lives in. Every path is relative to the vault and
/// uses `/` (e.g. `pages/abc.json`), whatever the platform.
///
/// Implementations:
/// * `IoVaultFs` – a real folder (Windows, Android, iPad, macOS, Linux).
/// * `WebFolderVaultFs` – a folder opened through the browser's folder
///   access (Chrome, Edge).
/// * `WebStorageVaultFs` – browser storage, where folder access isn't
///   available (Firefox, Safari).
/// * `MemoryVaultFs` – tests.
abstract class VaultFs {
  /// What to show the user: a folder path or a name.
  String get label;

  /// The folder on disk, when there is one (not on the web). Features that
  /// hand the folder to other programs (Claude Code, opening a file in its
  /// app) need it.
  String? get nativePath;

  Future<Uint8List?> readBytes(String path);

  /// Writes the whole file. Implementations write a temporary file and
  /// rename it where they can, so a crash never leaves half a file.
  Future<void> writeBytes(String path, Uint8List bytes);
  Future<void> delete(String path);
  Future<bool> exists(String path);

  /// Entries directly inside [dir] ('' = the vault itself). A missing
  /// folder lists as empty.
  Future<List<VaultEntry>> list(String dir);

  /// Paths changed by something other than this app (another program, a
  /// sync tool), when the platform can tell. May never emit.
  Stream<String> get externalChanges => const Stream.empty();

  Future<void> close() async {}

  Future<String?> readText(String path) async {
    final bytes = await readBytes(path);
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  Future<void> writeText(String path, String text) => writeBytes(path, Uint8List.fromList(utf8.encode(text)));

  Future<Map<String, dynamic>?> readJson(String path) async {
    final text = await readText(path);
    if (text == null) return null;
    try {
      final value = jsonDecode(text);
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } catch (_) {
      return null; // A damaged file is skipped, never fatal.
    }
  }

  /// Pretty JSON: readable in any editor and friendly to diff/sync tools.
  Future<void> writeJson(String path, Object? value) => writeText(path, '${const JsonEncoder.withIndent('  ').convert(value)}\n');

  /// Files (not folders) in [dir], recursively, as vault paths.
  Future<List<String>> listFilesDeep(String dir) async {
    final out = <String>[];
    for (final e in await list(dir)) {
      final path = dir.isEmpty ? e.name : '$dir/${e.name}';
      if (e.isDir) {
        out.addAll(await listFilesDeep(path));
      } else {
        out.add(path);
      }
    }
    return out;
  }
}

/// A vault kept in memory: tests, and a last-resort session store.
class MemoryVaultFs extends VaultFs {
  MemoryVaultFs([this.label = 'Memory']);
  @override
  final String label;
  @override
  String? get nativePath => null;
  final Map<String, Uint8List> files = {};
  final _changes = StreamController<String>.broadcast();

  /// Simulates another program changing a file (tests).
  void externalWrite(String path, String text) {
    files[path] = Uint8List.fromList(utf8.encode(text));
    _changes.add(path);
  }

  @override
  Stream<String> get externalChanges => _changes.stream;

  @override
  Future<Uint8List?> readBytes(String path) async => files[path];
  @override
  Future<void> writeBytes(String path, Uint8List bytes) async => files[path] = Uint8List.fromList(bytes);
  @override
  Future<void> delete(String path) async {
    files.remove(path);
    files.removeWhere((k, _) => k.startsWith('$path/'));
  }

  @override
  Future<bool> exists(String path) async => files.containsKey(path) || files.keys.any((k) => k.startsWith('$path/'));

  @override
  Future<List<VaultEntry>> list(String dir) async {
    final prefix = dir.isEmpty ? '' : '$dir/';
    final names = <String, bool>{};
    for (final k in files.keys) {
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

  @override
  Future<void> close() => _changes.close();
}

/// A file or folder name that is safe on every platform: letters, digits,
/// `.`, `_` and `-` stay; anything else becomes `%HH` per UTF-8 byte.
String vaultSafeName(String raw) {
  final out = StringBuffer();
  for (final b in utf8.encode(raw)) {
    final c = String.fromCharCode(b);
    final ok = (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a) || c == '_' || c == '-' || (c == '.' && out.isNotEmpty);
    out.write(ok ? c : '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}');
  }
  final s = out.toString();
  return s.isEmpty ? '%00' : s;
}

/// Reverses [vaultSafeName].
String vaultUnsafeName(String safe) {
  final bytes = <int>[];
  for (var i = 0; i < safe.length; i++) {
    if (safe[i] == '%' && i + 2 < safe.length) {
      final v = int.tryParse(safe.substring(i + 1, i + 3), radix: 16);
      if (v != null) {
        bytes.add(v);
        i += 2;
        continue;
      }
    }
    bytes.addAll(utf8.encode(safe[i]));
  }
  return utf8.decode(bytes, allowMalformed: true);
}
