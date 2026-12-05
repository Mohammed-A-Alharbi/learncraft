import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'vault_fs.dart';
import 'vault_platform.dart';
import 'vault_ref.dart';

/// Format of a vault folder. Bump only with a migration in
/// [VaultManager._prepare]; older apps refuse newer vaults.
const vaultFormatVersion = 1;
const vaultMarker = 'learncraft.json';

/// Which vault is open. Everything LearnCraft keeps lives in
/// that folder, and the app remembers recent vaults to reopen them.
class VaultManager extends ChangeNotifier {
  VaultManager(this.preferences, {Future<VaultFs> Function(VaultRef)? opener}) : _opener = opener ?? VaultPlatform.open;

  final SharedPreferences preferences;
  final Future<VaultFs> Function(VaultRef) _opener;

  static const _currentKey = 'vault.current';
  static const _recentKey = 'vault.recent';

  VaultRef? current;
  VaultFs? fs;

  /// The vault waits for the user to allow folder access (web).
  VaultRef? waitingForAccess;
  bool busy = false;
  String? error;

  /// Vaults opened before, newest first.
  List<VaultRef> get recent => [for (final raw in preferences.getStringList(_recentKey) ?? const <String>[]) ?VaultRef.fromJson(raw)];

  bool get isOpen => fs != null;

  /// Reopens the last vault at start-up (quietly; errors show on the
  /// vault screen).
  Future<void> restore() async {
    final last = VaultRef.fromJson(preferences.getString(_currentKey));
    if (last == null) return;
    try {
      if (await VaultPlatform.needsAccess(last)) {
        waitingForAccess = last;
        notifyListeners();
        return;
      }
    } catch (_) {}
    await open(last);
  }

  Future<bool> open(VaultRef ref) async {
    if (busy) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final next = await _opener(ref);
      await _prepare(next, ref);
      await _closeCurrent();
      fs = next;
      current = ref;
      waitingForAccess = null;
      await preferences.setString(_currentKey, jsonEncode(ref.toJson()));
      await preferences.setStringList(
        _recentKey,
        [
          jsonEncode(ref.toJson()),
          for (final r in recent)
            if (r != ref) jsonEncode(r.toJson()),
        ].take(12).toList(),
      );
      return true;
    } on VaultUnavailable catch (e) {
      error = e.message;
      return false;
    } catch (e) {
      error = 'Could not open the vault. $e';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Asks for folder access again (web), then opens the vault.
  Future<bool> grantAccess() async {
    final ref = waitingForAccess;
    if (ref == null) return false;
    if (!await VaultPlatform.requestAccess(ref)) {
      error = 'LearnCraft needs permission to use the folder.';
      notifyListeners();
      return false;
    }
    return open(ref);
  }

  /// The folder the last new vault was created in (null: the default).
  String? get lastParent => preferences.getString('vault.lastParent');

  /// Creates a vault named [name] inside [parent] (default location when
  /// null or empty) and opens it.
  Future<bool> create(String name, {String? parent}) async {
    try {
      final where = parent?.trim() ?? '';
      final ref = await VaultPlatform.create(name, parent: where.isEmpty ? null : where);
      if (where.isNotEmpty) await preferences.setString('vault.lastParent', where);
      return await open(ref);
    } catch (e) {
      error = 'Could not create the vault. $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> pickFolder() async {
    try {
      final ref = await VaultPlatform.pickFolder();
      return ref != null && await open(ref);
    } catch (e) {
      error = 'Could not open the folder. $e';
      notifyListeners();
      return false;
    }
  }

  /// Back to the vault chooser. The vault itself is untouched.
  Future<void> close() async {
    await _closeCurrent();
    await preferences.remove(_currentKey);
    notifyListeners();
  }

  Future<void> forget(VaultRef ref) async {
    await preferences.setStringList(_recentKey, [
      for (final r in recent)
        if (r != ref) jsonEncode(r.toJson()),
    ]);
    notifyListeners();
  }

  Future<void> _closeCurrent() async {
    final old = fs;
    fs = null;
    current = null;
    await old?.close();
  }

  /// Creates the marker in a new vault; refuses a vault from a newer app.
  Future<void> _prepare(VaultFs vault, VaultRef ref) async {
    final marker = await vault.readJson(vaultMarker);
    if (marker == null) {
      await vault.writeJson(vaultMarker, {'format': 'learncraft-vault', 'version': vaultFormatVersion, 'name': ref.title, 'created': DateTime.now().toUtc().toIso8601String()});
      return;
    }
    final version = (marker['version'] as num?)?.toInt() ?? 1;
    if (version > vaultFormatVersion) {
      await vault.close();
      throw const VaultUnavailable('This vault was made by a newer LearnCraft. Update the app to open it.');
    }
  }

  @override
  void dispose() {
    unawaited(fs?.close());
    super.dispose();
  }
}
