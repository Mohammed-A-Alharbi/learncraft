import 'package:flutter/foundation.dart';

import 'lc_table.dart' show LcTable;

import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/search_text.dart';

/// LearnCraft keeps two kinds of data apart in a vault (docs/VAULT.md):
///
/// * **Metadata** (spaces, modules, page titles/tags/links, cards,
///   questions, sources, study time): small records, one file each, loaded
///   whole into memory.
/// * **Content** (page blocks, highlights, files, PDF notes): larger, read
///   per page when it opens.
const lcServiceId = 'learncraft';

String lcNewId() => const Uuid().v4();
DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
String? _iso(DateTime? d) => d?.toUtc().toIso8601String();
String lcDayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
List<String> _strings(Object? v) => v is List ? v.whereType<String>().toList() : const [];
int _int(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
double _double(Object? v, [double fallback = 0]) => v is num ? v.toDouble() : fallback;

/// Normalized page title: the key `[[links]]` resolve by.
String lcTitleKey(String title) => normalize(title.trim());

enum LcTrackType { course, certificate, path, curiosity }

enum LcTrackStatus { planned, active, paused, done, archived }

T _enum<T extends Enum>(List<T> values, Object? v, T fallback) => values.where((e) => e.name == v).firstOrNull ?? fallback;

/// What a sidebar mark draws: a thin line or a small heading.
enum LcMarkKind { line, heading }

/// A divider or a small heading among the spaces in the sidebar, for
/// grouping them ("Work", "Languages", a line). It lives in a status group
/// and shares its order with the spaces there.
@immutable
class LcSideMark {
  const LcSideMark({required this.id, this.kind = LcMarkKind.heading, this.title = '', this.status = LcTrackStatus.active, this.order = 0, this.created});
  final String id, title;
  final LcMarkKind kind;
  final LcTrackStatus status;
  final int order;
  final DateTime? created;

  static String recordId(String id) => 'mark:$id';

  LcSideMark copyWith({LcMarkKind? kind, String? title, LcTrackStatus? status, int? order}) =>
      LcSideMark(id: id, kind: kind ?? this.kind, title: title ?? this.title, status: status ?? this.status, order: order ?? this.order, created: created);

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    if (title.isNotEmpty) 'title': title,
    'status': status.name,
    'order': order,
    if (created != null) 'created': created!.toIso8601String(),
  };

  factory LcSideMark.fromJson(Map<String, dynamic> j) => LcSideMark(
    id: '${j['id']}',
    kind: LcMarkKind.values.asNameMap()['${j['kind']}'] ?? LcMarkKind.heading,
    title: '${j['title'] ?? ''}',
    status: LcTrackStatus.values.asNameMap()['${j['status']}'] ?? LcTrackStatus.active,
    order: j['order'] is num ? (j['order'] as num).toInt() : 0,
    created: DateTime.tryParse('${j['created'] ?? ''}'),
  );
}

@immutable
class LcTrack {
  const LcTrack({
    required this.id,
    required this.name,
    this.type = LcTrackType.course,
    this.status = LcTrackStatus.active,
    this.provider = '',
    this.about = '',
    this.lang = 'en',
    this.tone = 0,
    this.target,
    this.ai = false,
    this.created,
    this.order = 0,
    this.theme = '',
    this.plugins = const [],
    this.icon = '',
    this.tags = const [],
  });

  /// Tags grouping this space in the sidebar ("Work", "Languages").
  final List<String> tags;

  /// Icon name from the space icon library (ui/icons/space_icons.dart);
  /// '' shows the kind's icon.
  final String icon;

  /// Plugin ids turned on in this space (lc_plugins.dart).
  final List<String> plugins;

  /// Notebook theme id (lc_theme.dart); '' uses LearnCraft's default.
  final String theme;
  final String id, name, provider, about, lang;
  final LcTrackType type;
  final LcTrackStatus status;
  final int tone, order;
  final DateTime? target, created;

  /// Made with an AI (imported from a package); shown with a badge.
  final bool ai;

  static String recordId(String id) => 'track:$id';
  LcTrack copyWith({
    String? name,
    LcTrackType? type,
    LcTrackStatus? status,
    String? provider,
    String? about,
    String? lang,
    int? tone,
    DateTime? target,
    bool clearTarget = false,
    bool? ai,
    int? order,
    String? theme,
    List<String>? plugins,
    String? icon,
    List<String>? tags,
  }) => LcTrack(
    id: id,
    name: name ?? this.name,
    type: type ?? this.type,
    status: status ?? this.status,
    provider: provider ?? this.provider,
    about: about ?? this.about,
    lang: lang ?? this.lang,
    tone: tone ?? this.tone,
    target: clearTarget ? null : target ?? this.target,
    ai: ai ?? this.ai,
    created: created,
    order: order ?? this.order,
    theme: theme ?? this.theme,
    plugins: plugins ?? this.plugins,
    icon: icon ?? this.icon,
    tags: tags ?? this.tags,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (icon.isNotEmpty) 'icon': icon,
    if (theme.isNotEmpty) 'theme': theme,
    if (plugins.isNotEmpty) 'plugins': plugins,
    if (tags.isNotEmpty) 'tags': tags,
    'type': type.name,
    'status': status.name,
    if (provider.isNotEmpty) 'provider': provider,
    if (about.isNotEmpty) 'about': about,
    'lang': lang,
    'tone': tone,
    if (target != null) 'target': _iso(target),
    if (ai) 'ai': true,
    'created': _iso(created ?? DateTime.now()),
    'order': order,
  };
  factory LcTrack.fromJson(Map<String, dynamic> j) => LcTrack(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    type: _enum(LcTrackType.values, j['type'], LcTrackType.course),
    status: _enum(LcTrackStatus.values, j['status'], LcTrackStatus.active),
    provider: j['provider'] as String? ?? '',
    about: j['about'] as String? ?? '',
    lang: j['lang'] == 'ar' ? 'ar' : 'en',
    tone: _int(j['tone']).clamp(0, 4),
    target: _date(j['target']),
    ai: j['ai'] == true,
    created: _date(j['created']),
    order: _int(j['order']),
    theme: j['theme'] as String? ?? '',
    plugins: _strings(j['plugins']),
    icon: j['icon'] is String ? j['icon'] as String : '',
    tags: lcCleanTags(_strings(j['tags'])),
  );

  bool hasTag(String tag) => tags.any((x) => x.toLowerCase() == tag.toLowerCase());
}

/// Trimmed, non-empty, without a leading '#', each once (case ignored).
List<String> lcCleanTags(Iterable<String> tags) {
  final seen = <String>{};
  return [
    for (final raw in tags)
      if (raw.trim().replaceFirst(RegExp(r'^#+'), '').trim() case final t when t.isNotEmpty && seen.add(t.toLowerCase())) t,
  ];
}

@immutable
class LcModule {
  const LcModule({required this.id, required this.track, required this.name, this.order = 0, this.done = false, this.summary = '', this.confidence = 0, this.wrapped});
  final String id, track, name, summary;
  final int order;
  final bool done;

  /// Module wrap-up: 1 (lost) .. 5 (could teach it); 0 = not wrapped up.
  final int confidence;
  final DateTime? wrapped;
  bool get needsRevisit => confidence > 0 && confidence <= 2;

  static String recordId(String id) => 'module:$id';
  LcModule copyWith({String? name, int? order, bool? done, String? summary, int? confidence, DateTime? wrapped}) => LcModule(
    id: id,
    track: track,
    name: name ?? this.name,
    order: order ?? this.order,
    done: done ?? this.done,
    summary: summary ?? this.summary,
    confidence: confidence ?? this.confidence,
    wrapped: wrapped ?? this.wrapped,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'track': track,
    'name': name,
    'order': order,
    if (done) 'done': true,
    if (summary.isNotEmpty) 'summary': summary,
    if (confidence > 0) 'confidence': confidence,
    if (wrapped != null) 'wrapped': _iso(wrapped),
  };
  factory LcModule.fromJson(Map<String, dynamic> j) => LcModule(
    id: j['id'] as String,
    track: j['track'] as String? ?? '',
    name: j['name'] as String? ?? '',
    order: _int(j['order']),
    done: j['done'] == true,
    summary: j['summary'] as String? ?? '',
    confidence: _int(j['confidence']).clamp(0, 5),
    wrapped: _date(j['wrapped']),
  );
}

/// What every device knows about a page. The page's blocks are in
/// [LcPageDoc], kept on the PC (and synced only when [synced]).
@immutable
class LcPage {
  const LcPage({
    required this.id,
    required this.title,
    this.track,
    this.module,
    this.lang = 'en',
    this.tags = const [],
    this.manualTags = const [],
    this.links = const [],
    this.order = 0,
    this.ai = false,
    this.daily,
    this.created,
    this.updated,
    this.words = 0,
    this.confidence = 0,
    this.kind = '',
  });
  final String id, title, lang;

  /// '' for a text page, 'canvas' for a canvas (its drawing is in
  /// [LcPageDoc.canvas]).
  final String kind;
  bool get isCanvas => kind == 'canvas';

  /// How well you know it: 0 not rated, 1 weak, 2 so-so, 3 confident.
  final int confidence;
  final String? track, module;

  /// Every tag: those set on the page plus `#tags` written in its text.
  final List<String> tags;

  /// Tags set on the page itself (the header's tag picker).
  final List<String> manualTags;

  /// Normalized titles this page links to ([[Title]]); backlinks read these.
  final List<String> links;
  final int order, words;

  /// Made by an AI and not yet edited by you.
  final bool ai;

  /// The day of a daily learning log (yyyy-MM-dd), else null.
  final String? daily;
  final DateTime? created, updated;
  bool get rtl => lang == 'ar';
  String get key => lcTitleKey(title);

  static String recordId(String id) => 'page:$id';
  LcPage copyWith({
    String? title,
    String? track,
    bool clearTrack = false,
    String? module,
    bool clearModule = false,
    String? lang,
    List<String>? tags,
    List<String>? manualTags,
    List<String>? links,
    int? order,
    bool? ai,
    DateTime? updated,
    int? words,
    int? confidence,
  }) => LcPage(
    id: id,
    title: title ?? this.title,
    track: clearTrack ? null : track ?? this.track,
    module: clearModule || clearTrack ? null : module ?? this.module,
    lang: lang ?? this.lang,
    tags: tags ?? this.tags,
    manualTags: manualTags ?? this.manualTags,
    links: links ?? this.links,
    order: order ?? this.order,
    ai: ai ?? this.ai,
    daily: daily,
    created: created,
    updated: updated ?? this.updated,
    words: words ?? this.words,
    confidence: confidence ?? this.confidence,
    kind: kind,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (kind.isNotEmpty) 'pkind': kind,
    if (confidence > 0) 'conf': confidence,
    if (track != null) 'track': track,
    if (module != null) 'module': module,
    'lang': lang,
    if (tags.isNotEmpty) 'tags': tags,
    if (manualTags.isNotEmpty) 'mtags': manualTags,
    if (links.isNotEmpty) 'links': links,
    'order': order,
    if (ai) 'ai': true,
    if (daily != null) 'daily': daily,
    'created': _iso(created ?? DateTime.now()),
    'updated': _iso(updated ?? DateTime.now()),
    if (words > 0) 'words': words,
  };
  factory LcPage.fromJson(Map<String, dynamic> j) => LcPage(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    track: j['track'] as String?,
    module: j['module'] as String?,
    lang: j['lang'] == 'ar' ? 'ar' : 'en',
    tags: _strings(j['tags']),
    manualTags: _strings(j['mtags']),
    links: _strings(j['links']),
    order: _int(j['order']),
    ai: j['ai'] == true,
    daily: j['daily'] as String?,
    created: _date(j['created']),
    updated: _date(j['updated']),
    words: _int(j['words']),
    confidence: _int(j['conf']).clamp(0, 3),
    kind: j['pkind'] == 'canvas' ? 'canvas' : '',
  );
}

enum LcBlockType {
  text,
  heading,
  code,
  math,
  image,
  file,
  callout,
  quote,
  cer,
  feynman,

  /// A Markdown table (text); column widths in `fields['w']`.
  table,

  /// A horizontal line.
  divider,

  /// A block from a plugin (lc_plugin.dart); `style` is the plugin id.
  plugin,
}

/// Callout styles.
const lcCalloutKinds = ['note', 'definition', 'example', 'warning', 'question'];

/// A callout's heading. It is part of the page, so it follows the page's
/// language (AR / EN), not the interface's.
String lcCalloutName(String style, {required bool arabic}) => switch (style) {
  'definition' => arabic ? 'تعريف' : 'Definition',
  'example' => arabic ? 'مثال' : 'Example',
  'warning' => arabic ? 'تنبيه' : 'Warning',
  'question' => arabic ? 'سؤال' : 'Question',
  _ => arabic ? 'ملاحظة' : 'Note',
};

/// A file kept in the PC's LearnCraft folder, named by its SHA-256.
@immutable
class LcFileRef {
  const LcFileRef({required this.hash, required this.name, required this.size, required this.mime});
  final String hash, name, mime;
  final int size;
  bool get isImage => mime.startsWith('image/');
  bool get isPdf => mime == 'application/pdf' || name.toLowerCase().endsWith('.pdf');
  String get ext {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  /// The stored file's name: hash plus the original extension.
  String get storedName => ext.isEmpty ? hash : '$hash.$ext';
  Map<String, dynamic> toJson() => {'hash': hash, 'name': name, 'size': size, 'mime': mime};
  static LcFileRef? fromJson(Object? raw) {
    if (raw is! Map || raw['hash'] is! String) return null;
    return LcFileRef(hash: raw['hash'] as String, name: raw['name'] as String? ?? 'file', size: _int(raw['size']), mime: raw['mime'] as String? ?? 'application/octet-stream');
  }
}

/// One block of a page. Pages are a flat list of blocks; [indent] makes the
/// outline. Text blocks hold light markup (see lc_markup.dart).
@immutable
class LcBlock {
  const LcBlock({
    required this.id,
    this.type = LcBlockType.text,
    this.text = '',
    this.indent = 0,
    this.style = '',
    this.caption = '',
    this.file,
    this.collapsed = false,
    this.fields = const {},
    this.ai = false,
  });
  final String id, text, style, caption;
  final LcBlockType type;
  final int indent;
  final LcFileRef? file;
  final bool collapsed, ai;

  /// Extra parts: CER (claim / evidence / reasoning), Feynman (unclear).
  final Map<String, String> fields;

  /// The same block under another id (a block made elsewhere that
  /// replaces this one in place).
  LcBlock withId(String id) => LcBlock(id: id, type: type, text: text, indent: indent, style: style, caption: caption, file: file, collapsed: collapsed, fields: fields, ai: ai);

  /// A bulleted text block (`style: 'bullet'`); plain text is a paragraph.
  bool get bullet => type == LcBlockType.text && (style == 'bullet' || style == 'number');

  /// A numbered list item (`style: 'number'`); counts with the items
  /// right above it at the same indent.
  bool get numbered => type == LcBlockType.text && style == 'number';

  /// Heading level (1-3) or callout kind or code language, by [type].
  int get level => int.tryParse(style)?.clamp(1, 3) ?? 1;

  factory LcBlock.create({LcBlockType type = LcBlockType.text, String text = '', int indent = 0, String style = '', LcFileRef? file, Map<String, String> fields = const {}}) =>
      LcBlock(id: lcNewId(), type: type, text: text, indent: indent, style: style, file: file, fields: fields);

  LcBlock copyWith({LcBlockType? type, String? text, int? indent, String? style, String? caption, LcFileRef? file, bool? collapsed, Map<String, String>? fields, bool? ai}) => LcBlock(
    id: id,
    type: type ?? this.type,
    text: text ?? this.text,
    indent: indent ?? this.indent,
    style: style ?? this.style,
    caption: caption ?? this.caption,
    file: file ?? this.file,
    collapsed: collapsed ?? this.collapsed,
    fields: fields ?? this.fields,
    ai: ai ?? this.ai,
  );

  /// All words in the block (for search, links and word counts).
  String get plain => [if (type == LcBlockType.table) LcTable.parse(text).plain else text, caption, ...fields.values, if (file != null) file!.name].where((s) => s.isNotEmpty).join(' ');

  Map<String, dynamic> toJson() => {
    'id': id,
    't': type.name,
    if (text.isNotEmpty) 'text': text,
    if (indent > 0) 'indent': indent,
    if (style.isNotEmpty) 'style': style,
    if (caption.isNotEmpty) 'caption': caption,
    if (file != null) 'file': file!.toJson(),
    if (collapsed) 'collapsed': true,
    if (fields.isNotEmpty) 'fields': fields,
    if (ai) 'ai': true,
  };
  factory LcBlock.fromJson(Map<String, dynamic> j) => LcBlock(
    id: j['id'] as String? ?? lcNewId(),
    type: _enum(LcBlockType.values, j['t'], LcBlockType.text),
    text: j['text'] as String? ?? '',
    indent: _int(j['indent']).clamp(0, 8),
    style: j['style'] as String? ?? '',
    caption: j['caption'] as String? ?? '',
    file: LcFileRef.fromJson(j['file']),
    collapsed: j['collapsed'] == true,
    fields: j['fields'] is Map ? {for (final e in (j['fields'] as Map).entries) '${e.key}': '${e.value}'} : const {},
    ai: j['ai'] == true,
  );
}

/// A highlight on a page's text, with an optional comment, tags and link.
@immutable
class LcHighlight {
  const LcHighlight({required this.id, required this.block, required this.text, this.note = '', this.tags = const [], this.link = '', this.color = 0, this.created});
  final String id, block, text, note, link;
  final List<String> tags;
  final int color;
  final DateTime? created;
  LcHighlight copyWith({String? note, List<String>? tags, String? link, int? color}) =>
      LcHighlight(id: id, block: block, text: text, note: note ?? this.note, tags: tags ?? this.tags, link: link ?? this.link, color: color ?? this.color, created: created);
  Map<String, dynamic> toJson() => {
    'id': id,
    'block': block,
    'text': text,
    if (note.isNotEmpty) 'note': note,
    if (tags.isNotEmpty) 'tags': tags,
    if (link.isNotEmpty) 'link': link,
    if (color != 0) 'color': color,
    'created': _iso(created ?? DateTime.now()),
  };
  factory LcHighlight.fromJson(Map<String, dynamic> j) => LcHighlight(
    id: j['id'] as String? ?? lcNewId(),
    block: j['block'] as String? ?? '',
    text: j['text'] as String? ?? '',
    note: j['note'] as String? ?? '',
    tags: _strings(j['tags']),
    link: j['link'] as String? ?? '',
    color: _int(j['color']).clamp(0, 4),
    created: _date(j['created']),
  );
}

/// A page's content: its blocks and highlights.
@immutable
class LcPageDoc {
  const LcPageDoc({required this.page, this.blocks = const [], this.highlights = const [], this.canvas, this.updated});
  final String page;
  final List<LcBlock> blocks;
  final List<LcHighlight> highlights;

  /// A canvas page's drawing (see lc_canvas.dart), else null.
  final Map<String, dynamic>? canvas;
  final DateTime? updated;
  LcPageDoc copyWith({List<LcBlock>? blocks, List<LcHighlight>? highlights, Map<String, dynamic>? canvas}) =>
      LcPageDoc(page: page, blocks: blocks ?? this.blocks, highlights: highlights ?? this.highlights, canvas: canvas ?? this.canvas, updated: DateTime.now());
  String get plain => [...blocks.map((b) => b.plain), ...lcCanvasTexts(canvas)].join('\n');
  int get words => RegExp(r'\S+').allMatches(plain).length;
  Iterable<LcFileRef> get files => [...blocks.map((b) => b.file).whereType<LcFileRef>(), ...lcCanvasElements(canvas).map((e) => LcFileRef.fromJson(e['file'])).whereType<LcFileRef>()];
  Map<String, dynamic> toJson() => {
    'page': page,
    'v': 2,
    'blocks': [for (final b in blocks) b.toJson()],
    if (highlights.isNotEmpty) 'highlights': [for (final h in highlights) h.toJson()],
    if (canvas != null) 'canvas': canvas,
    'updated': _iso(updated ?? DateTime.now()),
  };
  factory LcPageDoc.fromJson(Map<String, dynamic> j) => LcPageDoc(
    page: j['page'] as String? ?? '',
    blocks: [
      for (final b in (j['blocks'] as List? ?? const []))
        if (b is Map) _upgrade(LcBlock.fromJson(Map<String, dynamic>.from(b)), _int(j['v'])),
    ],
    highlights: [
      for (final h in (j['highlights'] as List? ?? const []))
        if (h is Map) LcHighlight.fromJson(Map<String, dynamic>.from(h)),
    ],
    canvas: j['canvas'] is Map ? Map<String, dynamic>.from(j['canvas'] as Map) : null,
    updated: _date(j['updated']),
  );
}

/// The canvas's elements as raw maps (bad entries skipped).
Iterable<Map<String, dynamic>> lcCanvasElements(Map<String, dynamic>? canvas) sync* {
  final els = canvas?['els'];
  if (els is! List) return;
  for (final e in els) {
    if (e is Map) yield Map<String, dynamic>.from(e);
  }
}

/// Text written on a canvas (text, notes, shape labels): for search,
/// word counts, [[links]] and #tags.
Iterable<String> lcCanvasTexts(Map<String, dynamic>? canvas) => lcCanvasElements(canvas).map((e) => e['text']).whereType<String>().where((t) => t.trim().isNotEmpty);

/// Ids of the pages placed on a canvas as cards.
Iterable<String> lcCanvasPageIds(Map<String, dynamic>? canvas) => lcCanvasElements(canvas).map((e) => e['page']).whereType<String>();

/// Version 1 pages were outlines: every text block was a bullet.
LcBlock _upgrade(LcBlock b, int version) {
  if (b.type == LcBlockType.text) {
    // Tables imported as text (some flattened into one line) become tables.
    final table = LcTable.looks(b.text) ? b.text.trim() : LcTable.unflatten(b.text);
    if (table != null) return b.copyWith(type: LcBlockType.table, text: table, style: '');
  }
  return version < 2 && b.type == LcBlockType.text && b.style.isEmpty && b.text.trim().isNotEmpty ? b.copyWith(style: 'bullet') : b;
}

enum LcCardType { basic, cloze, occlusion }

enum LcPhase { fresh, learning, review, relearning }

/// One review in a card's history: when, the rating (1-4) and the next
/// interval in days.
@immutable
class LcReviewLog {
  const LcReviewLog(this.at, this.rating, this.days);
  final DateTime at;
  final int rating;
  final double days;
  List<Object> toJson() => [_iso(at)!, rating, double.parse(days.toStringAsFixed(2))];
  static LcReviewLog? fromJson(Object? v) {
    if (v is! List || v.length < 3) return null;
    final at = _date(v[0]);
    if (at == null) return null;
    return LcReviewLog(at, _int(v[1], 3), _double(v[2]));
  }
}

/// FSRS memory state of a card.
@immutable
class LcCardState {
  const LcCardState({this.phase = LcPhase.fresh, this.due, this.stability = 0, this.difficulty = 0, this.reps = 0, this.lapses = 0, this.last, this.step = 0});
  final LcPhase phase;
  final DateTime? due, last;
  final double stability, difficulty;
  final int reps, lapses, step;
  Map<String, dynamic> toJson() => {
    'phase': phase.name,
    if (due != null) 'due': _iso(due),
    if (stability > 0) 's': double.parse(stability.toStringAsFixed(4)),
    if (difficulty > 0) 'd': double.parse(difficulty.toStringAsFixed(4)),
    if (reps > 0) 'reps': reps,
    if (lapses > 0) 'lapses': lapses,
    if (last != null) 'last': _iso(last),
    if (step > 0) 'step': step,
  };
  factory LcCardState.fromJson(Object? raw) {
    if (raw is! Map) return const LcCardState();
    return LcCardState(
      phase: _enum(LcPhase.values, raw['phase'], LcPhase.fresh),
      due: _date(raw['due']),
      stability: _double(raw['s']),
      difficulty: _double(raw['d']),
      reps: _int(raw['reps']),
      lapses: _int(raw['lapses']),
      last: _date(raw['last']),
      step: _int(raw['step']),
    );
  }
}

/// A rectangle on an image, in 0..1 of the image's width and height.
@immutable
class LcRect {
  const LcRect(this.x, this.y, this.w, this.h);
  final double x, y, w, h;
  List<double> toJson() => [
    for (final v in [x, y, w, h]) double.parse(v.toStringAsFixed(4)),
  ];
  static LcRect? fromJson(Object? v) => v is List && v.length == 4 ? LcRect(_double(v[0]), _double(v[1]), _double(v[2]), _double(v[3])) : null;
}

/// A spaced-repetition card with its review state and recent log.
@immutable
class LcCard {
  const LcCard({
    required this.id,
    required this.front,
    this.back = '',
    this.type = LcCardType.basic,
    this.track,
    this.page,
    this.block,
    this.lang = 'en',
    this.tags = const [],
    this.cloze = 0,
    this.state = const LcCardState(),
    this.log = const [],
    this.suspended = false,
    this.ai = false,
    this.image,
    this.masks = const [],
    this.mask = 0,
    this.created,
  });
  final String id, front, back, lang;
  final LcCardType type;
  final String? track, page, block;
  final List<String> tags;

  /// Cloze cards: which `{{cN::…}}` group this card asks (1-based).
  final int cloze;
  final LcCardState state;

  /// The last reviews, newest last (capped).
  final List<LcReviewLog> log;
  final bool suspended, ai;

  /// Image occlusion: the image (a file in the vault), every mask, and the
  /// one this card asks.
  final LcFileRef? image;
  final List<LcRect> masks;
  final int mask;
  final DateTime? created;

  bool get isNew => state.phase == LcPhase.fresh;
  bool get rtl => lang == 'ar';
  bool dueBy(DateTime when) => !suspended && !isNew && (state.due == null || !state.due!.isAfter(when));

  static String recordId(String id) => 'card:$id';
  LcCard copyWith({String? front, String? back, String? track, String? lang, List<String>? tags, LcCardState? state, List<LcReviewLog>? log, bool? suspended, bool? ai}) => LcCard(
    id: id,
    front: front ?? this.front,
    back: back ?? this.back,
    type: type,
    track: track ?? this.track,
    page: page,
    block: block,
    lang: lang ?? this.lang,
    tags: tags ?? this.tags,
    cloze: cloze,
    state: state ?? this.state,
    log: log ?? this.log,
    suspended: suspended ?? this.suspended,
    ai: ai ?? this.ai,
    image: image,
    masks: masks,
    mask: mask,
    created: created,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'front': front,
    if (back.isNotEmpty) 'back': back,
    'type': type.name,
    if (track != null) 'track': track,
    if (page != null) 'page': page,
    if (block != null) 'block': block,
    'lang': lang,
    if (tags.isNotEmpty) 'tags': tags,
    if (cloze > 0) 'cloze': cloze,
    'state': state.toJson(),
    if (log.isNotEmpty) 'log': [for (final l in log) l.toJson()],
    if (suspended) 'suspended': true,
    if (ai) 'ai': true,
    if (image != null) 'image': image!.toJson(),
    if (masks.isNotEmpty) 'masks': [for (final m in masks) m.toJson()],
    if (mask > 0) 'mask': mask,
    'created': _iso(created ?? DateTime.now()),
  };
  factory LcCard.fromJson(Map<String, dynamic> j) => LcCard(
    id: j['id'] as String,
    front: j['front'] as String? ?? '',
    back: j['back'] as String? ?? '',
    type: _enum(LcCardType.values, j['type'], LcCardType.basic),
    track: j['track'] as String?,
    page: j['page'] as String?,
    block: j['block'] as String?,
    lang: j['lang'] == 'ar' ? 'ar' : 'en',
    tags: _strings(j['tags']),
    cloze: _int(j['cloze']),
    state: LcCardState.fromJson(j['state']),
    log: [for (final l in (j['log'] as List? ?? const [])) ?LcReviewLog.fromJson(l)],
    suspended: j['suspended'] == true,
    ai: j['ai'] == true,
    image: LcFileRef.fromJson(j['image']),
    masks: [for (final m in (j['masks'] as List? ?? const [])) ?LcRect.fromJson(m)],
    mask: _int(j['mask']),
    created: _date(j['created']),
  );
}

enum LcQuestionStatus { open, resolved }

/// An open question or confusion, resolved by the page that answered it.
@immutable
class LcQuestion {
  const LcQuestion({
    required this.id,
    required this.text,
    this.track,
    this.page,
    this.status = LcQuestionStatus.open,
    this.answer,
    this.created,
    this.resolved,
    this.ai = false,
    this.notes = '',
    this.answers = const [],
  });
  final String id, text;

  /// Your thinking on it, written like a page (markup, [[links]]).
  final String notes;

  /// Pages that answer it (any space).
  final List<String> answers;
  final String? track, page, answer;

  /// Every page linked as an answer (the old single answer included).
  List<String> get answerPages => {?answer, ...answers}.toList();
  final LcQuestionStatus status;
  final DateTime? created, resolved;
  final bool ai;
  bool get open => status == LcQuestionStatus.open;
  static String recordId(String id) => 'q:$id';
  LcQuestion copyWith({String? text, LcQuestionStatus? status, String? answer, bool clearAnswer = false, String? notes, List<String>? answers}) => LcQuestion(
    id: id,
    text: text ?? this.text,
    notes: notes ?? this.notes,
    answers: answers ?? (clearAnswer ? const [] : this.answers),
    track: track,
    page: page,
    status: status ?? this.status,
    answer: clearAnswer ? null : answer ?? this.answer,
    created: created,
    resolved: (status ?? this.status) == LcQuestionStatus.resolved ? (resolved ?? DateTime.now()) : null,
    ai: ai,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    if (track != null) 'track': track,
    if (page != null) 'page': page,
    'status': status.name,
    if (answer != null) 'answer': answer,
    if (notes.isNotEmpty) 'notes': notes,
    if (answers.isNotEmpty) 'answers': answers,
    'created': _iso(created ?? DateTime.now()),
    if (resolved != null) 'resolved': _iso(resolved),
    if (ai) 'ai': true,
  };
  factory LcQuestion.fromJson(Map<String, dynamic> j) => LcQuestion(
    id: j['id'] as String,
    text: j['text'] as String? ?? '',
    track: j['track'] as String?,
    page: j['page'] as String?,
    status: _enum(LcQuestionStatus.values, j['status'], LcQuestionStatus.open),
    answer: j['answer'] as String?,
    notes: j['notes'] as String? ?? '',
    answers: _strings(j['answers']),
    created: _date(j['created']),
    resolved: _date(j['resolved']),
    ai: j['ai'] == true,
  );
}

enum LcSourceKind { file, link, video, book, article }

/// Something you learn from: a link, a video, a book, an article or a file
/// kept in the vault (a PDF opens in LearnCraft's reader). A source can have
/// a link and a file at once, plus a description of what it is.
@immutable
class LcSource {
  const LcSource({required this.id, required this.title, this.track, this.kind = LcSourceKind.link, this.url = '', this.about = '', this.file, this.progress = 0, this.created});
  final String id, title, url;

  /// What it is and why it matters (plain text, a few lines).
  final String about;
  final String? track;
  final LcSourceKind kind;
  final LcFileRef? file;

  /// 0..100, set by hand (or the last PDF page read).
  final int progress;
  final DateTime? created;
  static String recordId(String id) => 'src:$id';

  /// Host of [url] without "www." ("coursera.org"), or the url itself.
  String get host {
    final u = Uri.tryParse(url.contains('://') ? url : 'https://$url');
    final h = u?.host ?? '';
    return h.isEmpty ? url : h.replaceFirst(RegExp(r'^www\.'), '');
  }

  LcSource copyWith({String? title, String? url, String? about, LcSourceKind? kind, LcFileRef? file, bool clearFile = false, int? progress}) => LcSource(
    id: id,
    title: title ?? this.title,
    track: track,
    kind: kind ?? this.kind,
    url: url ?? this.url,
    about: about ?? this.about,
    file: clearFile ? null : file ?? this.file,
    progress: progress ?? this.progress,
    created: created,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (track != null) 'track': track,
    'kind': kind.name,
    if (url.isNotEmpty) 'url': url,
    if (about.isNotEmpty) 'about': about,
    if (file != null) 'file': file!.toJson(),
    if (progress > 0) 'progress': progress,
    'created': _iso(created ?? DateTime.now()),
  };
  factory LcSource.fromJson(Map<String, dynamic> j) => LcSource(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    track: j['track'] as String?,
    kind: _enum(LcSourceKind.values, j['kind'], LcSourceKind.link),
    url: j['url'] as String? ?? '',
    about: j['about'] as String? ?? '',
    file: LcFileRef.fromJson(j['file']),
    progress: _int(j['progress']).clamp(0, 100),
    created: _date(j['created']),
  );
}

/// Minutes studied on one day, per track, and cards reviewed.
@immutable
class LcStudyDay {
  const LcStudyDay({required this.day, this.minutes = const {}, this.reviews = 0});
  final String day;
  final Map<String, int> minutes;
  final int reviews;
  int get total => minutes.values.fold(0, (a, b) => a + b);
  static String recordId(String day) => 'study:$day';
  Map<String, dynamic> toJson() => {'day': day, if (minutes.isNotEmpty) 'minutes': minutes, if (reviews > 0) 'reviews': reviews};
  factory LcStudyDay.fromJson(Map<String, dynamic> j) =>
      LcStudyDay(day: j['day'] as String? ?? '', minutes: j['minutes'] is Map ? {for (final e in (j['minutes'] as Map).entries) '${e.key}': _int(e.value)} : const {}, reviews: _int(j['reviews']));
}

/// A PDF annotation (kept on the PC with the source).
@immutable
class LcAnnotation {
  const LcAnnotation({required this.id, required this.page, required this.text, this.rects = const [], this.note = '', this.tags = const [], this.color = 0, this.created});
  final String id, text, note;
  final int page, color;

  /// PDF-space rectangles (left, top, right, bottom), one per line.
  final List<List<double>> rects;
  final List<String> tags;
  final DateTime? created;
  LcAnnotation copyWith({String? note, List<String>? tags, int? color}) =>
      LcAnnotation(id: id, page: page, text: text, rects: rects, note: note ?? this.note, tags: tags ?? this.tags, color: color ?? this.color, created: created);
  Map<String, dynamic> toJson() => {
    'id': id,
    'page': page,
    'text': text,
    'rects': rects,
    if (note.isNotEmpty) 'note': note,
    if (tags.isNotEmpty) 'tags': tags,
    if (color != 0) 'color': color,
    'created': _iso(created ?? DateTime.now()),
  };
  factory LcAnnotation.fromJson(Map<String, dynamic> j) => LcAnnotation(
    id: j['id'] as String? ?? lcNewId(),
    page: _int(j['page'], 1),
    text: j['text'] as String? ?? '',
    rects: [
      for (final r in (j['rects'] as List? ?? const []))
        if (r is List && r.length == 4) [for (final v in r) _double(v)],
    ],
    note: j['note'] as String? ?? '',
    tags: _strings(j['tags']),
    color: _int(j['color']).clamp(0, 4),
    created: _date(j['created']),
  );
}

/// LearnCraft's own settings (synced).
@immutable
class LcSettings {
  const LcSettings({
    this.newPerDay = 20,
    this.retention = 0.9,
    this.reviewHour = 20,
    this.reviewMinute = 0,
    this.reviewReminder = true,
    this.theme = 'app',
    this.themes = const [],
    this.pluginsOff = const [],
    this.pluginsRemoved = const [],
  });

  /// Your themes, each a JSON definition (lc_theme.dart `lcParseTheme`).
  final List<String> themes;

  /// Plugins switched off everywhere (Plugins page). Everything else is on.
  final List<String> pluginsOff;

  /// Built-in plugins you deleted (they can be restored).
  final List<String> pluginsRemoved;

  /// Default notebook theme ('app' follows the app's colours).
  final String theme;
  final int newPerDay, reviewHour, reviewMinute;
  final double retention;
  final bool reviewReminder;
  static const recordId = 'settings';
  LcSettings copyWith({
    int? newPerDay,
    double? retention,
    int? reviewHour,
    int? reviewMinute,
    bool? reviewReminder,
    String? theme,
    List<String>? themes,
    List<String>? pluginsOff,
    List<String>? pluginsRemoved,
  }) => LcSettings(
    pluginsOff: pluginsOff ?? this.pluginsOff,
    pluginsRemoved: pluginsRemoved ?? this.pluginsRemoved,
    theme: theme ?? this.theme,
    themes: themes ?? this.themes,
    newPerDay: newPerDay ?? this.newPerDay,
    retention: retention ?? this.retention,
    reviewHour: reviewHour ?? this.reviewHour,
    reviewMinute: reviewMinute ?? this.reviewMinute,
    reviewReminder: reviewReminder ?? this.reviewReminder,
  );
  Map<String, dynamic> toJson() => {
    'new_per_day': newPerDay,
    'retention': retention,
    'review_hour': reviewHour,
    'review_minute': reviewMinute,
    'review_reminder': reviewReminder,
    'theme': theme,
    if (themes.isNotEmpty) 'themes': themes,
    if (pluginsOff.isNotEmpty) 'plugins_off': pluginsOff,
    if (pluginsRemoved.isNotEmpty) 'plugins_removed': pluginsRemoved,
  };
  factory LcSettings.fromJson(Map<String, dynamic> j) => LcSettings(
    newPerDay: _int(j['new_per_day'], 20).clamp(0, 500),
    retention: _double(j['retention'], 0.9).clamp(0.7, 0.97),
    reviewHour: _int(j['review_hour'], 20).clamp(0, 23),
    reviewMinute: _int(j['review_minute']).clamp(0, 59),
    reviewReminder: j['review_reminder'] != false,
    theme: j['theme'] as String? ?? 'app',
    themes: [for (final x in (j['themes'] is List ? j['themes'] as List : const [])) '$x'],
    pluginsOff: [for (final x in (j['plugins_off'] is List ? j['plugins_off'] as List : const [])) '$x'],
    pluginsRemoved: [for (final x in (j['plugins_removed'] is List ? j['plugins_removed'] as List : const [])) '$x'],
  );
}

/// Session types on the schedule (lectures, labs, exams…).
const lcSessionTypes = ['lecture', 'lab', 'tutorial', 'study', 'exam', 'deadline'];
