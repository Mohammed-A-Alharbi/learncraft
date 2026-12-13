import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/entry.dart';
import '../../core/recurrence.dart';
import '../../core/reminder_offset.dart';
import '../../core/search_text.dart';
import '../../core/workspace_controller.dart';
import '../../data/sync_record.dart';
import 'lc_features.dart';
import 'lc_plugin_def.dart';
import 'lc_fsrs.dart';
import 'lc_history.dart';
import 'lc_io.dart';
import 'lc_local.dart';
import 'lc_local_vault.dart';
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_store.dart';

/// True on the desktop apps (Windows, macOS, Linux): features that hand the
/// vault folder to other programs (Claude Code, the AI inbox, opening files
/// in their apps, exports to a folder) are desktop-only. Editing works
/// everywhere.
bool get lcDesktop => !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux);

/// A picked or dropped file.
class LcPick {
  const LcPick(this.name, {this.path, this.read});
  final String name;
  final String? path;
  final Future<Uint8List> Function()? read;
  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

class LcException implements Exception {
  const LcException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Everything LearnCraft does. Created when the LearnCraft screen opens and
/// disposed when it closes: nothing runs while the service is not open.
class LcController extends ChangeNotifier {
  LcController(this.workspace, {this.authoring = true, DateTime Function()? now}) : _now = now ?? DateTime.now;
  final WorkspaceController workspace;

  /// Editing allowed. False shows the library read-only.
  final bool authoring;
  final DateTime Function() _now;
  DateTime get now => _now();

  LcLocal? _local;
  LcLocal? get local => _local;
  bool ready = false, _disposed = false;
  String? error;

  final Map<String, LcPageDoc> _docs = {};
  final Map<String, Timer> _saveTimers = {};
  StreamSubscription<Set<String>>? _external;

  Future<void> open() async {
    if (ready) return;
    try {
      _local = await LcLocal.open(workspace.vault);
    } catch (e) {
      error = 'Could not open the vault. $e';
    }
    ready = true;
    LcLocal.restored.addListener(_restored);
    _external = workspace.externalChanges.listen(_externalChange);
    if (!_disposed) notifyListeners();
    // Tidy unused files once per session, after things settle.
    if (_local != null) {
      _gcTimer = Timer(const Duration(seconds: 45), () => unawaited(_collectFiles()));
    }
  }

  Timer? _gcTimer;

  /// A backup was restored into this PC's store: read pages afresh (pages
  /// with unsaved typing keep it).
  void _restored() {
    _docs.removeWhere((id, _) => !_saveTimers.containsKey(id));
    _changed();
  }

  /// Another program (an editor, a sync tool) changed vault files: pages
  /// read from them are read again. A page with unsaved typing keeps it.
  void _externalChange(Set<String> paths) {
    final local = _local;
    if (local is LcVaultLocal) local.invalidate(paths);
    final all = paths.contains('*');
    _docs.removeWhere((id, _) => !_saveTimers.containsKey(id) && (all || paths.contains(LcVaultLocal.docPath(id))));
    _wordSets.clear();
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    LcLocal.restored.removeListener(_restored);
    unawaited(_external?.cancel());
    for (final t in _saveTimers.values) {
      t.cancel();
    }
    // Leaving: what was typed is saved first.
    final unsaved = [for (final id in _saveTimers.keys) ?_docs[id]];
    _studyTimer?.cancel();
    _gcTimer?.cancel();
    final local = _local;
    unawaited(() async {
      for (final doc in unsaved) {
        await _persist(doc);
      }
      await local?.close();
    }());
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // -----------------------------------------------------------------------
  // Tracks and modules
  // -----------------------------------------------------------------------

  Future<LcTrack> saveTrack(LcTrack t) async {
    await workspace.lcSave([workspace.lcTrackRecord(t)]);
    return t;
  }

  Future<LcTrack> createTrack({required String name, LcTrackType type = LcTrackType.course, String provider = '', String lang = 'en', DateTime? target, int tone = 0}) =>
      saveTrack(LcTrack(id: lcNewId(), name: name.trim(), type: type, provider: provider.trim(), lang: lang, target: target, tone: tone, created: now, order: _nextSideOrder));

  /// Deletes a track with its modules, pages (and their content and files),
  /// cards, questions, sources and schedule.
  /// Deletes a space and everything in it from the vault: its
  /// modules, pages (content, files and images), cards,
  /// questions, sources, sessions and study time. Tags only it used
  /// disappear with it; tags used anywhere else in the app stay.
  /// Where AI mate keeps a page's conversation (this PC only).
  String? mateFolder(String page) {
    final local = _local;
    return local == null || local.root.isEmpty ? null : LcIo.join(LcIo.join(LcIo.join(local.root, 'companion'), 'mate'), page);
  }

  Future<void> _forgetChat(String page) async {
    final folder = mateFolder(page);
    if (folder == null) return;
    try {
      await LcIo.deleteTree(folder);
    } catch (_) {}
  }

  Future<void> deleteTrack(LcTrack t) async {
    final pages = workspace.lcPages.where((p) => p.track == t.id).toList();
    // Files only this space used go now, even ones added this session.
    final gone = <String>{
      for (final s in workspace.lcSources.where((s) => s.track == t.id))
        if (s.file != null) s.file!.hash,
    };
    for (final p in pages) {
      final d = _docs[p.id] ?? await _local?.readDoc(p.id);
      if (d != null) gone.addAll(d.files.map((f) => f.hash));
      history.forget(p.id);
    }
    final records = <SyncRecord>[
      workspace.lcTrackRecord(t, deleted: true),
      for (final m in workspace.lcModulesOf(t.id)) workspace.lcModuleRecord(m, deleted: true),
      for (final c in workspace.lcCardsOf(track: t.id)) workspace.lcCardRecord(c, deleted: true),
      for (final q in workspace.lcQuestions.where((q) => q.track == t.id)) workspace.lcQuestionRecord(q, deleted: true),
      for (final s in workspace.lcSources.where((s) => s.track == t.id)) workspace.lcSourceRecord(s, deleted: true),
    ];
    for (final s in workspace.lcSessions.where((e) => e.extra['track'] == t.id)) {
      await workspace.delete(s);
    }
    for (final p in pages) {
      records.addAll(await _pageDeletion(p));
    }
    // Study time kept per space.
    for (final day in workspace.lcStudyDays.where((d) => d.minutes.containsKey(t.id))) {
      final next = LcStudyDay(day: day.day, minutes: {...day.minutes}..remove(t.id), reviews: day.reviews);
      records.add(workspace.lcRecord(LcStudyDay.recordId(day.day), 'lcstudy', next.toJson()));
    }
    await workspace.lcSave(records);
    for (final p in pages) {
      await _forgetChat(p.id);
    }
    _freshFiles.removeAll(gone);
    _local?.sessionFiles.removeAll(gone);
    await _collectFiles();
  }

  Future<LcModule> saveModule(LcModule m) async {
    await workspace.lcSave([workspace.lcModuleRecord(m)]);
    return m;
  }

  Future<LcModule> createModule(String track, String name) => saveModule(LcModule(id: lcNewId(), track: track, name: name.trim(), order: workspace.lcModulesOf(track).length));

  /// Deletes a module; its pages stay in the track.
  Future<void> deleteModule(LcModule m) =>
      workspace.lcSave([workspace.lcModuleRecord(m, deleted: true), for (final p in workspace.lcPages.where((p) => p.module == m.id)) workspace.lcPageRecord(p.copyWith(clearModule: true))]);

  Future<void> reorderModules(List<LcModule> ordered) => workspace.lcSave([
    for (var i = 0; i < ordered.length; i++)
      if (ordered[i].order != i) workspace.lcModuleRecord(ordered[i].copyWith(order: i)),
  ]);

  /// Moves [page] into [track] and [module] (null: no module; a null track
  /// makes it a loose page), just before [before] or else last, and
  /// renumbers that group. Used by drag and drop.
  Future<void> placePage(LcPage page, {required String? track, String? module, LcPage? before}) {
    final group = [
      for (final x in workspace.lcPages)
        if (x.id != page.id && x.daily == null && x.track == track && x.module == (track == null ? null : module)) x,
    ];
    final at = before == null ? -1 : group.indexWhere((x) => x.id == before.id);
    final moved = page.copyWith(track: track, clearTrack: track == null, module: module, clearModule: module == null);
    group.insert(at < 0 ? group.length : at, moved);
    return workspace.lcSave([
      for (var i = 0; i < group.length; i++)
        if (group[i].id == page.id || group[i].order != i) workspace.lcPageRecord(group[i].copyWith(order: i)),
    ]);
  }

  /// Gives [track] the [status] and puts it just before [before] (or last)
  /// in the manual order. Used by drag and drop.
  // -----------------------------------------------------------------------
  // Sidebar order: spaces, dividers and headings share one order.
  // -----------------------------------------------------------------------

  /// Spaces and marks in sidebar order (an item is an LcTrack or an LcSideMark).
  List<Object> get sideItems {
    int order(Object x) => x is LcTrack ? x.order : (x as LcSideMark).order;
    DateTime made(Object x) => (x is LcTrack ? x.created : (x as LcSideMark).created) ?? DateTime(0);
    return [...workspace.lcTracks, ...workspace.lcMarks]..sort((a, b) {
      final o = order(a).compareTo(order(b));
      return o != 0 ? o : made(a).compareTo(made(b));
    });
  }

  int get _nextSideOrder => sideItems.fold<int>(-1, (m, x) => x is LcTrack ? (x.order > m ? x.order : m) : ((x as LcSideMark).order > m ? x.order : m)) + 1;

  static String _sideId(Object x) => x is LcTrack ? 'track:${x.id}' : 'mark:${(x as LcSideMark).id}';

  /// Puts [item] (a space or a mark, already carrying its new status) just
  /// before [before], or last; renumbers what moved.
  Future<void> _place(Object item, Object? before) {
    final id = _sideId(item);
    final all = [
      for (final x in sideItems)
        if (_sideId(x) != id) x,
    ];
    final at = before == null ? -1 : all.indexWhere((x) => _sideId(x) == _sideId(before));
    all.insert(at < 0 ? all.length : at, item);
    return workspace.lcSave([
      for (var i = 0; i < all.length; i++)
        if (_sideId(all[i]) == id || (all[i] is LcTrack ? (all[i] as LcTrack).order : (all[i] as LcSideMark).order) != i)
          all[i] is LcTrack ? workspace.lcTrackRecord((all[i] as LcTrack).copyWith(order: i)) : workspace.lcMarkRecord((all[i] as LcSideMark).copyWith(order: i)),
    ]);
  }

  /// Moves [track] into [status], just before [before] (a space or a mark), or last.
  Future<void> placeTrack(LcTrack track, {required LcTrackStatus status, Object? before}) => _place(track.copyWith(status: status), before);

  /// Moves [mark] into [status], just before [before], or last.
  Future<void> placeMark(LcSideMark mark, {required LcTrackStatus status, Object? before}) => _place(mark.copyWith(status: status), before);

  /// Adds a divider or heading to [status], before [before] or last.
  Future<LcSideMark> addMark(LcMarkKind kind, {String title = '', LcTrackStatus status = LcTrackStatus.active, Object? before}) async {
    final mark = LcSideMark(id: lcNewId(), kind: kind, title: title.trim(), status: status, order: _nextSideOrder, created: now);
    await _place(mark, before);
    return mark;
  }

  // -----------------------------------------------------------------------
  // Space tags
  // -----------------------------------------------------------------------

  /// Puts [tag] on exactly the spaces in [ids] (adds and removes).
  Future<void> setTagSpaces(String tag, Set<String> ids) {
    final clean = lcCleanTags([tag]).firstOrNull;
    if (clean == null) return Future.value();
    return workspace.lcSave([
      for (final t in workspace.lcTracks)
        if (ids.contains(t.id) && !t.hasTag(clean))
          workspace.lcTrackRecord(t.copyWith(tags: [...t.tags, clean]))
        else if (!ids.contains(t.id) && t.hasTag(clean))
          workspace.lcTrackRecord(t.copyWith(tags: t.tags.where((x) => x.toLowerCase() != clean.toLowerCase()).toList())),
    ]);
  }

  /// Renames [from] to [to] on every space (merging if [to] exists).
  Future<void> renameSpaceTag(String from, String to) {
    final clean = lcCleanTags([to]).firstOrNull;
    if (clean == null) return Future.value();
    return workspace.lcSave([
      for (final t in workspace.lcTracks)
        if (t.hasTag(from)) workspace.lcTrackRecord(t.copyWith(tags: lcCleanTags([for (final x in t.tags) x.toLowerCase() == from.toLowerCase() ? clean : x]))),
    ]);
  }

  /// Takes [tag] off every space.
  Future<void> deleteSpaceTag(String tag) => setTagSpaces(tag, const {});

  Future<void> saveMark(LcSideMark mark) => workspace.lcSave([workspace.lcMarkRecord(mark)]);
  Future<void> deleteMark(LcSideMark mark) => workspace.lcSave([workspace.lcMarkRecord(mark, deleted: true)]);

  /// Moves a space or mark one place up ([by] -1) or down (1) within its
  /// status group, past one neighbour.
  Future<void> nudgeSide(Object item, int by) {
    final status = item is LcTrack ? item.status : (item as LcSideMark).status;
    final group = [
      for (final x in sideItems)
        if ((x is LcTrack ? x.status : (x as LcSideMark).status) == status) x,
    ];
    final i = group.indexWhere((x) => _sideId(x) == _sideId(item));
    final j = i + by;
    if (i < 0 || j < 0 || j >= group.length) return Future.value();
    // Moving down = going before the item after the next one.
    final before = by < 0 ? group[j] : (j + 1 < group.length ? group[j + 1] : null);
    if (before == null) {
      // Last in the group: place right after the current last item.
      final all = sideItems;
      final lastAt = all.indexWhere((x) => _sideId(x) == _sideId(group.last));
      return _place(item, lastAt + 1 < all.length ? all[lastAt + 1] : null);
    }
    return _place(item, before);
  }

  Future<void> reorderPages(List<LcPage> ordered) => workspace.lcSave([
    for (var i = 0; i < ordered.length; i++)
      if (ordered[i].order != i) workspace.lcPageRecord(ordered[i].copyWith(order: i)),
  ]);

  // -----------------------------------------------------------------------
  // Pages
  // -----------------------------------------------------------------------

  /// A title not used by another page ("Title", "Title 2", …).
  String freeTitle(String title) {
    final base = title.trim().isEmpty ? 'Untitled' : title.trim();
    var candidate = base;
    var n = 2;
    while (workspace.lcPageByTitle(candidate) != null) {
      candidate = '$base $n';
      n++;
    }
    return candidate;
  }

  Future<LcPage> createPage({required String title, String? track, String? module, String? lang, List<LcBlock>? blocks, String? daily, bool ai = false, bool canvas = false}) async {
    _requireAuthoring();
    final page = LcPage(
      id: lcNewId(),
      title: freeTitle(title),
      track: track,
      module: module,
      lang: lang ?? workspace.lcTrack(track)?.lang ?? 'en',
      order: workspace.lcPagesOf(track, module: module).length,
      daily: daily,
      ai: ai,
      created: now,
      updated: now,
      kind: canvas ? 'canvas' : '',
    );
    final doc = canvas ? LcPageDoc(page: page.id, canvas: const {'v': 1, 'els': []}, updated: now) : LcPageDoc(page: page.id, blocks: blocks ?? [LcBlock.create()], updated: now);
    _docs[page.id] = doc;
    await _local!.writeDoc(doc);
    await workspace.lcSave([workspace.lcPageRecord(_metaFor(page, doc))]);
    return page;
  }

  /// Opens the page titled [title], creating it (in [track]) when missing.
  Future<LcPage> pageForLink(String title, {String? track, String? lang}) async {
    final existing = workspace.lcPageByTitle(title);
    if (existing != null) return existing;
    return createPage(title: title, track: track, lang: lang);
  }

  /// Open pages kept in memory; older clean ones are dropped (they are on
  /// disk), unsaved ones never.
  static const _docCacheSize = 40;

  void _touch(String pageId, LcPageDoc doc) {
    _docs.remove(pageId);
    _docs[pageId] = doc;
    if (_docs.length <= _docCacheSize) return;
    for (final id in _docs.keys.toList()) {
      if (_docs.length <= _docCacheSize) break;
      if (!_saveTimers.containsKey(id) && id != pageId) _docs.remove(id);
    }
  }

  Future<LcPageDoc> doc(String pageId) async {
    final cached = _docs[pageId];
    if (cached != null) {
      _touch(pageId, cached);
      return cached;
    }
    LcPageDoc? doc;
    if (_local != null) doc = await _local!.readDoc(pageId);
    if (doc == null) {
      return LcPageDoc(page: pageId);
    }
    _touch(pageId, doc);
    return doc;
  }

  /// Whether the vault holds the page's content (false when its content
  /// file is missing, e.g. not copied over yet by a sync tool).
  Future<bool> hasContent(String pageId) async => _docs.containsKey(pageId) || (_local != null && await _local!.readDoc(pageId) != null);

  LcPageDoc? cachedDoc(String pageId) => _docs[pageId];

  /// Undo/redo of page edits (memory only; see LcHistory).
  final history = LcHistory();

  /// Keeps an edit in memory at once and writes it shortly after (typing
  /// stays fast); [immediate] writes now.
  void updateDoc(LcPageDoc doc, {bool immediate = false}) {
    _requireAuthoring();
    _docs[doc.page] = doc;
    _saveTimers.remove(doc.page)?.cancel();
    if (immediate) {
      unawaited(_persist(doc));
    } else {
      _saveTimers[doc.page] = Timer(const Duration(milliseconds: 700), () {
        _saveTimers.remove(doc.page);
        unawaited(_persist(doc));
      });
    }
    _changed();
  }

  Future<void> flush(String pageId) async {
    final t = _saveTimers.remove(pageId);
    if (t == null) return;
    t.cancel();
    final doc = _docs[pageId];
    if (doc != null) await _persist(doc);
  }

  Future<void> _persist(LcPageDoc doc) async {
    try {
      await _local?.writeDoc(doc);
      final page = workspace.lcPage(doc.page);
      if (page == null) return;
      final next = _metaFor(page, doc);
      if (_metaChanged(page, next)) {
        await workspace.lcSave([workspace.lcPageRecord(next)]);
      }
    } catch (e) {
      error = 'Could not save the page. $e';
      _changed();
    }
  }

  LcPage _metaFor(LcPage page, LcPageDoc doc) {
    final links = <String>{};
    final inline = <String>{};
    for (final b in doc.blocks) {
      for (final text in lcMarkupTextsOf(b)) {
        links.addAll(lcLinksIn(text).map(lcTitleKey));
        inline.addAll(lcTagsIn(text));
      }
    }
    // A canvas links to the pages on it and to [[links]] in its text.
    for (final text in lcCanvasTexts(doc.canvas)) {
      links.addAll(lcLinksIn(text).map(lcTitleKey));
      inline.addAll(lcTagsIn(text));
    }
    for (final id in lcCanvasPageIds(doc.canvas)) {
      final other = workspace.lcPage(id);
      if (other != null && other.id != page.id) links.add(other.key);
    }
    final tags = {...page.manualTags, ...inline}.toList()..sort();
    return page.copyWith(links: links.toList()..sort(), tags: tags, words: doc.words);
  }

  bool _metaChanged(LcPage a, LcPage b) => !listEquals(a.links, b.links) || !listEquals(a.tags, b.tags) || (a.words - b.words).abs() >= 25 || (a.words == 0) != (b.words == 0);

  Future<void> savePageMeta(LcPage page) async {
    final doc = _docs[page.id];
    await workspace.lcSave([workspace.lcPageRecord(doc == null ? page.copyWith(updated: now) : _metaFor(page, doc).copyWith(updated: now))]);
  }

  /// Renames a page and updates `[[links]]` to it in every page on this PC.
  Future<LcPage> renamePage(LcPage page, String title) async {
    _requireAuthoring();
    final clean = title.trim();
    if (clean.isEmpty || clean == page.title) return page;
    final other = workspace.lcPageByTitle(clean);
    if (other != null && other.id != page.id) {
      throw const LcException('Another page already has this title.');
    }
    final renamed = page.copyWith(title: clean, updated: now);
    final records = <SyncRecord>[workspace.lcPageRecord(renamed)];
    for (final source in workspace.lcBacklinks(page)) {
      final d = await doc(source.id);
      final blocks = [
        for (final b in d.blocks) b.copyWith(text: lcRenameLinks(b.text, page.title, clean), fields: {for (final e in b.fields.entries) e.key: lcRenameLinks(e.value, page.title, clean)}),
      ];
      final next = d.copyWith(blocks: blocks);
      _docs[source.id] = next;
      await _local!.writeDoc(next);
      records.add(workspace.lcPageRecord(_metaFor(source, next)));
    }
    await workspace.lcSave(records);
    return renamed;
  }

  Future<List<SyncRecord>> _pageDeletion(LcPage p) async {
    _docs.remove(p.id);
    await _local?.deleteDoc(p.id);
    return [workspace.lcPageRecord(p, deleted: true), for (final c in workspace.lcCardsOf(page: p.id)) workspace.lcCardRecord(c, deleted: true)];
  }

  /// Deletes a page with its content, synced copy and cards.
  Future<void> deletePage(LcPage p) async {
    _requireAuthoring();
    await workspace.lcSave(await _pageDeletion(p));
    await _forgetChat(p.id);
    await _collectFiles();
  }

  Future<void> movePage(LcPage p, {String? track, String? module}) => workspace.lcSave([
    workspace.lcPageRecord(
      p.copyWith(
        track: track,
        clearTrack: track == null,
        module: module,
        clearModule: module == null,
        order: workspace.lcPagesOf(track, module: module).length,
      ),
    ),
  ]);

  /// Removes files no page, card or source uses any more.
  Future<void> _collectFiles() async {
    final local = _local;
    // Not while the account is switching (its records are empty then).
    if (local == null || workspace.loading) return;
    try {
      final used = <String>{..._freshFiles, ...local.sessionFiles, for (final d in _docs.values) ...d.files.map((f) => f.hash)};
      // Any content hash a record in this vault mentions (sources,
      // cards and so on) stays.
      final hashPattern = RegExp(r'[0-9a-f]{64}');
      for (final r in await workspace.recordsOnDevice(lcServiceId)) {
        if (r.deleted) continue;
        used.addAll(hashPattern.allMatches(jsonEncode(r.payload)).map((m) => m.group(0)!));
      }
      for (final id in await local.docIds()) {
        final d = await local.readDoc(id);
        if (d != null) used.addAll(d.files.map((f) => f.hash));
      }
      for (final hash in await local.fileHashes()) {
        // Checked again here: a file added while this ran stays.
        if (_freshFiles.contains(hash) || local.sessionFiles.contains(hash)) continue;
        if (!used.contains(hash)) {
          await local.removeFile(LcFileRef(hash: hash, name: '', size: 0, mime: ''));
        }
      }
    } catch (_) {
      // Cleaning is best effort; never blocks a delete.
    }
  }

  // -----------------------------------------------------------------------
  // Files and images
  // -----------------------------------------------------------------------

  /// Files added this session: never tidied away, even before the page
  /// that uses them is saved.
  final Set<String> _freshFiles = {};

  Future<LcFileRef> addFile(String name, Uint8List bytes) async {
    _requireAuthoring();
    final ref = await _local!.addFile(name, bytes);
    _freshFiles.add(ref.hash);
    return ref;
  }

  /// A file the user picked or dropped: read from its path where there is
  /// one (desktop, phones), else from its bytes (the web).
  Future<LcFileRef> addPicked(LcPick f) async {
    if (!kIsWeb && f.path != null) return addFilePath(f.path!);
    final read = f.read;
    if (read == null) throw const LcException('Could not read the file.');
    return addFile(f.name, await read());
  }

  Future<LcFileRef> addFilePath(String path) async {
    _requireAuthoring();
    final ref = await _local!.addFilePath(path);
    _freshFiles.add(ref.hash);
    return ref;
  }

  /// Image bytes for display, from the vault.
  Future<Uint8List?> imageBytes(LcFileRef file) async => await _local?.readFile(file);

  // -----------------------------------------------------------------------
  // Cards and reviews
  // -----------------------------------------------------------------------

  Fsrs get fsrs => Fsrs(retention: workspace.lcSettings.retention);

  /// Cards made from a block: one per cloze group, or a basic card when the
  /// text has a `question :: answer` (or a "?" sentence and an answer).
  List<LcCard> cardsFromBlock(LcPage page, LcBlock block) {
    final text = block.text.trim();
    if (text.isEmpty) return const [];
    final groups = lcClozeGroups(text);
    LcCard base(String front, String back, int cloze) => LcCard(
      id: lcNewId(),
      front: front,
      back: back,
      type: cloze > 0 ? LcCardType.cloze : LcCardType.basic,
      track: page.track,
      page: page.id,
      block: block.id,
      lang: page.lang,
      tags: page.tags,
      cloze: cloze,
      created: now,
    );
    if (groups.isNotEmpty) {
      return [for (final g in groups) base(text, '', g)];
    }
    final split = text.indexOf('::');
    if (split > 0) {
      return [base(text.substring(0, split).trim(), text.substring(split + 2).trim(), 0)];
    }
    final q = text.indexOf('?');
    if (q > 0 && q < text.length - 1) {
      return [base(text.substring(0, q + 1).trim(), text.substring(q + 1).trim(), 0)];
    }
    return [base('${page.title} — ?', text, 0)];
  }

  Future<void> saveCards(List<LcCard> cards) => workspace.lcSave([for (final c in cards) workspace.lcCardRecord(c)]);

  Future<void> deleteCard(LcCard c) => workspace.lcSave([workspace.lcCardRecord(c, deleted: true)]);

  /// New cards first introduced today.
  int newIntroducedToday() => workspace.lcNewToday(now);

  /// Today's queue: due cards (learning first, most overdue first), then
  /// new cards up to the daily limit.
  List<LcCard> queue({String? track}) => workspace.lcQueue(now, track: track);

  int dueCount({String? track}) => queue(track: track).length;

  /// Rates a card; returns its new state.
  Future<void> _studyLog = Future.value();

  Future<LcCard> rate(LcCard card, int rating) async {
    final t = now;
    final state = fsrs.rate(card.state, rating, t);
    final days = state.due == null ? 0.0 : state.due!.difference(t).inMinutes / 1440.0;
    final log = [...card.log, LcReviewLog(t, rating, days)];
    final next = card.copyWith(state: state, log: log.length > 30 ? log.sublist(log.length - 30) : log);
    await workspace.lcSave([workspace.lcCardRecord(next)]);
    // One at a time: each log reads the day before writing it.
    _studyLog = _studyLog.then((_) => workspace.lcLogStudy(reviews: 1, at: t)).catchError((_) {});
    await _studyLog;
    return next;
  }

  /// What each rating would give, for the buttons ("10 min", "3 d").
  Map<int, String> previews(LcCard card) {
    final t = now;
    return {
      for (final g in [1, 2, 3, 4]) g: Fsrs.describe(t, fsrs.rate(card.state, g, t).due),
    };
  }

  /// Due reviews for each of the next [days] days (forecast).
  List<int> forecast({int days = 14}) {
    final start = DateTime(now.year, now.month, now.day);
    final counts = List.filled(days, 0);
    for (final c in workspace.lcCards) {
      if (c.suspended || c.isNew || c.state.due == null) continue;
      final d = c.state.due!;
      final i = DateTime(d.year, d.month, d.day).difference(start).inDays;
      counts[i.clamp(0, days - 1)] += i < days ? 1 : 0;
    }
    return counts;
  }

  /// Share of reviews (not first sightings) answered without "Again" in the
  /// last [days] days; null without data.
  double? retention({int days = 30, String? track}) {
    final since = now.subtract(Duration(days: days));
    var total = 0, good = 0;
    for (final c in workspace.lcCards) {
      if (track != null && c.track != track) continue;
      for (var i = 1; i < c.log.length; i++) {
        final l = c.log[i];
        if (l.at.isBefore(since)) continue;
        // Only reviews of graduated intervals measure memory.
        if (c.log[i - 1].days < 1) continue;
        total++;
        if (l.rating > 1) good++;
      }
    }
    return total == 0 ? null : good / total;
  }

  /// Days in a row (ending today or yesterday) with study or reviews.
  int streak() {
    final active = <String>{
      for (final d in workspace.lcStudyDays)
        if (d.total > 0 || d.reviews > 0) d.day,
      for (final c in workspace.lcCards)
        for (final l in c.log) lcDayKey(l.at),
    };
    var day = DateTime(now.year, now.month, now.day);
    if (!active.contains(lcDayKey(day))) {
      day = day.subtract(const Duration(days: 1));
    }
    var n = 0;
    while (active.contains(lcDayKey(day))) {
      n++;
      day = day.subtract(const Duration(days: 1));
    }
    return n;
  }

  // -----------------------------------------------------------------------
  // Questions, sources, study time
  // -----------------------------------------------------------------------

  Future<LcQuestion> addQuestion(String text, {String? track, String? page}) async {
    final q = LcQuestion(id: lcNewId(), text: text.trim(), track: track, page: page, created: now);
    await workspace.lcSave([workspace.lcQuestionRecord(q)]);
    return q;
  }

  Future<void> saveQuestion(LcQuestion q) => workspace.lcSave([workspace.lcQuestionRecord(q)]);
  Future<void> deleteQuestion(LcQuestion q) => workspace.lcSave([workspace.lcQuestionRecord(q, deleted: true)]);

  // -----------------------------------------------------------------------
  // Plugins
  // -----------------------------------------------------------------------

  /// Saves a plugin definition you made (new or changed).
  Future<void> savePluginDef(LcPluginDefinition def) => workspace.lcSave([workspace.lcPluginRecord(def)]);

  /// Deletes a plugin you made. Blocks already written stay in their pages
  /// (shown as plain text) and come back if a plugin with the id returns.
  Future<void> deletePluginDef(LcPluginDefinition def) async {
    await workspace.lcSave([
      workspace.lcPluginRecord(def, deleted: true),
      for (final t in workspace.lcTracks)
        if (t.plugins.contains(def.id)) workspace.lcTrackRecord(t.copyWith(plugins: t.plugins.where((x) => x != def.id).toList())),
    ]);
  }

  /// Deletes a plugin from the app: yours are deleted, built-in ones are
  /// removed (restorable). It leaves every space; blocks already in pages
  /// keep their text.
  Future<void> deletePlugin(String id) async {
    final def = workspace.lcPluginDefs.where((d) => d.id == id).firstOrNull;
    if (def != null) return deletePluginDef(def);
    final s = workspace.lcSettings;
    await workspace.lcSave([
      for (final t in workspace.lcTracks)
        if (t.plugins.contains(id)) workspace.lcTrackRecord(t.copyWith(plugins: t.plugins.where((x) => x != id).toList())),
    ]);
    await workspace.lcSaveSettings(s.copyWith(pluginsRemoved: ({...s.pluginsRemoved, id}.toList()..sort()), pluginsOff: s.pluginsOff.where((x) => x != id).toList()));
    _usage = null;
  }

  /// Brings back the built-in plugins you removed.
  Future<void> restoreBuiltInPlugins() => workspace.lcSaveSettings(workspace.lcSettings.copyWith(pluginsRemoved: const []));

  /// How much each plugin is used in this vault: pages using it and when one
  /// of them last changed (plugin id → (pages, last)). Cached briefly.
  Future<Map<String, (int, DateTime?)>> pluginUsage() async {
    final cached = _usage;
    if (cached != null && DateTime.now().difference(cached.$1) < const Duration(seconds: 30)) return cached.$2;
    final local = _local;
    final out = <String, (int, DateTime?)>{};
    if (local == null) return out;
    for (final id in await local.docIds()) {
      final doc = _docs[id] ?? await local.readDoc(id);
      if (doc == null) continue;
      final used = <String>{
        for (final b in doc.blocks)
          switch (b.type) {
            LcBlockType.plugin => b.style,
            LcBlockType.cer => 'cer',
            LcBlockType.feynman => 'feynman',
            _ => '',
          },
      }..remove('');
      if (used.isEmpty) continue;
      final when = workspace.lcPage(id)?.updated ?? doc.updated;
      for (final p in used) {
        final (n, last) = out[p] ?? (0, null);
        out[p] = (n + 1, last == null || (when != null && when.isAfter(last)) ? when : last);
      }
    }
    _usage = (DateTime.now(), out);
    return out;
  }

  (DateTime, Map<String, (int, DateTime?)>)? _usage;

  /// Switches a plugin on or off for the whole app.
  Future<void> setPluginEnabled(String id, bool on) {
    final s = workspace.lcSettings;
    final off = {...s.pluginsOff};
    on ? off.remove(id) : off.add(id);
    return workspace.lcSaveSettings(s.copyWith(pluginsOff: off.toList()..sort()));
  }

  Future<void> saveSource(LcSource s) async {
    final before = workspace.lcSources.where((x) => x.id == s.id).firstOrNull?.file;
    await workspace.lcSave([workspace.lcSourceRecord(s)]);
    // A replaced or removed file goes once nothing else uses it.
    if (before != null && before.hash != s.file?.hash) await _collectFiles();
  }

  Future<void> deleteSource(LcSource s) async {
    await workspace.lcSave([workspace.lcSourceRecord(s, deleted: true)]);
    await _collectFiles();
  }

  String? studyTrack;
  DateTime? studyStart;
  Timer? _studyTimer;
  Duration get studyElapsed => studyStart == null ? Duration.zero : now.difference(studyStart!);

  void startStudy(String track) {
    if (studyTrack != null) unawaited(stopStudy());
    studyTrack = track;
    studyStart = now;
    _studyTimer = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
    _changed();
  }

  Future<int> stopStudy() async {
    final track = studyTrack;
    final minutes = studyElapsed.inMinutes;
    _studyTimer?.cancel();
    _studyTimer = null;
    studyTrack = null;
    studyStart = null;
    _changed();
    if (track != null && minutes > 0) {
      await workspace.lcLogStudy(track: track, minutes: minutes);
    }
    return minutes;
  }

  int minutesOn(String track, {int days = 7}) {
    final since = lcDayKey(now.subtract(Duration(days: days - 1)));
    return workspace.lcStudyDays.where((d) => d.day.compareTo(since) >= 0).fold(0, (a, d) => a + (d.minutes[track] ?? 0));
  }

  // -----------------------------------------------------------------------
  // Schedule and reminders (Entry items, alerted by the shared scheduler)
  // -----------------------------------------------------------------------

  Entry session({
    String? id,
    required String title,
    required DateTime start,
    required DateTime end,
    String? track,
    String? module,
    String type = 'lecture',
    String location = '',
    String link = '',
    RepeatRule repeat = const RepeatRule(),
    List<ReminderOffset> reminders = const [ReminderOffset(15, ReminderUnit.minutes)],
    String body = '',
  }) => Entry(
    id: id ?? lcNewId(),
    serviceId: lcServiceId,
    title: title.trim(),
    body: body,
    date: start,
    endDate: end,
    repeat: repeat,
    reminderOffsets: reminders,
    updatedAt: DateTime.now().toUtc(),
    extra: {'kind': 'session', 'type': type, 'track': ?track, 'module': ?module, if (location.isNotEmpty) 'location': location, if (link.isNotEmpty) 'link': link},
  );

  /// Keeps the daily "review your cards" reminder in line with settings.
  Future<void> syncReviewReminder() async {
    final s = workspace.lcSettings;
    final existing = workspace.lcReviewReminder;
    if (!LcFeatures.cards || !s.reviewReminder || workspace.lcCards.isEmpty) {
      if (existing != null) await workspace.delete(existing);
      return;
    }
    final today = DateTime(now.year, now.month, now.day, s.reviewHour, s.reviewMinute);
    if (existing != null && existing.date?.hour == s.reviewHour && existing.date?.minute == s.reviewMinute) {
      return;
    }
    await workspace.save(
      Entry(
        id: existing?.id ?? 'lc-review-reminder',
        serviceId: lcServiceId,
        title: 'LearnCraft · Review your cards',
        body: 'Your spaced-repetition queue is ready.',
        date: today,
        endDate: today.add(const Duration(minutes: 15)),
        repeat: const RepeatRule(frequency: RepeatFrequency.daily),
        reminderOffsets: const [ReminderOffset(0, ReminderUnit.minutes)],
        updatedAt: DateTime.now().toUtc(),
        extra: const {'kind': 'review-reminder'},
      ),
      base: existing,
    );
  }

  // -----------------------------------------------------------------------
  // Search and related pages (content on this PC)
  // -----------------------------------------------------------------------

  Future<List<String>> searchContent(String query) async {
    final terms = queryTerms(query);
    if (terms.isEmpty || _local == null) return const [];
    final index = await _local!.searchIndex();
    // Edits not written yet count too (written ones are already indexed).
    final merged = {
      ...index,
      for (final id in _saveTimers.keys)
        if (_docs[id] case final d?) id: normalize(d.plain),
    };
    return [
      for (final e in merged.entries)
        if (matchesTerms(e.value, terms)) e.key,
    ];
  }

  /// Pages whose text matches, with a short snippet around the first hit
  /// (best matches first: more of the words, then earlier).
  Future<List<(String, String)>> searchSnippets(String query, {int take = 12}) async {
    final terms = queryTerms(query);
    if (terms.isEmpty || _local == null) return const [];
    final index = await _local!.searchIndex();
    final merged = {
      ...index,
      for (final id in _saveTimers.keys)
        if (_docs[id] case final d?) id: normalize(d.plain),
    };
    final hits = <(String, String, int)>[];
    for (final e in merged.entries) {
      if (!matchesTerms(e.value, terms)) continue;
      final text = e.value;
      var at = -1;
      for (final term in terms) {
        final i = text.indexOf(term);
        if (i >= 0 && (at < 0 || i < at)) at = i;
      }
      final start = (at - 40).clamp(0, text.length);
      final end = (at + 90).clamp(0, text.length);
      final snippet = '${start > 0 ? '…' : ''}${text.substring(start, end).replaceAll(RegExp(r'\s+'), ' ').trim()}${end < text.length ? '…' : ''}';
      hits.add((e.key, snippet, at));
    }
    hits.sort((a, b) => a.$3.compareTo(b.$3));
    return [for (final h in hits.take(take)) (h.$1, h.$2)];
  }

  static const _stop = {
    'the', 'and', 'for', 'that', 'this', 'with', 'are', 'was', 'from', 'you', //
    'your', 'have', 'not', 'but', 'can', 'its', 'into', 'than', 'then', 'they',
    'there', 'what', 'when', 'which', 'will', 'would', 'about', 'also', 'each',
    'في', 'من', 'على', 'الى', 'عن', 'مع', 'هذا', 'هذه', 'ذلك', 'التي', 'الذي',
    'ان', 'او', 'كان', 'كانت', 'ما', 'لا', 'هو', 'هي', 'كل', 'بين', 'قد',
  };

  static Set<String> _words(String text) => {
    for (final w in normalize(text).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
      if (w.length > 3 && !_stop.contains(w)) w,
  };

  /// Word sets per page, reused until the page's indexed text changes.
  final Map<String, (String, String, Set<String>)> _wordSets = {};

  Set<String> _wordsOf(String id, String text, String title) {
    final cached = _wordSets[id];
    if (cached != null && identical(cached.$1, text) && cached.$2 == title) return cached.$3;
    final words = _words('$text $title');
    _wordSets[id] = (text, title, words);
    return words;
  }

  /// Pages that share words or tags with [page] and are not linked yet.
  Future<List<(LcPage, double)>> related(LcPage page, {int take = 5}) async {
    if (_local == null) return const [];
    final index = await _local!.searchIndex();
    final mine = _words('${_docs[page.id]?.plain ?? index[page.id] ?? ''} ${page.title}');
    if (mine.isEmpty) return const [];
    final linked = {...page.links, ...workspace.lcBacklinks(page).map((p) => p.key)};
    final scored = <(LcPage, double)>[];
    for (final other in workspace.lcPages) {
      if (other.id == page.id || linked.contains(other.key) || other.daily != null) continue;
      final words = _wordsOf(other.id, index[other.id] ?? '', other.title);
      if (words.isEmpty) continue;
      final shared = mine.intersection(words).length;
      final tags = page.tags.toSet().intersection(other.tags.toSet()).length;
      final score = shared / math.sqrt(mine.length * words.length) + tags * .15;
      if (score > .08) scored.add((other, score));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.take(take).toList();
  }

  void _requireAuthoring() {
    if (!authoring || (_local == null && ready)) {
      throw const LcException('This library is open read-only.');
    }
  }
}
