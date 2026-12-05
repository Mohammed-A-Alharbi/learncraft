import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'vault_fs.dart';
import 'vault_fs_io.dart';
import 'vault_platform.dart';
import 'vault_ref.dart';

bool get canPickFolder => !Platform.isIOS;

/// Where new vaults go:
/// * Windows/macOS/Linux: `Documents\LearnCraft\`
/// * Android: the app's folder on shared storage
///   (`Android/data/<app>/files/LearnCraft`), visible over USB
/// * iPad/iPhone: the app's Documents folder, shown in the Files app
Future<Directory> _home() async {
  if (Platform.isIOS) return getApplicationDocumentsDirectory();
  if (Platform.isAndroid) {
    final external = await getExternalStorageDirectory();
    final base = external ?? await getApplicationDocumentsDirectory();
    return Directory(p.join(base.path, 'LearnCraft'));
  }
  return Directory(p.join((await getApplicationDocumentsDirectory()).path, 'LearnCraft'));
}

Future<String> defaultLocation() async => (await _home()).path;

Future<VaultRef?> pickFolder() async {
  final uri = await FilePicker.pickDirectory(dialogTitle: 'Choose a folder for your LearnCraft vault');
  if (uri == null) return null;
  final path = folderPathOf(uri);
  if (path == null) {
    throw const VaultUnavailable("LearnCraft can only use folders in this device's own storage. Pick a folder there, or create a vault.");
  }
  return VaultRef(VaultRef.folder, p.normalize(path));
}

/// A folder path for a picked folder: a file URI, or on Android a storage
/// tree URI (`content://…externalstorage.documents/tree/primary:Documents/X`).
/// Android lets the app write there in folders it created itself (and in
/// Documents/Download); [open] checks before using it.
String? folderPathOf(Uri uri) {
  if (uri.isScheme('file')) return uri.toFilePath();
  if (!uri.isScheme('content') || uri.host != 'com.android.externalstorage.documents') return null;
  final segments = uri.pathSegments;
  final at = segments.indexOf('tree');
  if (at < 0 || at + 1 >= segments.length) return null;
  final id = segments[at + 1]; // e.g. "primary:Documents/Vault"
  final colon = id.indexOf(':');
  if (colon < 0) return null;
  final volume = id.substring(0, colon), rel = id.substring(colon + 1);
  final base = volume == 'primary' ? '/storage/emulated/0' : '/storage/$volume';
  return rel.isEmpty ? base : '$base/$rel';
}

bool get canChooseLocation => !Platform.isIOS;

Future<String?> pickParent() async {
  final uri = await FilePicker.pickDirectory(dialogTitle: 'Choose where to create the vault');
  if (uri == null) return null;
  final path = folderPathOf(uri);
  if (path == null) {
    throw const VaultUnavailable("LearnCraft can only use folders in this device's own storage.");
  }
  return p.normalize(path);
}

Future<VaultRef> create(String name, {String? parent}) async {
  final clean = name.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '').replaceAll(RegExp(r'[. ]+$'), '');
  final base = clean.isEmpty ? 'My vault' : clean;
  final where = parent?.trim() ?? '';
  if (where.isNotEmpty && !p.isAbsolute(where)) {
    throw VaultUnavailable('"$where" is not a full folder path. Type one like ${Platform.isWindows ? r'D:\Notes' : '/home/you/Notes'}, or press Browse.');
  }
  final home = where.isEmpty ? await _home() : Directory(p.normalize(where));
  var dir = Directory(p.join(home.path, base));
  for (var n = 2; await dir.exists() && (await dir.list().isEmpty) == false; n++) {
    dir = Directory(p.join(home.path, '$base $n'));
  }
  await dir.create(recursive: true);
  return VaultRef(VaultRef.folder, dir.path);
}

Future<List<VaultRef>> discover() async {
  final home = await _home();
  if (!await home.exists()) return const [];
  final out = <VaultRef>[];
  await for (final e in home.list()) {
    if (e is Directory && await File(p.join(e.path, 'learncraft.json')).exists()) {
      out.add(VaultRef(VaultRef.folder, e.path));
    }
  }
  out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return out;
}

Future<bool> needsAccess(VaultRef ref) async => false;
Future<bool> requestAccess(VaultRef ref) async => true;

Future<VaultFs> open(VaultRef ref) async {
  if (ref.type != VaultRef.folder) {
    throw const VaultUnavailable('This vault was made in a web browser and can only be opened there.');
  }
  final dir = Directory(ref.location);
  try {
    await dir.create(recursive: true);
    // Prove we may write here (Android refuses most shared folders).
    final probe = File(p.join(dir.path, '.learncraft-write-test'));
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
  } on FileSystemException {
    throw VaultUnavailable(
      Platform.isAndroid
          ? 'Android does not let LearnCraft write in "${ref.location}". Create a vault in the app\'s folder instead.'
          : 'LearnCraft cannot write in "${ref.location}". Check that the folder exists and is not read-only.',
    );
  }
  return IoVaultFs(dir.path, watch: Platform.isWindows || Platform.isMacOS);
}
