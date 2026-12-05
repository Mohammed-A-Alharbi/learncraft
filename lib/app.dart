import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/settings.dart';
import 'core/workspace_controller.dart';
import 'features/learncraft/lc_screen.dart';
import 'ui/design/design.dart';
import 'vault/vault_fs.dart';
import 'vault/vault_manager.dart';
import 'vault/vault_screen.dart';

class LearnCraftApp extends StatelessWidget {
  const LearnCraftApp({super.key, required this.preferences, required this.settings, required this.vaults});
  final SharedPreferences preferences;
  final AppSettings settings;
  final VaultManager vaults;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: vaults),
    ],
    child: Consumer<AppSettings>(
      builder: (context, settings, _) => PaletteHost(
        target: settings.palette.resolve(MediaQuery.platformBrightnessOf(context), settings.mode),
        builder: (context, palette) => MaterialApp(
          title: 'LearnCraft',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(palette, settings.font, arabicFont: settings.arabicFont),
          themeAnimationDuration: Duration.zero,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(media.textScaler.scale(1) * settings.textScale)),
              child: child!,
            );
          },
          home: VaultGate(preferences: preferences),
        ),
      ),
    ),
  );
}

/// The vault chooser until a vault is open, then LearnCraft on that vault.
class VaultGate extends StatelessWidget {
  const VaultGate({super.key, required this.preferences});
  final SharedPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final vaults = context.watch<VaultManager>();
    final fs = vaults.fs;
    if (fs == null) return const Scaffold(body: SafeArea(child: VaultScreen()));
    // A new session (workspace, LearnCraft) per vault.
    return _VaultSession(key: ObjectKey(fs), preferences: preferences, fs: fs, onClose: vaults.close);
  }
}

class _VaultSession extends StatefulWidget {
  const _VaultSession({super.key, required this.preferences, required this.fs, required this.onClose});
  final SharedPreferences preferences;
  final VaultFs fs;
  final Future<void> Function() onClose;
  @override
  State<_VaultSession> createState() => _VaultSessionState();
}

class _VaultSessionState extends State<_VaultSession> {
  late final WorkspaceController _workspace = WorkspaceController(widget.preferences, widget.fs);

  @override
  void initState() {
    super.initState();
    unawaited(_workspace.refresh());
    LcScreen.onSwitchVault = _switch;
  }

  Future<void> _switch() async {
    // Everything typed is on disk before the vault closes.
    await _workspace.flush();
    await widget.onClose();
  }

  @override
  void dispose() {
    if (LcScreen.onSwitchVault == _switch) LcScreen.onSwitchVault = null;
    _workspace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _workspace,
    child: Consumer<WorkspaceController>(
      builder: (context, w, _) {
        final Widget body;
        if (w.loading && w.records.isEmpty) {
          body = const Center(child: CircularProgressIndicator(strokeWidth: 2));
        } else {
          body = const LcScreen();
        }
        return Scaffold(body: SafeArea(child: body));
      },
    ),
  );
}
