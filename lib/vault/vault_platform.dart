import 'vault_fs.dart';
import 'vault_ref.dart';
import 'vault_platform_web.dart' if (dart.library.io) 'vault_platform_io.dart' as impl;

/// Where vaults can live on this platform, behind one API.
abstract final class VaultPlatform {
  /// The user can pick any folder (Windows, Android, macOS, Linux, and
  /// Chrome/Edge on the web). On iPad vaults live in the app's folder,
  /// which the Files app shows as "On My iPad › LearnCraft".
  static bool get canPickFolder => impl.canPickFolder;

  /// Words for where "Create vault" puts a new vault.
  static Future<String> defaultLocation() => impl.defaultLocation();

  /// Asks for a folder; null when cancelled.
  static Future<VaultRef?> pickFolder() => impl.pickFolder();

  /// Whether a new vault's parent folder can be chosen (desktop and
  /// Android). The web and iOS keep vaults in their own storage.
  static bool get canChooseLocation => impl.canChooseLocation;

  /// Asks for the folder to create a new vault in; null when cancelled.
  static Future<String?> pickParent() => impl.pickParent();

  /// A new vault named [name] inside [parent] (an absolute folder path,
  /// created when missing), or in the default location.
  static Future<VaultRef> create(String name, {String? parent}) => impl.create(name, parent: parent);

  /// Vaults found in the default location (and browser storage on the web).
  static Future<List<VaultRef>> discover() => impl.discover();

  /// Whether opening [ref] first needs the user's permission (a web folder
  /// after the page reloaded). Ask with [requestAccess] from a button.
  static Future<bool> needsAccess(VaultRef ref) => impl.needsAccess(ref);
  static Future<bool> requestAccess(VaultRef ref) => impl.requestAccess(ref);

  /// Opens [ref]; throws [VaultUnavailable] with words for the user.
  static Future<VaultFs> open(VaultRef ref) => impl.open(ref);
}

class VaultUnavailable implements Exception {
  const VaultUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}
