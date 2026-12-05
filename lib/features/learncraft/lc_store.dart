import '../../core/entry.dart';
import '../../core/search_text.dart';
import '../../core/workspace_controller.dart';
import '../../data/sync_record.dart';
import 'lc_features.dart';
import 'lc_models.dart';
import 'lc_plugin_def.dart';

/// LearnCraft's synced metadata, read from the shared records. Every record
/// is parsed on its own inside a try: one damaged row is skipped, never
/// breaking LearnCraft, Home or search. Lists are memoized and rebuilt only
/// when records change, and nothing here runs until something asks.
extension LcStoreX on WorkspaceController {
  List<T> _lcKind<T>(String kind, T Function(Map<String, dynamic>) read) {
    final out = <T>[];
    for (final r in recordsFor(lcServiceId)) {
      if (r.payload['kind'] != kind || r.payload['data'] is! Map) continue;
      try {
        out.add(read(Map<String, dynamic>.from(r.payload['data'] as Map)));
      } catch (_) {
        // Skip the damaged record.
      }
    }
    return out;
  }

  List<LcTrack> get lcTracks => memo(
    'lc.tracks',
    () => _lcKind('lctrack', LcTrack.fromJson)
      ..sort((a, b) {
        final o = a.order.compareTo(b.order);
        return o != 0 ? o : (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0));
      }),
  );

  /// Dividers and headings among the spaces in the sidebar.
  List<LcSideMark> get lcMarks => memo('lc.marks', () => _lcKind('lcmark', LcSideMark.fromJson)..sort((a, b) => a.order.compareTo(b.order)));

  /// Tags used on spaces, A to Z (first spelling wins).
  List<String> get lcSpaceTags => memo('lc.spaceTags', () {
    final byKey = <String, String>{};
    for (final t in lcTracks.expand((t) => t.tags)) {
      byKey.putIfAbsent(t.toLowerCase(), () => t);
    }
    return byKey.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  });

  LcTrack? lcTrack(String? id) => id == null ? null : lcTracks.where((t) => t.id == id).firstOrNull;

  List<LcModule> get lcModules => memo('lc.modules', () => _lcKind('lcmodule', LcModule.fromJson)..sort((a, b) => a.order.compareTo(b.order)));
  List<LcModule> lcModulesOf(String track) => lcModules.where((m) => m.track == track).toList();
  LcModule? lcModule(String? id) => id == null ? null : lcModules.where((m) => m.id == id).firstOrNull;

  List<LcPage> get lcPages => memo(
    'lc.pages',
    () => _lcKind('lcpage', LcPage.fromJson)
      ..sort((a, b) {
        final o = a.order.compareTo(b.order);
        return o != 0 ? o : (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0));
      }),
  );
  LcPage? lcPage(String? id) => id == null ? null : lcPages.where((p) => p.id == id).firstOrNull;

  /// Pages by normalized title (the first wins for duplicates).
  Map<String, LcPage> get lcPagesByKey => memo('lc.pageKeys', () {
    final map = <String, LcPage>{};
    for (final p in lcPages) {
      map.putIfAbsent(p.key, () => p);
    }
    return map;
  });
  LcPage? lcPageByTitle(String title) => lcPagesByKey[lcTitleKey(title)];

  List<LcPage> lcPagesOf(String? track, {String? module}) => lcPages.where((p) => p.track == track && p.daily == null && (module == null || p.module == module)).toList();

  /// Pages linking to [page] (backlinks).
  List<LcPage> lcBacklinks(LcPage page) => lcPages.where((p) => p.id != page.id && p.links.contains(page.key)).toList();

  List<LcCard> get lcCards => memo('lc.cards', () => _lcKind('lccard', LcCard.fromJson));
  LcCard? lcCard(String id) => lcCards.where((c) => c.id == id).firstOrNull;
  List<LcCard> lcCardsOf({String? track, String? page}) => lcCards.where((c) => (track == null || c.track == track) && (page == null || c.page == page)).toList();

  List<LcQuestion> get lcQuestions => memo('lc.questions', () => _lcKind('lcquestion', LcQuestion.fromJson)..sort((a, b) => (b.created ?? DateTime(0)).compareTo(a.created ?? DateTime(0))));
  List<LcSource> get lcSources => memo('lc.sources', () => _lcKind('lcsource', LcSource.fromJson)..sort((a, b) => (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0))));
  LcSource? lcSource(String? id) => id == null ? null : lcSources.where((s) => s.id == id).firstOrNull;

  List<LcStudyDay> get lcStudyDays => memo('lc.study', () => _lcKind('lcstudy', LcStudyDay.fromJson)..sort((a, b) => a.day.compareTo(b.day)));

  /// Plugins you made (JSON definitions), by name.
  List<LcPluginDefinition> get lcPluginDefs => memo(
    'lc.plugins',
    () => _lcKind('lcplugin', LcPluginDefinition.fromJson)
      ..removeWhere((d) => d.id.isEmpty)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
  );

  LcSettings get lcSettings => memo('lc.settings', () {
    final all = _lcKind('lcsettings', LcSettings.fromJson);
    return all.firstOrNull ?? const LcSettings();
  });

  // ---------------------------------------------------------------------
  // Schedule (lectures, exams, study sessions) and the review reminder are
  // Entry items, so the shared notification scheduler alerts for them.
  // ---------------------------------------------------------------------

  List<Entry> get lcSessions => forService(lcServiceId).where((e) => e.extra['kind'] == 'session').toList();
  Entry? get lcReviewReminder => forService(lcServiceId).where((e) => e.extra['kind'] == 'review-reminder').firstOrNull;

  // ---------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------

  SyncRecord lcRecord(String id, String kind, Map<String, dynamic> data, {bool deleted = false}) => SyncRecord(service: lcServiceId, id: id, payload: {'kind': kind, 'data': data}, deleted: deleted);

  SyncRecord lcPluginRecord(LcPluginDefinition def, {bool deleted = false}) => lcRecord('plg:${def.id}', 'lcplugin', def.toJson(), deleted: deleted);

  SyncRecord lcTrackRecord(LcTrack t, {bool deleted = false}) => lcRecord(LcTrack.recordId(t.id), 'lctrack', t.toJson(), deleted: deleted);
  SyncRecord lcMarkRecord(LcSideMark m, {bool deleted = false}) => lcRecord(LcSideMark.recordId(m.id), 'lcmark', m.toJson(), deleted: deleted);
  SyncRecord lcModuleRecord(LcModule m, {bool deleted = false}) => lcRecord(LcModule.recordId(m.id), 'lcmodule', m.toJson(), deleted: deleted);
  SyncRecord lcPageRecord(LcPage p, {bool deleted = false}) => lcRecord(LcPage.recordId(p.id), 'lcpage', p.toJson(), deleted: deleted);
  SyncRecord lcCardRecord(LcCard c, {bool deleted = false}) => lcRecord(LcCard.recordId(c.id), 'lccard', c.toJson(), deleted: deleted);
  SyncRecord lcQuestionRecord(LcQuestion q, {bool deleted = false}) => lcRecord(LcQuestion.recordId(q.id), 'lcquestion', q.toJson(), deleted: deleted);
  SyncRecord lcSourceRecord(LcSource s, {bool deleted = false}) => lcRecord(LcSource.recordId(s.id), 'lcsource', s.toJson(), deleted: deleted);

  Future<void> lcSave(List<SyncRecord> records) => records.isEmpty ? Future.value() : saveRecords(records);

  Future<void> lcSaveSettings(LcSettings s) => saveRecords([lcRecord(LcSettings.recordId, 'lcsettings', s.toJson())]);

  /// Adds [minutes] of study on [track] today (and/or one review).
  Future<void> lcLogStudy({String? track, int minutes = 0, int reviews = 0, DateTime? at}) {
    final day = lcDayKey(at ?? DateTime.now());
    final old = lcStudyDays.where((d) => d.day == day).firstOrNull ?? LcStudyDay(day: day);
    final mins = {...old.minutes};
    if (track != null && minutes > 0) {
      mins[track] = (mins[track] ?? 0) + minutes;
    }
    final next = LcStudyDay(day: day, minutes: mins, reviews: old.reviews + reviews);
    return saveRecords([lcRecord(LcStudyDay.recordId(day), 'lcstudy', next.toJson())]);
  }
}

/// Matches for the universal search over synced metadata (titles, tags,
/// tracks, cards, questions). Content search runs on the PC separately.
extension LcQueueX on WorkspaceController {
  /// New cards first reviewed today.
  int lcNewToday(DateTime now) {
    final today = lcDayKey(now);
    return lcCards.where((c) => c.log.isNotEmpty && lcDayKey(c.log.first.at) == today).length;
  }

  /// Today's queue: due cards (learning first, most overdue first), then
  /// new cards up to the daily limit.
  List<LcCard> lcQueue(DateTime now, {String? track}) {
    final resting = track != null
        ? const <String>{}
        : {
            for (final t in lcTracks)
              if (t.status == LcTrackStatus.archived) t.id,
          };
    final pool = lcCards.where((c) => !c.suspended && (track == null ? !resting.contains(c.track) : c.track == track)).toList();
    final due = pool.where((c) => c.dueBy(now)).toList()
      ..sort((a, b) {
        final la = a.state.phase == LcPhase.review ? 1 : 0;
        final lb = b.state.phase == LcPhase.review ? 1 : 0;
        if (la != lb) return la - lb;
        return (a.state.due ?? now).compareTo(b.state.due ?? now);
      });
    final left = lcSettings.newPerDay - lcNewToday(now);
    final fresh = pool.where((c) => c.isNew).toList()..sort((a, b) => (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0)));
    return [...due, if (left > 0) ...fresh.take(left)];
  }
}

class LcSearchHit {
  const LcSearchHit(this.kind, this.id, this.title, this.subtitle);
  final String kind, id, title, subtitle;
}

List<LcSearchHit> lcSearchMeta(WorkspaceController w, String query) {
  final terms = queryTerms(query);
  if (terms.isEmpty) return const [];
  bool hit(String s) => matchesTerms(normalize(s), terms);
  final out = <LcSearchHit>[];
  for (final t in w.lcTracks) {
    if (hit('${t.name} ${t.provider} ${t.about}')) {
      out.add(LcSearchHit('track', t.id, t.name, t.provider));
    }
  }
  for (final p in w.lcPages) {
    if (hit('${p.title} ${p.tags.join(' ')}')) {
      out.add(LcSearchHit('page', p.id, p.title, w.lcTrack(p.track)?.name ?? ''));
    }
  }
  for (final c in LcFeatures.cards ? w.lcCards : const <LcCard>[]) {
    if (hit('${c.front} ${c.back} ${c.tags.join(' ')}')) {
      out.add(LcSearchHit('card', c.id, c.front, c.back));
    }
  }
  for (final q in w.lcQuestions) {
    if (hit(q.text)) out.add(LcSearchHit('question', q.id, q.text, ''));
  }
  for (final s in w.lcSources) {
    if (hit('${s.title} ${s.url}')) {
      out.add(LcSearchHit('source', s.id, s.title, s.url));
    }
  }
  return out.take(30).toList();
}
