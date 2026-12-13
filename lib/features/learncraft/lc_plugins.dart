import 'package:flutter/material.dart';

import '../../core/workspace_controller.dart';
import 'lc_ai_mate.dart' show LcAiMatePlugin;
import 'lc_models.dart';
import 'lc_plugin.dart';
import 'lc_plugin_form.dart';
import 'lc_store.dart';
import 'lc_text.dart';
import 'plugins/lc_plugin_hear.dart';
import 'plugins/lc_plugin_html.dart';
import 'plugins/lc_plugin_plot.dart';
import 'plugins/lc_plugin_spell.dart';
import 'plugins/lc_plugin_voice.dart';

export 'lc_plugin.dart';
export 'lc_plugin_def.dart';
export 'lc_plugin_form.dart';

/// Plugins that ship with the app (written in Dart). Plugins you make are
/// JSON definitions synced with your data: see [lcAllPlugins].
const List<LcPlugin> lcPluginRegistry = [LcCerPlugin(), LcFeynmanPlugin(), LcPlotPlugin(), LcHtmlPlugin(), LcSpellPlugin(), LcHearPlugin(), LcVoicePlugin(), LcAiMatePlugin()];

/// Every plugin: built in first, then yours (a definition can't take a
/// built-in plugin's id).
List<LcPlugin> lcAllPlugins(WorkspaceController? w) {
  if (w == null) return lcPluginRegistry;
  final builtIn = {for (final p in lcPluginRegistry) p.id};
  final removed = w.lcSettings.pluginsRemoved;
  return [
    for (final p in lcPluginRegistry)
      if (!removed.contains(p.id)) p,
    for (final d in w.lcPluginDefs)
      if (!builtIn.contains(d.id)) LcFormPlugin(d),
  ];
}

/// The plugin with [id] (yours too when [w] is given).
LcPlugin? lcPluginById(String id, [WorkspaceController? w]) {
  for (final p in lcPluginRegistry) {
    if (p.id == id) return w != null && w.lcSettings.pluginsRemoved.contains(id) ? null : p;
  }
  if (w != null) {
    for (final d in w.lcPluginDefs) {
      if (d.id == id) return LcFormPlugin(d);
    }
  }
  return null;
}

/// Switched on for the whole app (the Plugins page).
bool lcPluginEnabled(WorkspaceController w, String id) => !w.lcSettings.pluginsOff.contains(id);

/// Plugins switched on everywhere: the ones a space can add.
List<LcPlugin> lcEnabledPlugins(WorkspaceController w) => [
  for (final p in lcAllPlugins(w))
    if (lcPluginEnabled(w, p.id)) p,
];

/// Plugins in use in [track]: added to the space and switched on.
List<LcPlugin> lcPluginsFor(WorkspaceController w, LcTrack? track) => track == null
    ? const []
    : [
        for (final p in lcEnabledPlugins(w))
          if (track.plugins.contains(p.id)) p,
      ];

/// Words of any block that came from a plugin (search, PDF, AI export).
String lcPluginPlain(LcBlock b, [WorkspaceController? w]) => lcPluginById(b.style, w)?.plain(b) ?? b.plain;

/// Claim · Evidence · Reasoning: argue from evidence.
class LcCerPlugin extends LcPlugin {
  const LcCerPlugin();
  @override
  String get id => 'cer';
  @override
  String get name => 'Claim · Evidence · Reasoning';
  @override
  String get category => 'thinking';
  @override
  String get blurb => 'Make a claim, back it with evidence, explain why it holds. For science, history, law and essays.';
  @override
  IconData get icon => Icons.balance_rounded;
  @override
  int get tone => 3;
  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('Claim · Evidence · Reasoning'),
      keywords: 'cer claim evidence reasoning argument',
      create: () => LcBlock.create(type: LcBlockType.cer),
    ),
  ];
  @override
  String plain(LcBlock b) => [b.fields['claim'], b.fields['evidence'], b.fields['reasoning']].whereType<String>().join('\n');
}

/// Feynman technique: explain it simply, find the gaps.
class LcFeynmanPlugin extends LcPlugin {
  const LcFeynmanPlugin();
  @override
  String get id => 'feynman';
  @override
  String get name => 'Feynman explanation';
  @override
  String get category => 'thinking';
  @override
  String get blurb => 'Explain a concept in plain words; long sentences and jargon are flagged, and gaps become open questions.';
  @override
  IconData get icon => Icons.record_voice_over_outlined;
  @override
  int get tone => 2;
  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('Feynman explanation'),
      keywords: 'feynman explain simple',
      create: () => LcBlock.create(type: LcBlockType.feynman),
    ),
  ];
  @override
  String plain(LcBlock b) => [b.fields['topic'], b.fields['explain'] ?? b.text].whereType<String>().join('\n');
}
