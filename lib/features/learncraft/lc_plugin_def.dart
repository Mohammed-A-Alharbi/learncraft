import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:learncraft/ui/icons/lc_icons.dart';

/// A plugin's definition: plain JSON that says what the plugin is and what
/// it adds. Every plugin has one. Built-in plugins (written in Dart) publish
/// theirs; your own plugins are *only* a definition: LearnCraft renders their
/// blocks as forms from the fields listed here, so a new plugin needs no code
/// and no rebuild.
///
/// ```json
/// {
///   "id": "vocab",
///   "name": "Vocabulary",
///   "description": "A word, its meaning and an example sentence.",
///   "icon": "translate",
///   "tone": 2,
///   "category": "language",
///   "version": 1,
///   "blocks": [
///     {
///       "id": "word",
///       "label": "Vocabulary word",
///       "description": "One new word",
///       "icon": "translate",
///       "keywords": "word meaning vocab",
///       "summary": "{word}: {meaning}",
///       "fields": [
///         {"key": "word", "label": "Word", "type": "text", "required": true},
///         {"key": "meaning", "label": "Meaning", "type": "longtext"},
///         {"key": "level", "label": "Level", "type": "choice", "options": ["A1", "A2", "B1", "B2", "C1"]},
///         {"key": "known", "label": "I know it", "type": "toggle"}
///       ]
///     }
///   ]
/// }
/// ```
///
/// Field types: [LcFieldType]. A block stores its values in the page block's
/// `fields` map (`_b` names which of the plugin's blocks it is), so saving,
/// backup, export and search need nothing new.
class LcPluginDefinition {
  const LcPluginDefinition({
    required this.id,
    required this.name,
    this.description = '',
    this.icon = 'extension',
    this.tone = 1,
    this.category = 'general',
    this.version = 1,
    this.author = '',
    this.blocks = const [],
    this.builtin = false,
  });

  /// Lowercase letters, digits and dashes; saved in pages, never changes.
  final String id;
  final String name, description, icon, category, author;
  final int tone, version;
  final List<LcPluginBlockDef> blocks;

  /// Written in Dart and shipped with the app (read-only definition).
  final bool builtin;

  static final _idPattern = RegExp(r'^[a-z][a-z0-9-]{1,39}$');

  static const categories = ['general', 'thinking', 'language', 'math', 'science', 'code', 'music', 'media', 'memory', 'ai'];

  LcPluginBlockDef? blockById(String? id) {
    for (final b in blocks) {
      if (b.id == id) return b;
    }
    return blocks.firstOrNull;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (description.isNotEmpty) 'description': description,
    'icon': icon,
    'tone': tone,
    'category': category,
    'version': version,
    if (author.isNotEmpty) 'author': author,
    'blocks': [for (final b in blocks) b.toJson()],
  };

  String get prettyJson => const JsonEncoder.withIndent('  ').convert(toJson());

  factory LcPluginDefinition.fromJson(Map<String, dynamic> j, {bool builtin = false}) => LcPluginDefinition(
    id: '${j['id'] ?? ''}'.trim(),
    name: '${j['name'] ?? ''}'.trim(),
    description: '${j['description'] ?? ''}',
    icon: '${j['icon'] ?? 'extension'}',
    tone: (j['tone'] is num ? (j['tone'] as num).toInt() : 1).clamp(0, 5),
    category: '${j['category'] ?? 'general'}',
    version: j['version'] is num ? (j['version'] as num).toInt() : 1,
    author: '${j['author'] ?? ''}',
    blocks: [
      for (final b in (j['blocks'] is List ? j['blocks'] as List : const []))
        if (b is Map) LcPluginBlockDef.fromJson(Map<String, dynamic>.from(b)),
    ],
    builtin: builtin,
  );

  /// Parses JSON text; returns the definition and what is wrong with it.
  static (LcPluginDefinition?, List<String>) parse(String source, {Set<String> taken = const {}}) {
    Object? raw;
    try {
      raw = jsonDecode(source);
    } catch (e) {
      return (null, ['Not valid JSON: ${e is FormatException ? e.message : e}']);
    }
    if (raw is! Map) return (null, ['The definition must be a JSON object { … }.']);
    final def = LcPluginDefinition.fromJson(Map<String, dynamic>.from(raw));
    return (def, def.problems(taken: taken));
  }

  /// Everything that would stop this definition from working.
  List<String> problems({Set<String> taken = const {}}) {
    final out = <String>[];
    if (!_idPattern.hasMatch(id)) out.add('"id" must be 2–40 lowercase letters, digits or dashes, starting with a letter.');
    if (taken.contains(id)) out.add('Another plugin already uses the id "$id".');
    if (name.isEmpty) out.add('"name" is missing.');
    if (blocks.isEmpty) out.add('Add at least one block in "blocks".');
    final blockIds = <String>{};
    for (final (i, b) in blocks.indexed) {
      final where = 'Block ${i + 1}';
      if (b.id.isEmpty) out.add('$where needs an "id".');
      if (!blockIds.add(b.id)) out.add('$where: the id "${b.id}" is used twice.');
      if (b.label.isEmpty) out.add('$where needs a "label".');
      if (b.fields.isEmpty) out.add('$where needs at least one field.');
      final keys = <String>{};
      for (final (k, f) in b.fields.indexed) {
        final at = '$where, field ${k + 1}';
        if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(f.key)) out.add('$at: "key" must be lowercase letters, digits or _ (and not start with _).');
        if (!keys.add(f.key)) out.add('$at: the key "${f.key}" is used twice.');
        if (f.label.isEmpty) out.add('$at needs a "label".');
        if (f.type == LcFieldType.choice && f.options.isEmpty) out.add('$at: a choice needs "options".');
      }
    }
    return out;
  }
}

/// One kind of block a plugin adds (shown in the `/` menu).
class LcPluginBlockDef {
  const LcPluginBlockDef({required this.id, required this.label, this.description = '', this.icon = '', this.keywords = '', this.summary = '', this.fields = const []});
  final String id, label, description, icon, keywords;

  /// How the block reads in search, PDFs and exports: `{key}` is replaced by
  /// a field's value. Empty: every field as "Label: value".
  final String summary;
  final List<LcPluginField> fields;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    if (description.isNotEmpty) 'description': description,
    if (icon.isNotEmpty) 'icon': icon,
    if (keywords.isNotEmpty) 'keywords': keywords,
    if (summary.isNotEmpty) 'summary': summary,
    'fields': [for (final f in fields) f.toJson()],
  };

  factory LcPluginBlockDef.fromJson(Map<String, dynamic> j) => LcPluginBlockDef(
    id: '${j['id'] ?? ''}'.trim(),
    label: '${j['label'] ?? ''}'.trim(),
    description: '${j['description'] ?? ''}',
    icon: '${j['icon'] ?? ''}',
    keywords: '${j['keywords'] ?? ''}',
    summary: '${j['summary'] ?? ''}',
    fields: [
      for (final f in (j['fields'] is List ? j['fields'] as List : const []))
        if (f is Map) LcPluginField.fromJson(Map<String, dynamic>.from(f)),
    ],
  );

  /// The block's words, from its saved field values.
  String plain(Map<String, String> values) {
    if (summary.isNotEmpty) {
      return summary.replaceAllMapped(RegExp(r'\{([a-z0-9_]+)\}'), (m) => values[m[1]] ?? '').trim();
    }
    return [
      for (final f in fields)
        if ((values[f.key] ?? '').trim().isNotEmpty) '${f.label}: ${f.type == LcFieldType.toggle ? (values[f.key] == 'true' ? '✓' : '✗') : values[f.key]}',
    ].join('\n');
  }
}

enum LcFieldType {
  /// One line of text.
  text,

  /// Several lines.
  longtext,
  number,

  /// One of `options`.
  choice,

  /// Yes / no (stored "true" / "false").
  toggle,

  /// A day (stored yyyy-mm-dd).
  date,

  /// A web link (opens in the browser).
  url,

  /// Code in `language` (monospace).
  code,

  /// LaTeX, rendered as an equation.
  math,

  /// 0–5 stars.
  rating,
}

/// One field of a plugin block.
class LcPluginField {
  const LcPluginField({required this.key, required this.label, this.type = LcFieldType.text, this.hint = '', this.options = const [], this.initial = '', this.required = false, this.language = ''});
  final String key, label, hint, initial, language;
  final LcFieldType type;
  final List<String> options;
  final bool required;

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'type': type.name,
    if (hint.isNotEmpty) 'hint': hint,
    if (options.isNotEmpty) 'options': options,
    if (initial.isNotEmpty) 'default': initial,
    if (required) 'required': true,
    if (language.isNotEmpty) 'language': language,
  };

  factory LcPluginField.fromJson(Map<String, dynamic> j) => LcPluginField(
    key: '${j['key'] ?? ''}'.trim(),
    label: '${j['label'] ?? ''}'.trim(),
    type: LcFieldType.values.where((t) => t.name == j['type']).firstOrNull ?? LcFieldType.text,
    hint: '${j['hint'] ?? ''}',
    options: [for (final o in (j['options'] is List ? j['options'] as List : const [])) '$o'],
    initial: j['default'] == null ? '' : '${j['default']}',
    required: j['required'] == true,
    language: '${j['language'] ?? ''}',
  );
}

/// Icons a definition can name (Material icon names).
const Map<String, IconData> lcPluginIcons = {
  'extension': Icons.extension_outlined,
  'translate': Icons.translate_rounded,
  'spellcheck': Icons.spellcheck_rounded,
  'mic': LcIcons.microphone,
  'music': Icons.music_note_outlined,
  'piano': Icons.piano_outlined,
  'graph': LcIcons.progress,
  'chart': Icons.bar_chart_rounded,
  'function': LcIcons.equation,
  'calculate': Icons.calculate_outlined,
  'science': Icons.science_outlined,
  'biotech': Icons.biotech_outlined,
  'code': LcIcons.code,
  'terminal': Icons.terminal_rounded,
  'web': Icons.web_rounded,
  'balance': Icons.balance_rounded,
  'psychology': Icons.psychology_outlined,
  'lightbulb': Icons.lightbulb_outline_rounded,
  'quiz': LcIcons.quiz,
  'help': LcIcons.quiz,
  'checklist': LcIcons.checklist,
  'timeline': Icons.timeline_rounded,
  'event': Icons.event_outlined,
  'map': Icons.map_outlined,
  'public': Icons.public_rounded,
  'book': LcIcons.book,
  'school': LcIcons.course,
  'history': Icons.history_edu_outlined,
  'person': LcIcons.profile,
  'chat': Icons.chat_bubble_outline_rounded,
  'image': LcIcons.image,
  'video': LcIcons.video,
  'link': LcIcons.link,
  'star': Icons.star_outline_rounded,
  'flag': LcIcons.goal,
  'puzzle': Icons.extension_rounded,
  'compare': Icons.compare_arrows_rounded,
  'list': Icons.format_list_bulleted_rounded,
  'table': Icons.table_chart_outlined,
  'brush': Icons.brush_outlined,
  'fitness': Icons.fitness_center_rounded,
  'language': Icons.language_rounded,
};

IconData lcPluginIcon(String name) => lcPluginIcons[name] ?? Icons.extension_outlined;

/// A starting point for a new plugin.
const lcPluginTemplate = '''{
  "id": "vocab",
  "name": "Vocabulary",
  "description": "A word, its meaning, an example and how well I know it.",
  "icon": "translate",
  "tone": 2,
  "category": "language",
  "version": 1,
  "blocks": [
    {
      "id": "word",
      "label": "Vocabulary word",
      "keywords": "word meaning vocab",
      "summary": "{word}: {meaning}",
      "fields": [
        {"key": "word", "label": "Word", "type": "text", "required": true},
        {"key": "meaning", "label": "Meaning", "type": "longtext"},
        {"key": "example", "label": "Example sentence", "type": "longtext", "hint": "Use it in a sentence"},
        {"key": "level", "label": "Level", "type": "choice", "options": ["A1", "A2", "B1", "B2", "C1", "C2"]},
        {"key": "known", "label": "I know it", "type": "toggle"}
      ]
    }
  ]
}''';
