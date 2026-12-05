import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/settings.dart';
import 'ui/icons/space_icons.dart';
import 'vault/vault_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Right-click opens LearnCraft's own menus, so the browser's must not.
  if (kIsWeb) await BrowserContextMenu.disableContextMenu();
  final preferences = await SharedPreferences.getInstance();
  await AppSettings.loadCustomFonts(preferences);
  await AppSettings.loadChosenFonts(preferences);
  // The space icon library (a small JSON file); spaces show their icons
  // as soon as it is in.
  unawaited(SpaceIcons.load());
  final vaults = VaultManager(preferences);
  // Reopen the last vault (quietly: problems show on the vault screen).
  await vaults.restore();
  runApp(LearnCraftApp(preferences: preferences, settings: AppSettings(preferences), vaults: vaults));
}
