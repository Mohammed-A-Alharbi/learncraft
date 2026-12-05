import 'package:uuid/uuid.dart';

import 'vault_fs.dart';
import 'vault_fs_web.dart';
import 'vault_platform.dart';
import 'vault_ref.dart';

bool get canPickFolder => webFolderSupported;

Future<String> defaultLocation() async => 'this browser\'s storage';

Future<VaultRef?> pickFolder() async {
  final handle = await pickWebFolder();
  if (handle == null) return null;
  final key = 'folder-${const Uuid().v4()}';
  await saveHandle(key, handle);
  return VaultRef(VaultRef.webFolder, key, name: webFolderName(handle));
}

bool get canChooseLocation => false;

Future<String?> pickParent() async => null;

Future<VaultRef> create(String name, {String? parent}) async {
  final clean = name.trim().replaceAll('|', '').trim();
  final base = clean.isEmpty ? 'My vault' : clean;
  final taken = (await WebStorageVaultFs.names()).map((n) => n.toLowerCase()).toSet();
  var candidate = base;
  for (var n = 2; taken.contains(candidate.toLowerCase()); n++) {
    candidate = '$base $n';
  }
  return VaultRef(VaultRef.browser, candidate, name: candidate);
}

Future<List<VaultRef>> discover() async => [for (final n in await WebStorageVaultFs.names()) VaultRef(VaultRef.browser, n, name: n)];

Future<bool> needsAccess(VaultRef ref) async {
  if (ref.type != VaultRef.webFolder) return false;
  final handle = await loadHandle(ref.location);
  return handle != null && !await webFolderAccessGranted(handle);
}

Future<bool> requestAccess(VaultRef ref) async {
  final handle = await loadHandle(ref.location);
  return handle != null && await requestWebFolderAccess(handle);
}

Future<VaultFs> open(VaultRef ref) async {
  switch (ref.type) {
    case VaultRef.browser:
      return WebStorageVaultFs.open(ref.location);
    case VaultRef.webFolder:
      final handle = await loadHandle(ref.location);
      if (handle == null) {
        throw const VaultUnavailable('This browser no longer remembers that folder. Open it again.');
      }
      if (!await webFolderAccessGranted(handle)) {
        throw const VaultUnavailable('Allow LearnCraft to use the folder again to open it.');
      }
      return WebFolderVaultFs(handle);
    default:
      throw const VaultUnavailable('This vault is a folder on another device. Open it in the LearnCraft app there.');
  }
}
