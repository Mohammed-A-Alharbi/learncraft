import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../ui/design/design.dart';
import 'vault_manager.dart';
import 'vault_platform.dart';
import 'vault_ref.dart';

/// Choose, create or reopen a vault: the folder LearnCraft keeps
/// everything in.
class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});
  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  List<VaultRef> _found = const [];
  String _where = '';

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    try {
      final found = await VaultPlatform.discover();
      final where = await VaultPlatform.defaultLocation();
      if (mounted) {
        setState(() {
          _found = found;
          _where = where;
        });
      }
    } catch (_) {}
  }

  Future<void> _create() async {
    final vaults = context.read<VaultManager>();
    final picked = await showDialog<(String, String?)>(
      context: context,
      builder: (_) => _NewVaultDialog(location: VaultPlatform.canChooseLocation ? (vaults.lastParent ?? _where) : null),
    );
    if (picked == null) return;
    final (name, parent) = picked;
    await vaults.create(name, parent: parent);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final vaults = context.watch<VaultManager>();
    final recent = vaults.recent;
    final others = [
      for (final f in _found)
        if (!recent.contains(f)) f,
    ];
    final waiting = vaults.waitingForAccess;
    return PageFrame(
      maxWidth: 620,
      child: ListView(
        children: [
          const SizedBox(height: K.s22),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  'assets/brand/logo_256.png',
                  width: 56,
                  height: 56,
                  errorBuilder: (_, _, _) => GradientChip(icon: LcIcons.course, gradient: p.gradients[1], size: 56),
                ),
              ),
              const SizedBox(width: K.s14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LearnCraft',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: p.ink),
                    ),
                    Text('Your learning library, kept in a folder you choose.', style: TextStyle(color: p.mute)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: K.s32),
          if (waiting != null) ...[
            Soft(
              color: p.field,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Open "${waiting.title}" again',
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                  ),
                  const SizedBox(height: K.s6),
                  Text('Your browser asks once per visit before LearnCraft may use the folder.', style: TextStyle(color: p.mute)),
                  const SizedBox(height: K.s12),
                  PrimaryButton(icon: Icons.lock_open_rounded, tooltip: 'Allow access', label: 'Allow access', busy: vaults.busy, onTap: () => unawaited(vaults.grantAccess())),
                ],
              ),
            ),
            const SizedBox(height: K.s22),
          ],
          if (vaults.error != null) ...[
            Soft(
              color: p.field,
              child: Row(
                children: [
                  Icon(LcIcons.error, color: p.error[1]),
                  const SizedBox(width: K.s12),
                  Expanded(
                    child: Text(vaults.error!, style: TextStyle(color: p.ink)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: K.s22),
          ],
          _Action(
            icon: Icons.create_new_folder_outlined,
            title: 'Create a new vault',
            subtitle: _where.isEmpty ? 'A new, empty library.' : 'A new, empty library in $_where.',
            onTap: vaults.busy ? null : _create,
          ),
          const SizedBox(height: K.s12),
          if (VaultPlatform.canPickFolder)
            _Action(
              icon: LcIcons.folder,
              title: 'Open a folder as a vault',
              subtitle: kIsWeb
                  ? 'Pick a folder on this computer. LearnCraft keeps everything in it.'
                  : 'Pick any folder, an existing vault or an empty one. Put it in OneDrive or Dropbox to have it on other computers.',
              onTap: vaults.busy ? null : () => unawaited(vaults.pickFolder()),
            )
          else if (kIsWeb)
            Text('This browser can\'t open folders, so vaults are kept in its own storage. Use Chrome or Edge to keep a vault in a real folder.', style: TextStyle(color: p.mute, fontSize: 13))
          else
            Text('Vaults live in LearnCraft\'s folder. Find them in the Files app under On My iPad › LearnCraft.', style: TextStyle(color: p.mute, fontSize: 13)),
          if (recent.isNotEmpty) ...[const SizedBox(height: K.s32), const SectionLabel('Recent vaults'), for (final v in recent) _VaultRow(ref: v, onForget: () => unawaited(vaults.forget(v)))],
          if (others.isNotEmpty) ...[const SizedBox(height: K.s32), SectionLabel(kIsWeb ? 'In this browser' : 'Found on this device'), for (final v in others) _VaultRow(ref: v)],
          const SizedBox(height: K.s40),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Soft(
      onTap: onTap,
      label: title,
      child: Row(
        children: [
          GradientChip(icon: icon, gradient: p.gradients[1], size: 44),
          const SizedBox(width: K.s14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: p.mute, fontSize: 13)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: p.mute),
        ],
      ),
    );
  }
}

class _VaultRow extends StatelessWidget {
  const _VaultRow({required this.ref, this.onForget});
  final VaultRef ref;
  final VoidCallback? onForget;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final vaults = context.read<VaultManager>();
    final where = switch (ref.type) {
      VaultRef.browser => 'Browser storage',
      VaultRef.webFolder => 'Folder on this computer',
      _ => ref.location,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: K.s6),
      child: Soft(
        padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
        onTap: () => unawaited(vaults.open(ref)),
        label: 'Open ${ref.title}',
        child: Row(
          children: [
            Icon(Icons.folder_rounded, color: p.gradients[1][1]),
            const SizedBox(width: K.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ref.title,
                    style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                  ),
                  Text(
                    where,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.mute, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (onForget != null)
              IconButton(
                tooltip: 'Remove from this list (the vault is kept)',
                icon: Icon(LcIcons.close, color: p.mute, size: 18),
                onPressed: onForget,
              ),
          ],
        ),
      ),
    );
  }
}

/// Name and place of a new vault. [location] is the parent folder to
/// start with; null where vaults live in the app's own storage (web, iOS).
class _NewVaultDialog extends StatefulWidget {
  const _NewVaultDialog({required this.location});
  final String? location;
  @override
  State<_NewVaultDialog> createState() => _NewVaultDialogState();
}

class _NewVaultDialogState extends State<_NewVaultDialog> {
  late final _name = TextEditingController(text: 'My vault');
  late final _location = TextEditingController(text: widget.location ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  String get _sep => _location.text.contains(r'\') ? r'\' : '/';

  /// Where the vault will be: `<location>/<name>`.
  String get _target {
    final base = _location.text.trim().replaceAll(RegExp(r'[\\/]+$'), '');
    final name = _name.text.trim().isEmpty ? 'My vault' : _name.text.trim();
    return base.isEmpty ? "$name, in LearnCraft's default folder" : '$base$_sep$name';
  }

  Future<void> _browse() async {
    try {
      final folder = await VaultPlatform.pickParent();
      if (folder != null && mounted) {
        setState(() {
          _location.text = folder;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _submit() {
    final where = _location.text.trim();
    final absolute = where.isEmpty || vaultPathIsAbsolute(where);
    if (widget.location != null && !absolute) {
      setState(() => _error = 'Use a full folder path, or press Browse.');
      return;
    }
    Navigator.pop(context, (_name.text, widget.location == null || where.isEmpty ? null : where));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final choose = widget.location != null;
    return AlertDialog(
      title: const Text('New vault'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            if (choose) ...[
              const SizedBox(height: K.s14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _location,
                      decoration: InputDecoration(labelText: 'Location', hintText: 'Folder to create the vault in', errorText: _error),
                      onChanged: (_) => setState(() => _error = null),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  const SizedBox(width: K.s6),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(onPressed: _browse, icon: const Icon(LcIcons.folder, size: 18), label: const Text('Browse…')),
                  ),
                ],
              ),
              const SizedBox(height: K.s12),
              Text('The vault will be created at', style: TextStyle(color: p.mute, fontSize: 12)),
              const SizedBox(height: 2),
              SelectableText(_target, style: TextStyle(color: p.ink, fontSize: 13)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}

/// Whether [path] is a full folder path: `C:\…` or `C:/…` (Windows),
/// `\server\share` (network), or `/…` (macOS, Linux, Android).
@visibleForTesting
bool vaultPathIsAbsolute(String path) => path.startsWith('/') || path.startsWith(r'\\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
