import 'package:flutter/material.dart';

import 'lc_controller.dart';
import 'lc_models.dart';
import 'lc_plugin_def.dart';
import 'lc_text.dart';

/// LearnCraft plugins
/// ==================
///
/// A plugin adds study tools to the spaces it is turned on in. Today a
/// plugin contributes **blocks**: things you insert into a page with `/`
/// (a Claim·Evidence·Reasoning box, a voice recorder, a graph…).
///
/// How a plugin block is stored: an [LcBlock] with
/// `type: LcBlockType.plugin` and `style: <plugin id>`. Its content lives in
/// the block's `text`, `fields` (string map) and, for one attached file
/// (a recording, a picture), `file`. Nothing else is needed: saving,
/// backup, export/import, sync to the phone and search all work on blocks.
///
/// Rules for a plugin:
/// - `id` never changes (it is saved in pages). Use lowercase letters.
/// - `block` must work read-only (`ctx.readOnly`, phones and web) and must
///   not assume the PC's files exist (`ctx.controller.local` can be null).
/// - Keep heavy work lazy: build nothing until the block is on screen.
/// - `plain` returns the words to search and print for a block.
///
/// Every plugin has a JSON [definition] (see `lc_plugin_def.dart`): name,
/// description, icon, category and the blocks it adds with their fields.
/// Plugins written in Dart describe themselves with it; plugins you make in
/// the Plugins page are *only* a definition, rendered as forms
/// ([LcFormPlugin]) with no code at all.
///
/// A plugin is on or off for the whole app (Plugins page), and an enabled
/// plugin can then be added to each space that needs it.
///
/// Turning a plugin off (in a space or everywhere) only hides its `/`
/// commands; blocks already written keep showing, so nothing is ever lost.
abstract class LcPlugin {
  const LcPlugin();

  /// What this plugin is and what it adds, as JSON-able data.
  LcPluginDefinition get definition => LcPluginDefinition(
    id: id,
    name: name,
    description: blurb,
    icon: '',
    tone: tone,
    category: category,
    builtin: true,
    blocks: [
      for (final c in commands(const LcText(false)))
        LcPluginBlockDef(
          id: id,
          label: c.label,
          keywords: c.keywords,
          fields: const [LcPluginField(key: 'text', label: 'Content', type: LcFieldType.longtext)],
        ),
    ],
  );

  /// What it adds when it adds no blocks (a tab, say), for the Plugins page.
  String? get adds => null;

  /// Groups plugins on the Plugins page.
  String get category => 'general';

  /// Made in the Plugins page from a JSON definition (editable, deletable).
  bool get custom => false;

  /// Saved in pages and spaces; never change it.
  String get id;
  String get name;

  /// One line: what it is for.
  String get blurb;
  IconData get icon;

  /// Palette gradient index for its chip (0-5).
  int get tone => 1;

  /// `/` commands it adds to the editor.
  List<LcPluginCommand> commands(LcText t);

  /// Renders one of its blocks (type [LcBlockType.plugin], style [id]).
  /// Built-in plugins that use their own block types return null.
  Widget? block(BuildContext context, LcPluginBlockContext ctx) => null;

  /// Words for search, the PDF and AI exports.
  String plain(LcBlock b) => [b.text, ...b.fields.values].where((s) => s.trim().isNotEmpty).join('\n');
}

/// A `/` command: its label, keywords for the filter, and the block it makes.
class LcPluginCommand {
  const LcPluginCommand({required this.icon, required this.label, required this.keywords, required this.create});
  final IconData icon;
  final String label, keywords;
  final LcBlock Function() create;
}

/// What a plugin block gets to work with.
class LcPluginBlockContext {
  const LcPluginBlockContext({
    required this.block,
    required this.page,
    required this.controller,
    required this.readOnly,
    required this.onChanged,
    required this.onExit,
    required this.onDelete,
    this.autofocus = false,
    this.onQuestion,
  });
  final LcBlock block;
  final LcPage page;
  final LcController controller;

  /// Phones and web: show, don't edit.
  final bool readOnly;

  /// Save a changed block (text, fields or file).
  final ValueChanged<LcBlock> onChanged;

  /// Move to the block below (Enter at the end of the last field).
  final VoidCallback onExit;
  final VoidCallback onDelete;

  /// The block was just inserted: focus its first field.
  final bool autofocus;

  /// Add something to the space's open questions.
  final ValueChanged<String>? onQuestion;
}
