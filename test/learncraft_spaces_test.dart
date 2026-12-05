import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/vault/vault_fs_io.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_companion.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_package.dart';
import 'package:learncraft/features/learncraft/lc_plugins.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';

/// Spaces, plugins, headings and bullets, confidence, page moves, search and
/// the AI Companion (batch 2).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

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
    final dir = await Directory.systemTemp.createTemp('learncraft_spaces_');
    temps.add(dir);
    final w = WorkspaceController(await SharedPreferences.getInstance(), IoVaultFs(dir.path));
    await w.refresh();
    return w;
  }

  Future<(LcController, String)> controller(WorkspaceController w, {String? root}) async {
    final dir = w.vault.nativePath!;
    final lc = LcController(w, authoring: true);
    await lc.open();
    expect(lc.local, isNotNull, reason: lc.error);
    return (lc, dir);
  }

  group('Headings, bullets and plugin blocks', () {
    test('Markdown keeps H1–H3, paragraphs, nested bullets with code inside, and plugin blocks', () {
      final page = LcPage(id: 'p', title: 'T');
      final doc = LcPageDoc(
        page: 'p',
        blocks: [
          LcBlock.create(type: LcBlockType.heading, style: '1', text: 'Big'),
          LcBlock.create(type: LcBlockType.heading, style: '2', text: 'Mid'),
          LcBlock.create(type: LcBlockType.heading, style: '3', text: 'Small'),
          LcBlock.create(text: 'A plain paragraph.'),
          LcBlock.create(text: 'Top bullet', style: 'bullet'),
          LcBlock.create(text: 'Nested bullet', style: 'bullet', indent: 1),
          LcBlock.create(type: LcBlockType.code, style: 'python', text: 'print(1)', indent: 2),
          LcBlock.create(type: LcBlockType.plugin, style: 'plot', text: 'y = x^2', fields: {'xmin': '-3', 'xmax': '3'}),
        ],
      );
      final md = lcPageMarkdown(page, doc);
      expect(md, contains('# Big'));
      expect(md, contains('## Mid'));
      expect(md, contains('### Small'));
      expect(md, contains('```lc-plugin:plot'));

      final back = lcBlocksFromMarkdown(md.substring(md.indexOf('# Big')));
      String sig(LcBlock b) => '${b.type.name}/${b.style}/${b.indent}/${b.text}';
      final want = doc.blocks.map(sig).toList();
      expect(back.map(sig).toList(), want);
      expect(back.last.fields, {'xmin': '-3', 'xmax': '3'});
    });

    test('old pages (doc v1) open with their outline lines as bullets', () {
      final doc = LcPageDoc.fromJson({
        'page': 'p',
        'blocks': [
          {'id': 'a', 't': 'text', 'text': 'old line'},
          {'id': 'b', 't': 'heading', 'text': 'Title', 'style': '2'},
          {'id': 'c', 't': 'text', 'text': ''},
        ],
      });
      expect(doc.blocks[0].bullet, isTrue);
      expect(doc.blocks[1].type, LcBlockType.heading);
      expect(doc.blocks[2].bullet, isFalse, reason: 'empty lines stay paragraphs');
      // Saved as v2, they stay as they are.
      final again = LcPageDoc.fromJson(jsonDecode(jsonEncode(doc.toJson())) as Map<String, dynamic>);
      expect(again.blocks.map((b) => b.style), doc.blocks.map((b) => b.style));
    });
  });

  group('Spaces', () {
    test('plugins per space and page confidence survive sync records', () async {
      final w = await workspace();
      final (lc, _) = await controller(w);
      final space = await lc.createTrack(name: 'English');
      await lc.saveTrack(w.lcTrack(space.id)!.copyWith(plugins: ['spell', 'voice']));
      expect(lcPluginsFor(w, w.lcTrack(space.id)).map((p) => p.id), ['spell', 'voice']);
      expect(lcPluginsFor(w, null), isEmpty);

      final page = await lc.createPage(title: 'Week 1 words', track: space.id);
      await lc.savePageMeta(w.lcPage(page.id)!.copyWith(confidence: 1, manualTags: ['vocab', 'b2']));
      final again = LcPage.fromJson(jsonDecode(jsonEncode(w.lcPage(page.id)!.toJson())) as Map<String, dynamic>);
      expect(again.confidence, 1);
      expect(again.manualTags, ['vocab', 'b2']);
      final track = LcTrack.fromJson(jsonDecode(jsonEncode(w.lcTrack(space.id)!.toJson())) as Map<String, dynamic>);
      expect(track.plugins, ['spell', 'voice']);
      lc.dispose();
    });

    test('pages move into a module, between modules and back out, in order', () async {
      final w = await workspace();
      final (lc, _) = await controller(w);
      final space = await lc.createTrack(name: 'Physics');
      final m1 = await lc.createModule(space.id, 'Week 1');
      final m2 = await lc.createModule(space.id, 'Week 2');
      final a = await lc.createPage(title: 'A', track: space.id);
      final b = await lc.createPage(title: 'B', track: space.id);
      await lc.movePage(w.lcPage(a.id)!, track: space.id, module: m1.id);
      await lc.movePage(w.lcPage(b.id)!, track: space.id, module: m1.id);
      expect(w.lcPagesOf(space.id, module: m1.id).map((p) => p.title), ['A', 'B']);
      await lc.reorderPages([w.lcPage(b.id)!, w.lcPage(a.id)!]);
      expect(w.lcPagesOf(space.id, module: m1.id).map((p) => p.title), ['B', 'A']);
      await lc.movePage(w.lcPage(a.id)!, track: space.id, module: m2.id);
      expect(w.lcPagesOf(space.id, module: m2.id).map((p) => p.title), ['A']);
      await lc.movePage(w.lcPage(a.id)!, track: space.id, module: null);
      expect(w.lcPage(a.id)!.module, isNull);
      expect(w.lcPage(a.id)!.track, space.id);
      lc.dispose();
    });
  });

  group('Search and storage', () {
    test('content search finds unsaved edits, saved pages after reopening, and forgets deleted ones', () async {
      final w = await workspace();
      final (lc, root) = await controller(w);
      final page = await lc.createPage(title: 'Thermo');
      final doc = await lc.doc(page.id);
      lc.updateDoc(doc.copyWith(blocks: [LcBlock.create(text: 'Entropy always increases in an isolated system')]));
      expect(await lc.searchContent('entropy isolated'), [page.id], reason: 'pending edit counts');
      await lc.flush(page.id);
      lc.dispose();

      // A fresh controller builds the index from disk (in an isolate).
      final (lc2, _) = await controller(w, root: root);
      expect(await lc2.searchContent('ENTROPY'), [page.id]);
      expect(await lc2.searchContent('enthalpy'), isEmpty);
      await lc2.deletePage(w.lcPage(page.id)!);
      expect(await lc2.searchContent('entropy'), isEmpty);
      lc2.dispose();
    });

    test('the same file added twice is stored once', () async {
      final w = await workspace();
      final (lc, root) = await controller(w);
      final bytes = Uint8List.fromList(List.generate(4096, (i) => i % 251));
      final a = await lc.addFile('a.bin', bytes);
      final b = await lc.addFile('copy of a.bin', bytes);
      expect(a.hash, b.hash);
      final stored = Directory('$root${Platform.pathSeparator}files').listSync().whereType<File>().where((f) => !f.path.endsWith('.part'));
      expect(stored.length, 1);
      expect(lc.local!.sessionFiles, contains(a.hash), reason: 'cleanup leaves files added this session');
      lc.dispose();
    });
  });

  group('AI Companion', () {
    test('the guide tells Claude where to write and lists the real plugins', () {
      final guide = lcCompanionGuide(inbox: r'C:\lc\inbox');
      expect(guide, contains(r'C:\lc\inbox'));
      for (final plugin in lcPluginRegistry) {
        expect(guide, contains('`${plugin.id}`'));
      }
      expect(guide, contains('track.json'));
      expect(guide, contains('"sources"'));
      expect(guide, contains('Never invent URLs'));
      expect(guide, isNot(contains('{{')), reason: 'no unfilled placeholders');
    });

    test('a request writes CLAUDE.md and the request into the companion folder', () async {
      final w = await workspace();
      final (lc, root) = await controller(w);
      final space = await lc.createTrack(name: 'Calculus');
      await lc.createPage(title: 'Limits', track: space.id);
      final r = await lcPrepareCompanion(lc, LcCompanionRequest(topic: 'Derivatives', modules: 3, pages: 2, into: w.lcTrack(space.id), plugins: const ['plot'], sources: 'Stewart, ch. 2'));
      expect(r.prompt, contains('CLAUDE.md'));
      expect(File('${r.folder}${Platform.pathSeparator}CLAUDE.md').existsSync(), isTrue);
      final requests = Directory('${r.folder}${Platform.pathSeparator}requests').listSync().whereType<File>().toList();
      expect(requests, hasLength(1));
      final text = requests.single.readAsStringSync();
      expect(text, contains('Derivatives'));
      expect(text, contains('3, about 2 pages each'));
      expect(text, contains('"Calculus"'));
      expect(text, contains('Stewart, ch. 2'));
      expect(text, contains('plot'));
      expect(text, contains(lc.local!.inboxPath));
      // The space it adds into was exported for context.
      expect(Directory('${r.folder}${Platform.pathSeparator}context').existsSync(), isTrue);
      lc.dispose();
    });

    test('a package turns on the plugins it asks for and skips the paused schedule', () async {
      final w = await workspace();
      final (lc, _) = await controller(w);
      Uint8List j(Object v) => Uint8List.fromList(utf8.encode(jsonEncode(v)));
      final files = <String, Uint8List>{
        'manifest.json': j({'format': 'learncraft', 'kind': 'ai', 'version': 1}),
        'track.json': j({
          'name': 'Graphs',
          'plugins': ['plot', 'not-a-plugin'],
          'modules': [
            {
              'name': 'One',
              'pages': ['01.md'],
            },
          ],
          'sources': [
            {'title': 'Strang', 'kind': 'book'},
          ],
          'schedule': [
            {'title': 'Study', 'start': '2027-01-01T10:00'},
          ],
        }),
        '01.md': Uint8List.fromList(utf8.encode('---\ntitle: Parabolas\n---\n\n## Shape\n- opens up\n  - vertex at 0\n\n```lc-plugin:plot\n{"text": "y = x^2"}\n```\n')),
      };
      final preview = LcImportPreview({for (final e in files.entries) e.key == '01.md' ? 'pages/01.md' : e.key: e.value});
      expect(preview.ok, isTrue, reason: '${preview.problems}');
      final result = await lcImport(lc, preview);
      final track = w.lcTrack(result.firstTrack)!;
      expect(track.plugins, ['plot']);
      expect(w.lcSessions, isEmpty);
      expect(w.lcSources.where((s) => s.track == track.id).single.title, 'Strang');
      final page = w.lcPageByTitle('Parabolas')!;
      final doc = await lc.doc(page.id);
      expect(doc.blocks.map((b) => '${b.type.name}/${b.style}/${b.indent}'), ['heading/2/0', 'text/bullet/0', 'text/bullet/1', 'plugin/plot/0']);
      lc.dispose();
    });
  });
}
