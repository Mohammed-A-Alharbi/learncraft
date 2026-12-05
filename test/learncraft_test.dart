import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/vault/vault_fs_io.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/core/recurrence.dart';
import 'package:learncraft/data/sync_record.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_fsrs.dart';
import 'package:learncraft/features/learncraft/lc_markup.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_package.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final temps = <Directory>[];
  tearDownAll(() async {
    for (final d in temps) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
  });

  /// A workspace on a real vault folder (the disk store is what ships).
  Future<WorkspaceController> workspace() async {
    final dir = await Directory.systemTemp.createTemp('learncraft_test_');
    temps.add(dir);
    final w = WorkspaceController(await SharedPreferences.getInstance(), IoVaultFs(dir.path));
    await w.refresh();
    return w;
  }

  Future<LcController> controller(WorkspaceController w, {DateTime? now}) async {
    final lc = LcController(w, authoring: true, now: now == null ? null : () => now);
    await lc.open();
    expect(lc.local, isNotNull, reason: lc.error);
    return lc;
  }

  group('FSRS', () {
    const fsrs = Fsrs();
    final t0 = DateTime(2026, 12, 1, 9);

    test('Good on a new card learns in steps, then graduates', () {
      var s = fsrs.rate(const LcCardState(), 3, t0);
      expect(s.phase, LcPhase.learning);
      expect(s.due!.difference(t0).inMinutes, lessThanOrEqualTo(10));
      s = fsrs.rate(s, 3, s.due!);
      expect(s.phase, LcPhase.review);
      expect(s.due!.difference(t0).inDays, greaterThanOrEqualTo(1));
    });

    test('Intervals grow with Good, and Again lapses', () {
      var s = fsrs.rate(const LcCardState(), 4, t0); // Easy graduates.
      expect(s.phase, LcPhase.review);
      final gaps = <int>[];
      var at = s.due!;
      for (var i = 0; i < 4; i++) {
        final prev = at;
        s = fsrs.rate(s, 3, at);
        at = s.due!;
        gaps.add(at.difference(prev).inDays);
      }
      for (var i = 1; i < gaps.length; i++) {
        expect(gaps[i], greaterThan(gaps[i - 1]), reason: '$gaps');
      }
      final before = s.stability;
      s = fsrs.rate(s, 1, at);
      expect(s.phase, LcPhase.relearning);
      expect(s.lapses, 1);
      expect(s.stability, lessThan(before));
    });

    test('Higher target recall means shorter intervals', () {
      final easy = const Fsrs(retention: .8).rate(const LcCardState(), 4, t0);
      final strict = const Fsrs(retention: .95).rate(const LcCardState(), 4, t0);
      expect(strict.due!.isBefore(easy.due!), isTrue);
    });
  });

  group('Markup', () {
    test('Links, tags, cloze and plain text', () {
      const text = 'See [[Gradient descent]] and #ml #[[deep learning]]: {{c1::loss}} drops, {{c2::slowly}}. `x` \$a^2\$';
      expect(lcLinksIn(text).toList(), ['Gradient descent']);
      expect(lcTagsIn(text).toSet(), {'ml', 'deep learning'});
      expect(lcClozeGroups(text), [1, 2]);
      final plain = lcPlain(text);
      expect(plain, contains('Gradient descent'));
      expect(plain, isNot(contains('[[')));
      expect(plain, contains('loss'));
    });

    test('Arabic links and tags', () {
      const text = 'راجع [[الانحدار التدريجي]] #تعلم_الآلة';
      expect(lcLinksIn(text).toList(), ['الانحدار التدريجي']);
      expect(lcTagsIn(text).toList(), ['تعلم_الآلة']);
    });

    test('Colours and code are not tags', () {
      expect(lcTagsIn('bg #05070f, #c00, #ff6b6b80 but #fff #333 #2024 #decade #ml').toSet(), {'fff', '333', '2024', 'decade', 'ml'});
      final html = LcBlock(id: 'h', type: LcBlockType.plugin, style: 'html', text: '<p id="info" style="color:#info">#info</p>', fields: const {'title': 'Moon #astro'});
      expect(lcMarkupTextsOf(html).expand(lcTagsIn).toList(), ['astro']);
      const code = LcBlock(id: 'c', type: LcBlockType.code, text: 'body { color: #fff } #main {}');
      expect(lcMarkupTextsOf(code), isEmpty);
      const prose = LcBlock(id: 't', text: 'a #note', fields: {'claim': '#why'});
      expect(lcMarkupTextsOf(prose).expand(lcTagsIn).toList(), ['note', 'why']);
    });

    test('Renaming rewrites links only', () {
      expect(lcRenameLinks('[[Old]] and Old and [[old]]', 'Old', 'New'), '[[New]] and Old and [[New]]');
    });

    test('Each plain {{cloze}} is its own card; numbered ones group', () {
      expect(lcClozeGroups('The {{mitochondria}} is the {{powerhouse}}'), [1, 2]);
      expect(lcClozeGroups('{{c1::A}} and {{c1::B}} then {{c2::C}}'), [1, 2]);
    });
  });

  test('Markdown round trip keeps every block type', () {
    final file = const LcFileRef(hash: 'abc', name: 'graph.png', size: 10, mime: 'image/png');
    final page = LcPage(id: 'p1', title: 'Backprop', lang: 'en', created: DateTime(2026), updated: DateTime(2026));
    final doc = LcPageDoc(
      page: 'p1',
      blocks: [
        LcBlock.create(type: LcBlockType.heading, text: 'Chain rule', style: '2'),
        LcBlock.create(text: 'Derivative of a composition'),
        LcBlock.create(text: 'nested point', indent: 1),
        LcBlock.create(type: LcBlockType.code, text: 'def f(x):\n    return x * 2', style: 'python'),
        LcBlock.create(type: LcBlockType.math, text: r'\frac{\partial L}{\partial w}'),
        LcBlock.create(type: LcBlockType.callout, text: 'Remember the sign', style: 'warning'),
        LcBlock.create(type: LcBlockType.quote, text: 'All models are wrong'),
        LcBlock.create(type: LcBlockType.image, file: file),
      ],
    );
    final md = lcPageMarkdown(page, doc, assetPath: (f) => 'assets/${f.name}');
    expect(md, contains('```python'));
    expect(md, contains(r'$$'));
    final back = lcBlocksFromMarkdown(md.substring(md.indexOf('\n---', 3) + 4), asset: (path) => path.endsWith('graph.png') ? file : null);
    List<(LcBlockType, String)> shape(List<LcBlock> b) => [for (final x in b) (x.type, x.text.trim())];
    final want = shape(doc.blocks);
    final got = shape(back);
    for (final w in want) {
      if (w.$1 == LcBlockType.image) {
        expect(back.any((b) => b.type == LcBlockType.image && b.file?.hash == 'abc'), isTrue);
      } else {
        expect(got, contains(w), reason: 'missing $w in $got');
      }
    }
    expect(back.firstWhere((b) => b.text == 'nested point').indent, 1);
    expect(back.firstWhere((b) => b.type == LcBlockType.code).style, 'python');
    expect(back.firstWhere((b) => b.type == LcBlockType.callout).style, 'warning');
  });

  test('Bad records never break the service', () async {
    final w = await workspace();
    await w.saveRecords([
      SyncRecord(service: lcServiceId, id: 'track:x', payload: {'kind': 'lctrack', 'data': 'garbage'}),
      SyncRecord(
        service: lcServiceId,
        id: 'page:y',
        payload: {
          'kind': 'lcpage',
          'data': {'title': 42, 'tags': 'oops'},
        },
      ),
      SyncRecord(
        service: lcServiceId,
        id: 'card:z',
        payload: {
          'kind': 'lccard',
          'data': {
            'state': 'nope',
            'log': [1, 2],
          },
        },
      ),
      SyncRecord(
        service: lcServiceId,
        id: 'settings',
        payload: {
          'kind': 'lcsettings',
          'data': {'newPerDay': 'many'},
        },
      ),
    ]);
    expect(() => w.lcTracks, returnsNormally);
    expect(() => w.lcPages, returnsNormally);
    expect(() => w.lcCards, returnsNormally);
    expect(w.lcSettings.newPerDay, 20);
    expect(() => w.lcQueue(DateTime.now()), returnsNormally);
    expect(() => lcSearchMeta(w, 'x'), returnsNormally);
  });

  test('Write a space, make cards, review, export and restore on a "new laptop"', () async {
    final now = DateTime(2026, 12, 5, 10);
    final w = await workspace();
    final lc = await controller(w, now: now);

    final track = await lc.createTrack(name: 'Machine Learning', provider: 'Coursera', type: LcTrackType.course);
    final module = await lc.createModule(track.id, 'Week 1 · Linear regression');
    final page = await lc.createPage(
      title: 'Gradient descent',
      track: track.id,
      module: module.id,
      blocks: [
        LcBlock.create(text: 'Gradient descent moves against the {{gradient}} of [[Loss function]]. #optimization'),
        LcBlock.create(text: 'Learning rate too big? :: It diverges.'),
        LcBlock.create(type: LcBlockType.math, text: r'\theta := \theta - \alpha \nabla J(\theta)'),
      ],
    );
    final png = await lc.addFile('curve.png', base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    final doc = await lc.doc(page.id);
    lc.updateDoc(
      doc.copyWith(
        blocks: [
          ...doc.blocks,
          LcBlock.create(type: LcBlockType.image, file: png),
        ],
      ),
      immediate: true,
    );
    await lc.flush(page.id);

    // Links and tags reach the synced metadata.
    final meta = w.lcPage(page.id)!;
    expect(meta.links, contains(lcTitleKey('Loss function')));
    expect(meta.tags, contains('optimization'));
    expect(meta.words, greaterThan(5));

    // A linked page can be created from the link, and shows the backlink.
    final target = await lc.pageForLink('Loss function', track: track.id);
    expect(w.lcBacklinks(target).map((p) => p.id), contains(page.id));

    // Renaming rewrites links on other pages.
    await lc.renamePage(target, 'Cost function');
    final relinked = await lc.doc(page.id);
    expect(relinked.blocks.first.text, contains('[[Cost function]]'));

    // Cards from blocks: one cloze, one basic.
    final blocks = (await lc.doc(page.id)).blocks;
    final cards = [for (final b in blocks.take(2)) ...lc.cardsFromBlock(w.lcPage(page.id)!, b)];
    expect(cards.length, 2);
    await lc.saveCards(cards);
    expect(lc.dueCount(), 2);
    for (final c in lc.queue()) {
      await lc.rate(c, 4);
    }
    expect(lc.dueCount(), 0, reason: 'Easy pushes both into the future');
    expect(w.lcStudyDays.first.reviews, 2);

    // Schedule a weekly lecture with an alert.
    final lecture = lc.session(
      title: 'ML lecture',
      type: 'lecture',
      track: track.id,
      start: DateTime(2026, 12, 7, 18),
      end: DateTime(2026, 12, 7, 19, 30),
      repeat: const RepeatRule(frequency: RepeatFrequency.weekly, weekdays: [DateTime.monday]),
      location: 'Room 4',
    );
    await w.save(lecture);
    expect(w.lcSessions.single.extra['track'], track.id);

    await lc.addQuestion('Why does feature scaling speed it up?', track: track.id, page: page.id);

    // Full backup.
    final files = await lcExport(lc);
    final zip = lcZip(files);
    final preview = LcImportPreview(lcUnzip(zip));
    expect(preview.ok, isTrue, reason: '${preview.problems}');
    expect(preview.isBackup, isTrue);
    expect(preview.assetCount, 1);

    // New laptop: fresh account, empty PC.
    SharedPreferences.setMockInitialValues({});
    final w2 = await workspace();
    final lc2 = await controller(w2, now: now);
    final result = await lcImport(lc2, preview, mode: LcImportMode.restoreReplace);
    expect(result.pages, 2);
    expect(w2.lcTracks.single.name, 'Machine Learning');
    expect(w2.lcModules.single.name, 'Week 1 · Linear regression');
    expect(w2.lcCards.length, 2);
    expect(w2.lcCards.every((c) => !c.isNew), isTrue, reason: 'review history survives');
    expect(w2.lcQuestions.single.text, contains('feature scaling'));
    expect(w2.lcSessions.single.title, 'ML lecture');
    final restored = await lc2.doc(page.id);
    expect(restored.blocks.any((b) => b.type == LcBlockType.math), isTrue);
    final image = restored.blocks.firstWhere((b) => b.type == LcBlockType.image);
    expect(await lc2.local!.hasFile(image.file!), isTrue);

    // Importing the same notebook again as new does not clash.
    final again = await lcImport(lc2, LcImportPreview(await lcExport(lc2, track: track.id)), mode: LcImportMode.asNew);
    expect(w2.lcTracks.length, 2);
    expect(again.pages, 2);

    await lc.local!.close();
    await lc2.local!.close();
  });

  test('A damaged backup leaves the pages on this PC untouched', () async {
    final w = await workspace();
    final lc = await controller(w);
    final track = await lc.createTrack(name: 'Physics', type: LcTrackType.course);
    final page = await lc.createPage(
      title: 'Momentum',
      track: track.id,
      blocks: [LcBlock.create(text: 'p = mv')],
    );
    await lc.flush(page.id);
    // A backup whose cards file is broken (read after the pages).
    final files = await lcExport(lc);
    files['cards.json'] = Uint8List.fromList(utf8.encode('[{"id": 5}]'));
    await expectLater(lcImport(lc, LcImportPreview(files), mode: LcImportMode.restoreReplace), throwsA(anything));
    final kept = await lc.local!.readDoc(page.id);
    expect(kept?.blocks.single.text, 'p = mv', reason: 'nothing is replaced until the whole backup has been read');
    await lc.local!.close();
  });

  test('AI package (Markdown + cards.json) imports as a space marked AI', () async {
    final w = await workspace();
    final lc = await controller(w);
    LcFilesBuilder b() => LcFilesBuilder();
    final files =
        (b()
              ..json('manifest.json', {'format': 'learncraft', 'kind': 'ai', 'version': 1})
              ..json('track.json', {
                'name': 'Docker in 2 weeks',
                'type': 'path',
                'lang': 'en',
                'modules': [
                  {'name': 'Basics'},
                  {'name': 'Compose'},
                ],
                'schedule': [
                  {'title': 'Study: images', 'type': 'study', 'start': '2026-12-08T19:00', 'minutes': 45},
                ],
              })
              ..text('pages/01-images.md', '---\ntitle: Images and layers\nmodule: Basics\ntags: [docker]\n---\n\nAn image is a stack of {{layers}}.\n\n```dockerfile\nFROM python:3.12\n```\n')
              ..text('pages/02-compose.md', '---\ntitle: Compose files\nmodule: Compose\n---\n\nSee [[Images and layers]].\n')
              ..json('cards.json', [
                {'front': 'What does `docker ps` list?', 'back': 'Running containers', 'page': 'Images and layers'},
              ])
              ..json('questions.json', ['When should I use a volume vs a bind mount?']))
            .files;
    final preview = LcImportPreview(files);
    expect(preview.ok, isTrue, reason: '${preview.problems}');
    expect(preview.pageCount, 2);
    final result = await lcImport(lc, preview);
    final track = w.lcTrack(result.firstTrack)!;
    expect(track.ai, isTrue);
    expect(w.lcModulesOf(track.id).map((m) => m.name), ['Basics', 'Compose']);
    final images = w.lcPageByTitle('Images and layers')!;
    expect(images.ai, isTrue);
    expect(w.lcModule(images.module)!.name, 'Basics');
    expect(w.lcBacklinks(images).single.title, 'Compose files');
    expect(w.lcCards.single.ai, isTrue);
    expect(w.lcQuestions.single.open, isTrue);
    // The schedule is paused: sessions in a package are not imported.
    expect(w.lcSessions, isEmpty);
    final doc = await lc.doc(images.id);
    expect(doc.blocks.any((b) => b.type == LcBlockType.code && b.style == 'dockerfile'), isTrue);
    await lc.local!.close();
  });
}

class LcFilesBuilder {
  final files = <String, Uint8List>{};
  void json(String path, Object value) => files[path] = utf8.encode(jsonEncode(value));
  void text(String path, String value) => files[path] = utf8.encode(value);
}
