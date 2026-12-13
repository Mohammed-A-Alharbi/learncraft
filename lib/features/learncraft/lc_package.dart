import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../core/entry.dart';
import '../../core/recurrence.dart';
import '../../core/reminder_offset.dart';
import '../../data/sync_record.dart';
import 'lc_controller.dart';
import 'lc_features.dart';
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_plugins.dart' show LcPluginDefinition, lcAllPlugins, lcPluginById;
import 'lc_store.dart';
import 'lc_table.dart';

/// The LearnCraft package: one format for backups, moving to a new PC,
/// sharing a notebook, Markdown export and content made by an AI (see
/// LEARNCRAFT_AI.md in the repo). A package is a set of files, either a
/// folder or a `.learncraft.zip`:
///
/// ```
/// manifest.json              {"format":"learncraft","version":1,"kind":"backup|track|ai"}
/// track.json                 (ai / single notebook) the notebook, modules, sources, schedule
/// tracks.json, modules.json, pages.json, cards.json, questions.json,
/// sources.json, sessions.json, study.json, settings.json   (backup / track)
/// pages/<id>.json            page blocks + highlights (exact)
/// pages/<name>.md            the same page as Markdown (readable; AI packages use only these)
/// local.json                 PDF notes and recall attempts (backup)
/// assets/<sha256>.<ext>      images and files
/// ```
const lcFormatVersion = 1;

typedef LcFiles = Map<String, Uint8List>;

Uint8List _json(Object value) => Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(value)));
Object? _read(LcFiles files, String path) {
  final bytes = files[path];
  if (bytes == null) return null;
  try {
    return jsonDecode(utf8.decode(bytes, allowMalformed: true));
  } catch (_) {
    return null;
  }
}

Uint8List lcZip(LcFiles files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

LcFiles lcUnzip(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final out = <String, Uint8List>{};
  for (final f in archive.files) {
    if (!f.isFile) continue;
    var name = f.name.replaceAll('\\', '/');
    out[name] = f.readBytes() ?? Uint8List(0);
  }
  // A zip of a folder: strip the folder name when manifest.json sits inside.
  if (!out.containsKey('manifest.json')) {
    final inner = out.keys.where((k) => k.endsWith('/manifest.json')).firstOrNull;
    if (inner != null) {
      final prefix = inner.substring(0, inner.length - 'manifest.json'.length);
      return {
        for (final e in out.entries)
          if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
      };
    }
  }
  return out;
}

String lcSlug(String s) {
  final slug = s.trim().toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? 'page' : (slug.length > 60 ? slug.substring(0, 60) : slug);
}

// ---------------------------------------------------------------------------
// Markdown
// ---------------------------------------------------------------------------

/// A page as Markdown (with YAML-like front matter).
String lcPageMarkdown(LcPage page, LcPageDoc doc, {String Function(LcFileRef)? assetPath}) {
  String asset(LcFileRef f) => assetPath?.call(f) ?? 'assets/${f.storedName}';
  final b = StringBuffer()
    ..writeln('---')
    ..writeln('title: ${page.title}')
    ..writeln('lang: ${page.lang}');
  if (page.manualTags.isNotEmpty) b.writeln('tags: ${page.manualTags.join(', ')}');
  b
    ..writeln('---')
    ..writeln();
  // A canvas exports the text written on it.
  for (final text in lcCanvasTexts(doc.canvas)) {
    b.writeln('- ${text.replaceAll('\n', ' ')}');
  }
  for (final block in doc.blocks) {
    final pad = '  ' * block.indent;
    switch (block.type) {
      case LcBlockType.text:
        if (block.text.trim().isEmpty) {
          b.writeln();
        } else if (block.numbered) {
          b.writeln('${pad}1. ${block.text.replaceAll('\n', '\n$pad   ')}');
        } else if (block.bullet) {
          b.writeln('$pad- ${block.text.replaceAll('\n', '\n$pad  ')}');
        } else {
          // A paragraph; under a bullet it is indented to stay its child.
          b
            ..writeln()
            ..writeln('$pad${block.text.replaceAll('\n', '\n$pad')}')
            ..writeln();
        }
      case LcBlockType.heading:
        b
          ..writeln()
          ..writeln('${'#' * block.level} ${block.text}')
          ..writeln();
      case LcBlockType.code:
        b
          ..writeln('$pad```${block.style}')
          ..writeln(block.text.split('\n').map((l) => '$pad$l').join('\n'))
          ..writeln('$pad```');
      case LcBlockType.math:
        b
          ..writeln('$pad\$\$')
          ..writeln(block.text.split('\n').map((l) => '$pad$l').join('\n'))
          ..writeln('$pad\$\$');
      case LcBlockType.image:
        if (block.file != null) {
          final size = [if (block.fields['w'] != null) 'w=${block.fields['w']}', if (block.fields['align'] != null) 'align=${block.fields['align']}'];
          b.writeln('$pad![${block.caption}](${asset(block.file!)})${size.isEmpty ? '' : '{${size.join(' ')}}'}');
        }
      case LcBlockType.file:
        if (block.file != null) b.writeln('$pad[file: ${block.file!.name}](${asset(block.file!)})');
      case LcBlockType.plugin:
        // Lossless: the block as JSON in a fenced block named after the plugin.
        b
          ..writeln('$pad```lc-plugin:${block.style}')
          ..writeln(jsonEncode({if (block.text.isNotEmpty) 'text': block.text, if (block.fields.isNotEmpty) 'fields': block.fields, if (block.file != null) 'file': asset(block.file!)}))
          ..writeln('$pad```');
      case LcBlockType.callout:
        b.writeln('> [!${block.style.isEmpty ? 'note' : block.style}] ${block.text.replaceAll('\n', '\n> ')}');
      case LcBlockType.quote:
        b.writeln('> ${block.text.replaceAll('\n', '\n> ')}');
      case LcBlockType.table:
        b
          ..writeln()
          ..writeln(block.text.trim())
          ..writeln();
      case LcBlockType.divider:
        b
          ..writeln()
          ..writeln('---')
          ..writeln();
      case LcBlockType.cer:
        b
          ..writeln('> [!cer]')
          ..writeln('> claim: ${block.fields['claim'] ?? ''}')
          ..writeln('> evidence: ${block.fields['evidence'] ?? ''}')
          ..writeln('> reasoning: ${block.fields['reasoning'] ?? ''}');
      case LcBlockType.feynman:
        b.writeln('> [!feynman] ${block.fields['topic'] ?? ''}');
        for (final line in (block.fields['explain'] ?? '').split('\n')) {
          b.writeln('> $line');
        }
        for (final u in (block.fields['unclear'] ?? '').split('\n').where((s) => s.trim().isNotEmpty)) {
          b.writeln('> unclear: $u');
        }
    }
    // Blank line after quote-like and fenced blocks so neighbours never merge.
    if (block.type != LcBlockType.text && block.type != LcBlockType.heading) b.writeln();
  }
  return b.toString();
}

/// Front matter and body of a Markdown file.
(Map<String, String>, String) lcFrontMatter(String md) {
  final text = md.replaceAll('\r\n', '\n');
  if (!text.startsWith('---\n')) return (const {}, text);
  final end = text.indexOf('\n---', 4);
  if (end < 0) return (const {}, text);
  final meta = <String, String>{};
  for (final line in text.substring(4, end).split('\n')) {
    final i = line.indexOf(':');
    if (i > 0) meta[line.substring(0, i).trim().toLowerCase()] = line.substring(i + 1).trim().replaceAll(RegExp(r'''^["']|["']$'''), '');
  }
  final after = text.indexOf('\n', end + 4);
  return (meta, after < 0 ? '' : text.substring(after + 1));
}

/// Parses Markdown into blocks. [asset] resolves `assets/...` paths to
/// stored files (null keeps the reference out).
List<LcBlock> lcBlocksFromMarkdown(String body, {LcFileRef? Function(String path)? asset}) {
  final lines = body.replaceAll('\r\n', '\n').split('\n');
  final out = <LcBlock>[];
  final para = <String>[];
  var paraIndent = 0;
  void flush() {
    if (para.isEmpty) return;
    out.add(LcBlock.create(text: para.join(' ').trim(), indent: paraIndent));
    para.clear();
  }

  int indentOf(String line) {
    final m = RegExp(r'^[ \t]*').firstMatch(line)![0]!;
    final spaces = m.replaceAll('\t', '    ').length;
    return (spaces / 2).floor().clamp(0, 8);
  }

  var i = 0;
  while (i < lines.length) {
    final raw = lines[i];
    final line = raw.trimRight();
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```')) {
      flush();
      final lang = trimmed.substring(3).trim();
      final indent = indentOf(line);
      final pad = line.length - trimmed.length;
      final code = <String>[];
      i++;
      while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
        final l = lines[i];
        // Remove the fence's own indentation (code nested under a bullet).
        final lead = l.length - l.trimLeft().length;
        code.add(l.substring(lead < pad ? lead : pad));
        i++;
      }
      i++;
      if (lang.startsWith('lc-plugin:')) {
        try {
          final j = jsonDecode(code.join('\n')) as Map<String, dynamic>;
          final path = j['file'] as String?;
          out.add(
            LcBlock.create(
              type: LcBlockType.plugin,
              style: lang.substring('lc-plugin:'.length).trim(),
              text: j['text'] as String? ?? '',
              indent: indent,
              file: path == null ? null : asset?.call(path),
              fields: {for (final e in (j['fields'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'},
            ),
          );
        } catch (_) {
          out.add(LcBlock.create(type: LcBlockType.code, text: code.join('\n'), style: 'json', indent: indent));
        }
        continue;
      }
      out.add(LcBlock.create(type: LcBlockType.code, text: code.join('\n'), style: lang.isEmpty ? 'plaintext' : lang, indent: indent));
      continue;
    }
    if (trimmed == r'$$' || (trimmed.startsWith(r'$$') && trimmed.endsWith(r'$$') && trimmed.length > 4)) {
      flush();
      final indent = indentOf(line);
      if (trimmed != r'$$') {
        out.add(LcBlock.create(type: LcBlockType.math, text: trimmed.substring(2, trimmed.length - 2).trim(), indent: indent));
        i++;
        continue;
      }
      final math = <String>[];
      i++;
      while (i < lines.length && lines[i].trim() != r'$$') {
        math.add(lines[i]);
        i++;
      }
      out.add(LcBlock.create(type: LcBlockType.math, text: math.map((l) => l.trim()).join('\n').trim(), indent: indent));
      i++;
      continue;
    }
    if (trimmed.isEmpty) {
      flush();
      i++;
      continue;
    }
    // A table: a | line with a |---| line under it.
    if (trimmed.contains('|') && i + 1 < lines.length && LcTable.looks('$trimmed\n${lines[i + 1].trim()}')) {
      flush();
      final rows = <String>[];
      while (i < lines.length && lines[i].trim().contains('|')) {
        rows.add(lines[i].trim());
        i++;
      }
      out.add(LcBlock.create(type: LcBlockType.table, text: rows.join('\n')));
      continue;
    }
    if (RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
      flush();
      out.add(LcBlock.create(type: LcBlockType.divider));
      i++;
      continue;
    }
    final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
    if (heading != null) {
      flush();
      out.add(LcBlock.create(type: LcBlockType.heading, text: heading[2]!.trim(), style: '${heading[1]!.length.clamp(1, 3)}'));
      i++;
      continue;
    }
    final image = RegExp(r'^!\[([^\]]*)\]\(([^)]+)\)(?:\{([^}]*)\})?\s*$').firstMatch(trimmed);
    if (image != null) {
      flush();
      final ref = asset?.call(image[2]!.trim());
      if (ref != null) {
        // Optional size: ![caption](path){w=0.5 align=center}
        final size = <String, String>{for (final m in RegExp(r'(w|align)=([\w.]+)').allMatches(image[3] ?? '')) m[1]!: m[2]!};
        out.add(LcBlock.create(type: LcBlockType.image, file: ref, indent: indentOf(line), fields: size).copyWith(caption: image[1]!.trim()));
      } else {
        out.add(LcBlock.create(text: '![${image[1]}](${image[2]})'));
      }
      i++;
      continue;
    }
    final file = RegExp(r'^\[file:\s*([^\]]*)\]\(([^)]+)\)\s*$').firstMatch(trimmed);
    if (file != null) {
      flush();
      final ref = asset?.call(file[2]!.trim());
      if (ref != null) out.add(LcBlock.create(type: LcBlockType.file, file: ref));
      i++;
      continue;
    }
    if (trimmed.startsWith('>')) {
      flush();
      final quote = <String>[];
      while (i < lines.length && lines[i].trimLeft().startsWith('>')) {
        quote.add(lines[i].trimLeft().substring(1).replaceFirst(RegExp(r'^ '), ''));
        i++;
      }
      final first = RegExp(r'^\[!(\w+)\]\s*(.*)$').firstMatch(quote.first);
      if (first == null) {
        out.add(LcBlock.create(type: LcBlockType.quote, text: quote.join('\n').trim()));
        continue;
      }
      final kind = first[1]!.toLowerCase();
      final rest = [first[2]!, ...quote.skip(1)];
      if (kind == 'cer') {
        final fields = <String, String>{};
        for (final l in rest) {
          final m = RegExp(r'^(claim|evidence|reasoning):\s*(.*)$', caseSensitive: false).firstMatch(l.trim());
          if (m != null) fields[m[1]!.toLowerCase()] = m[2]!;
        }
        out.add(LcBlock.create(type: LcBlockType.cer, fields: fields));
      } else if (kind == 'feynman') {
        final explain = <String>[];
        final unclear = <String>[];
        for (final l in quote.skip(1)) {
          if (l.toLowerCase().startsWith('unclear:')) {
            unclear.add(l.substring(8).trim());
          } else {
            explain.add(l);
          }
        }
        out.add(LcBlock.create(type: LcBlockType.feynman, fields: {'topic': first[2]!.trim(), 'explain': explain.join('\n').trim(), if (unclear.isNotEmpty) 'unclear': unclear.join('\n')}));
      } else {
        out.add(
          LcBlock.create(
            type: LcBlockType.callout,
            style: lcCalloutKinds.contains(kind)
                ? kind
                : (kind == 'tip' || kind == 'info'
                      ? 'note'
                      : kind == 'caution' || kind == 'danger'
                      ? 'warning'
                      : 'note'),
            text: rest.join('\n').trim(),
          ),
        );
      }
      continue;
    }
    final bullet = RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(.*)$').firstMatch(line);
    if (bullet != null) {
      flush();
      final indent = indentOf(line);
      var text = bullet[3]!;
      final numbered = RegExp(r'^\d').hasMatch(bullet[2]!);
      final task = RegExp(r'^\[( |x|X)\]\s+').firstMatch(text);
      if (task != null) text = '${task[1]!.trim().isEmpty ? '☐' : '☑'} ${text.substring(task.end)}';
      // Continuation lines indented under the bullet.
      i++;
      while (i < lines.length && lines[i].trim().isNotEmpty && indentOf(lines[i]) > indent && !RegExp(r'^\s*(?:[-*+]|\d+[.)])\s+').hasMatch(lines[i]) && !lines[i].trimLeft().startsWith('```')) {
        text += '\n${lines[i].trim()}';
        i++;
      }
      out.add(LcBlock.create(text: text, indent: indent, style: numbered ? 'number' : 'bullet'));
      continue;
    }
    if (para.isEmpty) paraIndent = indentOf(line);
    para.add(trimmed);
    i++;
  }
  flush();
  return out.isEmpty ? [LcBlock.create()] : out;
}

// ---------------------------------------------------------------------------
// Export
// ---------------------------------------------------------------------------

/// Builds a package. [track] limits it to one notebook; [forAi] adds study
/// stats an AI can use to find weak spots. Backups ([track] null) hold
/// everything including PDF notes and recall attempts.
Future<LcFiles> lcExport(LcController lc, {String? track, bool forAi = false}) async {
  final w = lc.workspace;
  final files = <String, Uint8List>{};
  final tracks = w.lcTracks.where((t) => track == null || t.id == track).toList();
  final ids = {for (final t in tracks) t.id};
  bool mine(String? t) => track == null || (t != null && ids.contains(t));
  final pages = w.lcPages.where((p) => track == null || mine(p.track)).toList();
  final cards = w.lcCards.where((c) => mine(c.track) || (track == null)).toList();
  final assets = <String, LcFileRef>{};
  final usedNames = <String>{};
  for (final p in pages) {
    final doc = await lc.doc(p.id);
    files['pages/${p.id}.json'] = _json(doc.toJson());
    var name = lcSlug(p.title);
    while (usedNames.contains(name)) {
      name = '$name-${p.id.substring(0, 4)}';
    }
    usedNames.add(name);
    files['pages/$name.md'] = Uint8List.fromList(utf8.encode(lcPageMarkdown(p, doc)));
    for (final f in doc.files) {
      assets[f.hash] = f;
    }
  }
  final sources = w.lcSources.where((s) => mine(s.track)).toList();
  for (final s in sources) {
    if (s.file != null) assets[s.file!.hash] = s.file!;
  }
  for (final c in cards) {
    if (c.image != null) assets[c.image!.hash] = c.image!;
  }
  for (final f in assets.values) {
    final bytes = await lc.local?.readFile(f);
    if (bytes != null) files['assets/${f.storedName}'] = bytes;
  }
  final sessions = w.lcSessions.where((e) => mine(e.extra['track'] as String?)).toList();
  files['manifest.json'] = _json({
    'format': 'learncraft',
    'version': lcFormatVersion,
    'kind': track == null ? 'backup' : 'track',
    'exported': DateTime.now().toUtc().toIso8601String(),
    'app': 'LearnCraft',
    'counts': {'tracks': tracks.length, 'pages': pages.length, 'cards': cards.length, 'files': assets.length},
  });
  files['tracks.json'] = _json([for (final t in tracks) t.toJson()]);
  files['modules.json'] = _json([
    for (final m in w.lcModules)
      if (mine(m.track)) m.toJson(),
  ]);
  files['pages.json'] = _json([for (final p in pages) p.toJson()]);
  files['cards.json'] = _json([for (final c in cards) c.toJson()]);
  files['questions.json'] = _json([
    for (final q in w.lcQuestions)
      if (track == null || mine(q.track)) q.toJson(),
  ]);
  files['sources.json'] = _json([for (final s in sources) s.toJson()]);
  files['sessions.json'] = _json([for (final e in sessions) e.toJson()]);
  // Plugins you made travel with the content that uses them.
  final usedPlugins = {for (final t in tracks) ...t.plugins};
  final defs = w.lcPluginDefs.where((d) => track == null || usedPlugins.contains(d.id)).toList();
  if (defs.isNotEmpty) files['plugins.json'] = _json([for (final d in defs) d.toJson()]);
  if (track == null) {
    files['study.json'] = _json([for (final d in w.lcStudyDays) d.toJson()]);
    files['settings.json'] = _json(w.lcSettings.toJson());
    if (w.lcReviewReminder case final r?) files['reminder.json'] = _json(r.toJson());
    final stores = await lc.local?.dumpStores() ?? const {};
    files['local.json'] = _json({'annotations': stores['annotations'] ?? const {}, 'recalls': stores['recalls'] ?? const {}});
  }
  if (forAi) files['stats.json'] = _json(lcAiStats(lc, track: track));
  return files;
}

/// What an AI needs to coach: weak cards, shaky modules, open questions and
/// study time.
Map<String, dynamic> lcAiStats(LcController lc, {String? track}) {
  final w = lc.workspace;
  final now = lc.now;
  final cards = w.lcCards.where((c) => track == null || c.track == track).toList();
  final weak = cards.where((c) => c.state.lapses >= 2 || (c.state.reps >= 3 && c.state.stability < 4)).toList()..sort((a, b) => b.state.lapses.compareTo(a.state.lapses));
  return {
    'generated': now.toUtc().toIso8601String(),
    'retention_30d': lc.retention(track: track),
    'streak_days': lc.streak(),
    'cards': {'total': cards.length, 'new': cards.where((c) => c.isNew).length, 'due_today': lc.dueCount(track: track), 'mature': cards.where((c) => c.state.stability >= 21).length},
    'weak_cards': [
      for (final c in weak.take(40))
        {
          'front': lcPlain(c.front),
          'back': lcPlain(c.back),
          'lapses': c.state.lapses,
          'reps': c.state.reps,
          'stability_days': double.parse(c.state.stability.toStringAsFixed(1)),
          'page': w.lcPage(c.page)?.title,
        },
    ],
    'modules': [
      for (final m in w.lcModules.where((m) => track == null || m.track == track))
        {'name': m.name, 'done': m.done, 'confidence_1_to_5': m.confidence == 0 ? null : m.confidence, 'summary': m.summary, 'pages': w.lcPages.where((p) => p.module == m.id).length},
    ],
    'open_questions': [for (final q in w.lcQuestions.where((q) => q.open && (track == null || q.track == track))) q.text],
    'study_minutes_last_14_days': {
      for (final d in w.lcStudyDays.where((d) => d.day.compareTo(lcDayKey(now.subtract(const Duration(days: 13)))) >= 0)) d.day: track == null ? d.total : (d.minutes[track] ?? 0),
    },
  };
}

// ---------------------------------------------------------------------------
// Import
// ---------------------------------------------------------------------------

enum LcImportMode { asNew, mergeInto, restoreMerge, restoreReplace }

/// What a package holds, shown before anything is imported.
class LcImportPreview {
  LcImportPreview(this.files) {
    final manifest = _read(files, 'manifest.json');
    if (manifest is Map) {
      kind = '${manifest['kind'] ?? 'ai'}';
      version = (manifest['version'] as num?)?.toInt() ?? 1;
      if (manifest['format'] != null && manifest['format'] != 'learncraft') {
        problems.add('Not a LearnCraft package.');
      }
    } else {
      // A folder of Markdown files without a manifest is still welcome.
      kind = 'ai';
    }
    if (version > lcFormatVersion) {
      problems.add('Made by a newer LearnCraft (format $version). Update the app first.');
    }
    final track = _read(files, 'track.json');
    final tracks = _read(files, 'tracks.json');
    if (track is Map) {
      names = ['${track['name'] ?? 'Imported space'}'];
    } else if (tracks is List) {
      names = [
        for (final t in tracks)
          if (t is Map) '${t['name'] ?? ''}',
      ];
    } else {
      names = ['Imported space'];
    }
    pageCount = files.keys.where((k) => k.startsWith('pages/') && k.endsWith('.md')).length;
    final cards = _read(files, 'cards.json');
    cardCount = cards is List ? cards.length : 0;
    assetCount = files.keys.where((k) => k.startsWith('assets/')).length;
    if (pageCount == 0 && cardCount == 0 && track == null && tracks == null) {
      problems.add('The package has no pages or cards.');
    }
  }
  final LcFiles files;
  late final String kind;
  int version = 1;
  late final List<String> names;
  late final int pageCount, cardCount, assetCount;
  final problems = <String>[];
  bool get isBackup => kind == 'backup';
  bool get ok => problems.isEmpty;
}

class LcImportResult {
  LcImportResult({this.tracks = 0, this.pages = 0, this.cards = 0, this.files = 0, this.firstTrack});
  int tracks, pages, cards, files;
  String? firstTrack;
}

Map<String, dynamic>? _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : null;
List<Map<String, dynamic>> _list(LcFiles files, String path) => [for (final v in (_read(files, path) as List? ?? const [])) ?_map(v)];

/// Imports a package. Backups keep their ids (restoring or merging; the
/// newer page wins); notebook and AI packages get fresh ids, so the same
/// package can be imported twice without clashing.
Future<LcImportResult> lcImport(LcController lc, LcImportPreview preview, {LcImportMode mode = LcImportMode.asNew, String? intoTrack}) async {
  if (!preview.ok) throw LcException(preview.problems.first);
  final w = lc.workspace;
  final local = lc.local;
  if (local == null) throw const LcException('Importing is available on the PC app.');
  final files = preview.files;
  final result = LcImportResult();
  final keepIds = mode == LcImportMode.restoreMerge || mode == LcImportMode.restoreReplace;
  final ai = preview.kind == 'ai';

  // Files first, so pages can point at them.
  final byPath = <String, LcFileRef>{};
  for (final e in files.entries) {
    if (!e.key.startsWith('assets/') || e.key.endsWith('/')) continue;
    final name = e.key.substring('assets/'.length);
    final ref = await local.addFile(name, e.value);
    byPath[e.key] = ref;
    byPath[name] = ref;
    result.files++;
  }
  LcFileRef? asset(String path) {
    final clean = path.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
    return byPath[clean] ?? byPath['assets/$clean'];
  }

  final ids = <String, String>{};
  String id(String old) => keepIds ? old : ids.putIfAbsent(old, lcNewId);
  final records = <SyncRecord>[];

  // Everything is read and checked first; content on this PC changes only
  // after that, so a damaged backup can't leave pages half replaced.
  final docs = <LcPageDoc>[];
  Map<String, dynamic>? stores;
  if (mode == LcImportMode.restoreReplace) {
    for (final r in w.recordsFor(lcServiceId)) {
      records.add(SyncRecord(service: r.service, id: r.id, payload: tombstonePayload(r.payload), deleted: true));
    }
  }

  if (ai || files.containsKey('track.json')) {
    await _importAiTrack(lc, files, asset, records, result, intoTrack: mode == LcImportMode.mergeInto ? intoTrack : null);
  } else {
    final existingPages = {for (final p in w.lcPages) p.id: p};
    final exported = {for (final j in _list(files, 'pages.json')) j['id']};
    for (final j in _list(files, 'tracks.json')) {
      final t = LcTrack.fromJson({...j, 'id': id(j['id'] as String)});
      if (mode == LcImportMode.mergeInto && intoTrack != null) {
        ids[j['id'] as String] = intoTrack;
        continue;
      }
      records.add(w.lcTrackRecord(t));
      result.tracks++;
      result.firstTrack ??= t.id;
    }
    String? track(Object? old) => old is String ? (ids[old] ?? (keepIds ? old : null)) : null;
    for (final j in _list(files, 'modules.json')) {
      final m = LcModule.fromJson({...j, 'id': id(j['id'] as String), 'track': track(j['track']) ?? intoTrack ?? ''});
      records.add(w.lcModuleRecord(m));
    }
    for (final j in _list(files, 'pages.json')) {
      final oldId = j['id'] as String;
      final docRaw = _map(_read(files, 'pages/$oldId.json'));
      final newId = id(oldId);
      final existing = existingPages[newId];
      final incoming = LcPage.fromJson({...j, 'id': newId, 'track': track(j['track']), 'module': j['module'] is String ? id(j['module'] as String) : null});
      if (mode == LcImportMode.restoreMerge && existing != null && (existing.updated ?? DateTime(0)).isAfter(incoming.updated ?? DateTime(0)) && await local.readDoc(newId) != null) {
        continue; // This PC's copy is newer.
      }
      var page = incoming;
      if (!keepIds && w.lcPageByTitle(page.title) != null) {
        page = page.copyWith(title: lc.freeTitle(page.title));
      }
      if (docRaw != null) {
        // Page cards on a canvas follow the pages to their new ids.
        final canvas = docRaw['canvas'];
        if (canvas is Map && canvas['els'] is List) {
          docRaw['canvas'] = {
            ...canvas,
            'els': [
              for (final e in canvas['els'] as List)
                if (e is Map && e['page'] is String && exported.contains(e['page'])) {...e, 'page': id(e['page'] as String)} else e,
            ],
          };
        }
        docs.add(LcPageDoc.fromJson({...docRaw, 'page': newId}));
      }
      records.add(w.lcPageRecord(page));
      result.pages++;
    }
    for (final j in _list(files, 'cards.json')) {
      final c = LcCard.fromJson({...j, 'id': id(j['id'] as String), 'track': track(j['track']), if (j['page'] is String) 'page': id(j['page'] as String)});
      records.add(w.lcCardRecord(c));
      result.cards++;
    }
    for (final j in _list(files, 'questions.json')) {
      records.add(
        w.lcQuestionRecord(
          LcQuestion.fromJson({
            ...j,
            'id': id(j['id'] as String),
            'track': track(j['track']),
            if (j['page'] is String) 'page': id(j['page'] as String),
            if (j['answer'] is String) 'answer': id(j['answer'] as String),
            if (j['answers'] is List) 'answers': [for (final x in j['answers'] as List) id('$x')],
          }),
        ),
      );
    }
    for (final j in _list(files, 'sources.json')) {
      records.add(w.lcSourceRecord(LcSource.fromJson({...j, 'id': id(j['id'] as String), 'track': track(j['track'])})));
    }
    for (final j in _list(files, 'sessions.json')) {
      try {
        final e = Entry.fromJson({
          ...j,
          'id': id(j['id'] as String),
          'service_id': lcServiceId,
          'extra': {...?_map(j['extra']), 'track': track(_map(j['extra'])?['track'])},
        });
        records.add(SyncRecord(service: lcServiceId, id: e.id, payload: {'kind': 'entry', 'data': e.toJson()}));
      } catch (_) {}
    }
    if (preview.isBackup) {
      for (final j in _list(files, 'study.json')) {
        final d = LcStudyDay.fromJson(j);
        if (d.day.isNotEmpty) records.add(w.lcRecord(LcStudyDay.recordId(d.day), 'lcstudy', d.toJson()));
      }
      final settings = _map(_read(files, 'settings.json'));
      if (settings != null) records.add(w.lcRecord(LcSettings.recordId, 'lcsettings', settings));
      final reminder = _map(_read(files, 'reminder.json'));
      if (reminder != null) {
        records.add(SyncRecord(service: lcServiceId, id: reminder['id'] as String, payload: {'kind': 'entry', 'data': reminder}));
      }
      stores = _map(_read(files, 'local.json'));
    }
  }
  // Plugin definitions in the package that this PC doesn't have yet.
  final known = {for (final p in lcAllPlugins(w)) p.id};
  for (final j in _list(files, 'plugins.json')) {
    final def = LcPluginDefinition.fromJson(j);
    if (known.contains(def.id) || def.problems().isNotEmpty) continue;
    known.add(def.id);
    records.add(w.lcPluginRecord(def));
  }
  // Now write: pages the backup replaces, then the rest of its content.
  if (mode == LcImportMode.restoreReplace) {
    // Only this account's pages are replaced: the folder is shared with
    // other accounts on this PC, whose pages stay.
    final keep = {for (final d in docs) d.page};
    final mine = {for (final p in w.lcPages) p.id};
    for (final pid in await local.docIds()) {
      if (mine.contains(pid) && !keep.contains(pid)) await local.deleteDoc(pid);
    }
  }
  for (final doc in docs) {
    await local.writeDoc(doc);
  }
  if (stores != null) {
    await local.restoreStores(stores, replace: mode == LcImportMode.restoreReplace);
  }
  await w.lcSave(records);
  return result;
}

/// An AI package: track.json + pages/*.md (+ cards.json, questions.json).
Future<void> _importAiTrack(LcController lc, LcFiles files, LcFileRef? Function(String) asset, List<SyncRecord> records, LcImportResult result, {String? intoTrack}) async {
  final w = lc.workspace;
  final local = lc.local!;
  final spec = _map(_read(files, 'track.json')) ?? const {};
  final now = lc.now;
  LcTrack? track = w.lcTrack(intoTrack);
  final lang = '${spec['lang'] ?? track?.lang ?? 'en'}' == 'ar' ? 'ar' : 'en';
  if (track == null) {
    track = LcTrack(
      id: lcNewId(),
      name: '${spec['name'] ?? 'Imported space'}',
      type: LcTrackType.values.where((t) => t.name == spec['type']).firstOrNull ?? LcTrackType.path,
      provider: '${spec['provider'] ?? ''}',
      about: '${spec['about'] ?? spec['goal'] ?? ''}',
      lang: lang,
      target: DateTime.tryParse('${spec['target'] ?? ''}'),
      plugins: [
        for (final x in (spec['plugins'] is List ? spec['plugins'] as List : const []))
          if (lcPluginById('$x', w) != null || _list(files, 'plugins.json').any((j) => j['id'] == '$x')) '$x',
      ],
      ai: true,
      tone: 2,
      created: now,
      order: w.lcTracks.length,
    );
    records.add(w.lcTrackRecord(track));
    result.tracks++;
  }
  result.firstTrack = track.id;

  // Pages: by module order when given, then any other .md file.
  final mdFiles = files.keys.where((k) => k.startsWith('pages/') && k.endsWith('.md')).toList()..sort();
  final placed = <String>{};
  final moduleOf = <String, String>{};
  final modules = <LcModule>[];
  final startOrder = w.lcModulesOf(track.id).length;
  final rawModules = spec['modules'] is List ? spec['modules'] as List : const [];
  for (var i = 0; i < rawModules.length; i++) {
    final m = _map(rawModules[i]);
    if (m == null) continue;
    final module = LcModule(id: lcNewId(), track: track.id, name: '${m['name'] ?? 'Module ${i + 1}'}', order: startOrder + i);
    modules.add(module);
    records.add(w.lcModuleRecord(module));
    for (final p in (m['pages'] as List? ?? const [])) {
      final path = '$p'.startsWith('pages/') ? '$p' : 'pages/$p';
      moduleOf[path] = module.id;
    }
  }
  final ordered = [...moduleOf.keys.where(files.containsKey), ...mdFiles.where((k) => !moduleOf.containsKey(k))];
  final pageByFile = <String, String>{};
  var order = w.lcPagesOf(track.id).length;
  final takenTitles = {for (final p in w.lcPages) p.key};
  for (final path in ordered) {
    if (!placed.add(path)) continue;
    final (meta, body) = lcFrontMatter(utf8.decode(files[path]!, allowMalformed: true));
    var title = meta['title'] ?? path.split('/').last.replaceAll(RegExp(r'\.md$'), '').replaceAll(RegExp(r'^\d+[-_ ]*'), '').replaceAll('-', ' ');
    // Fresh titles inside this import, unique against the library.
    var candidate = title;
    var n = 2;
    while (takenTitles.contains(lcTitleKey(candidate))) {
      candidate = '$title $n';
      n++;
    }
    title = candidate;
    takenTitles.add(lcTitleKey(title));
    final blocks = [for (final b in lcBlocksFromMarkdown(body, asset: asset)) b.copyWith(ai: true)];
    final pageLang = meta['lang'] == 'ar' ? 'ar' : (meta['lang'] == 'en' ? 'en' : lang);
    final tags = [
      for (final t in (meta['tags'] ?? '').replaceAll(RegExp(r'[\[\]]'), '').split(','))
        if (t.trim().isNotEmpty) t.trim(),
    ];
    final pageId = lcNewId();
    final doc = LcPageDoc(page: pageId, blocks: blocks, updated: now);
    await local.writeDoc(doc);
    final links = <String>{};
    final inline = <String>{};
    for (final b in blocks) {
      for (final text in lcMarkupTextsOf(b)) {
        links.addAll(lcLinksIn(text).map(lcTitleKey));
        inline.addAll(lcTagsIn(text));
      }
    }
    final page = LcPage(
      id: pageId,
      title: title,
      track: track.id,
      module: moduleOf[path] ?? modules.where((m) => lcTitleKey(m.name) == lcTitleKey(meta['module'] ?? '')).firstOrNull?.id,
      lang: pageLang,
      tags: ({...tags, ...inline}.toList()..sort()),
      manualTags: tags,
      links: links.toList()..sort(),
      order: order++,
      ai: true,
      created: now,
      updated: now,
      words: doc.words,
    );
    records.add(w.lcPageRecord(page));
    pageByFile[path] = pageId;
    pageByFile[path.substring('pages/'.length)] = pageId;
    result.pages++;
  }
  String? pageRef(Object? v) => v == null ? null : pageByFile['$v'] ?? pageByFile['pages/$v'];

  final rawCards = _read(files, 'cards.json');
  for (final c in (rawCards is List ? rawCards : const [])) {
    final m = _map(c);
    if (m == null) continue;
    final front = '${m['front'] ?? m['q'] ?? ''}'.trim();
    final back = '${m['back'] ?? m['a'] ?? ''}'.trim();
    if (front.isEmpty) continue;
    final groups = lcClozeGroups(front);
    for (final g in groups.isEmpty ? [0] : groups) {
      if (g == 0 && back.isEmpty) continue;
      records.add(
        w.lcCardRecord(
          LcCard(
            id: lcNewId(),
            front: front,
            back: back,
            type: g > 0 ? LcCardType.cloze : LcCardType.basic,
            cloze: g,
            track: track.id,
            page: pageRef(m['page']),
            lang: m['lang'] == 'ar' ? 'ar' : (m['lang'] == 'en' ? 'en' : lang),
            tags: [for (final t in (m['tags'] as List? ?? const [])) '$t'],
            ai: true,
            created: now,
          ),
        ),
      );
      result.cards++;
    }
  }
  final rawQuestions = _read(files, 'questions.json');
  for (final q in (rawQuestions is List ? rawQuestions : const [])) {
    final text = q is String ? q : '${_map(q)?['text'] ?? ''}';
    if (text.trim().isEmpty) continue;
    records.add(w.lcQuestionRecord(LcQuestion(id: lcNewId(), text: text.trim(), track: track.id, page: pageRef(_map(q)?['page']), created: now, ai: true)));
  }
  for (final s in (spec['sources'] as List? ?? const [])) {
    final m = _map(s);
    if (m == null) continue;
    final path = m['file'] as String?;
    records.add(
      w.lcSourceRecord(
        LcSource(
          id: lcNewId(),
          title: '${m['title'] ?? m['url'] ?? 'Source'}',
          track: track.id,
          kind: LcSourceKind.values.where((k) => k.name == m['kind']).firstOrNull ?? (path != null ? LcSourceKind.file : LcSourceKind.link),
          url: '${m['url'] ?? ''}',
          about: '${m['about'] ?? m['description'] ?? ''}',
          file: path == null ? null : asset(path),
          created: now,
        ),
      ),
    );
  }
  for (final s in (LcFeatures.schedule ? spec['schedule'] as List? ?? const [] : const [])) {
    final m = _map(s);
    final start = DateTime.tryParse('${m?['start'] ?? ''}');
    if (m == null || start == null) continue;
    final minutes = (m['minutes'] as num?)?.toInt() ?? 60;
    final weekly = m['weekly'] == true || m['repeat'] == 'weekly';
    final type = lcSessionTypes.contains(m['type']) ? '${m['type']}' : 'study';
    final remind = (m['remind_minutes'] as num?)?.toInt() ?? 15;
    final entry = lc.session(
      title: '${m['title'] ?? 'Study session'}',
      start: start,
      end: start.add(Duration(minutes: minutes)),
      track: track.id,
      module: m['module'] is num && (m['module'] as num).toInt() < modules.length ? modules[(m['module'] as num).toInt()].id : null,
      type: type,
      location: '${m['location'] ?? ''}',
      link: '${m['link'] ?? ''}',
      repeat: weekly
          ? RepeatRule(
              frequency: RepeatFrequency.weekly,
              weekdays: [
                for (final d in (m['weekdays'] as List? ?? [start.weekday])) (d as num).toInt(),
              ],
              until: DateTime.tryParse('${m['until'] ?? ''}'),
            )
          : const RepeatRule(),
      reminders: remind < 0 ? const [] : [ReminderOffset(remind, ReminderUnit.minutes)],
      body: '${m['note'] ?? ''}',
    );
    records.add(SyncRecord(service: lcServiceId, id: entry.id, payload: {'kind': 'entry', 'data': entry.toJson()}));
  }
}
