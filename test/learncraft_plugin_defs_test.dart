import 'package:flutter/rendering.dart';
import 'package:flutter/gestures.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/ui/icons/lc_icons.dart';
import 'package:learncraft/vault/vault_fs_io.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_ai_mate.dart';
import 'package:learncraft/features/learncraft/lc_companion_jobs.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_editor.dart';
import 'package:learncraft/features/learncraft/lc_io.dart';
import 'package:learncraft/features/learncraft/lc_keys.dart';
import 'package:learncraft/features/learncraft/lc_markup.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_package.dart';
import 'package:learncraft/features/learncraft/lc_plugins.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:learncraft/features/learncraft/lc_text.dart';
import 'package:learncraft/features/learncraft/lc_track_view.dart';

/// Plugins as JSON definitions: checking, rendering as forms, switching on
/// and off, adding to spaces, and travelling in packages.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late WorkspaceController w;
  late LcController lc;
  final temps = <Directory>[];

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('learncraft_plugdefs_');
    temps.add(dir);
    w = WorkspaceController(await SharedPreferences.getInstance(), IoVaultFs(dir.path));
    await w.refresh();
    lc = LcController(w, authoring: true);
    await lc.open();
  });
  tearDownAll(() async {
    lc.dispose();
    for (final d in temps) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Definitions', () {
    test('the template is a valid plugin', () {
      final (def, problems) = LcPluginDefinition.parse(lcPluginTemplate);
      expect(problems, isEmpty);
      expect(def!.id, 'vocab');
      expect(def.blocks.single.fields.map((f) => f.type), [LcFieldType.text, LcFieldType.longtext, LcFieldType.longtext, LcFieldType.choice, LcFieldType.toggle]);
      // Round trip.
      final again = LcPluginDefinition.fromJson(jsonDecode(def.prettyJson) as Map<String, dynamic>);
      expect(again.toJson(), def.toJson());
    });

    test('mistakes are explained, not crashed on', () {
      expect(LcPluginDefinition.parse('{nope').$2.single, startsWith('Not valid JSON'));
      expect(LcPluginDefinition.parse('[1]').$2.single, contains('JSON object'));
      final (_, problems) = LcPluginDefinition.parse(
        jsonEncode({
          'id': 'Bad Id',
          'name': '',
          'blocks': [
            {
              'id': 'a',
              'label': 'A',
              'fields': [
                {'key': 'x', 'label': 'X', 'type': 'choice'},
                {'key': 'x', 'label': ''},
              ],
            },
          ],
        }),
      );
      expect(problems.join('\n'), allOf(contains('"id"'), contains('"name"'), contains('needs "options"'), contains('used twice'), contains('needs a "label"')));
      expect(LcPluginDefinition.parse(lcPluginTemplate, taken: {'vocab'}).$2.single, contains('already uses'));
    });

    test('every built-in plugin describes itself', () {
      for (final p in lcPluginRegistry) {
        final d = p.definition;
        expect(d.id, p.id);
        expect(d.builtin, isTrue);
        if (p.adds == null) expect(d.blocks, isNotEmpty, reason: p.id);
        expect(LcPluginDefinition.categories, contains(p.category), reason: p.id);
      }
    });

    test('a form block reads well in search and the PDF', () {
      final def = LcPluginDefinition.parse(lcPluginTemplate).$1!;
      final plugin = LcFormPlugin(def);
      final block = plugin.commands(const LcText(false)).single.create();
      expect(block.type, LcBlockType.plugin);
      expect(block.style, 'vocab');
      expect(block.fields['_b'], 'word');
      final filled = block.copyWith(fields: {...block.fields, 'word': 'ephemeral', 'meaning': 'short-lived'});
      expect(plugin.plain(filled), 'ephemeral: short-lived');
    });
  });

  group('On, off and spaces', () {
    test('your plugin syncs, can be switched off everywhere, and spaces only use enabled ones', () async {
      final def = LcPluginDefinition.parse(lcPluginTemplate).$1!;
      await lc.savePluginDef(def);
      expect(lcAllPlugins(w).map((p) => p.id), contains('vocab'));
      expect(lcPluginById('vocab', w), isA<LcFormPlugin>());
      expect(lcPluginById('vocab'), isNull, reason: 'without the workspace only built-ins are known');

      final space = await lc.createTrack(name: 'English');
      await lc.saveTrack(w.lcTrack(space.id)!.copyWith(plugins: ['vocab', 'spell']));
      expect(lcPluginsFor(w, w.lcTrack(space.id)).map((p) => p.id), ['spell', 'vocab']);

      await lc.setPluginEnabled('vocab', false);
      expect(lcPluginEnabled(w, 'vocab'), isFalse);
      expect(lcPluginsFor(w, w.lcTrack(space.id)).map((p) => p.id), ['spell']);
      expect(lcEnabledPlugins(w).map((p) => p.id), isNot(contains('vocab')));
      await lc.setPluginEnabled('vocab', true);
      expect(lcPluginsFor(w, w.lcTrack(space.id)).map((p) => p.id), ['spell', 'vocab']);

      await lc.deletePluginDef(def);
      expect(lcPluginById('vocab', w), isNull);
      expect(w.lcTrack(space.id)!.plugins, ['spell'], reason: 'deleting a plugin takes it out of spaces');
    });

    test('a package brings the plugin definitions its pages need', () async {
      final def = LcPluginDefinition.parse(lcPluginTemplate.replaceAll('"vocab"', '"words"')).$1!;
      Uint8List j(Object v) => Uint8List.fromList(utf8.encode(jsonEncode(v)));
      final files = <String, Uint8List>{
        'manifest.json': j({'format': 'learncraft', 'kind': 'ai', 'version': 1}),
        'track.json': j({
          'name': 'French',
          'plugins': ['words'],
        }),
        'plugins.json': j([def.toJson()]),
        'pages/01.md': Uint8List.fromList(utf8.encode('---\ntitle: Bonjour\n---\n\n```lc-plugin:words\n{"fields": {"_b": "word", "word": "bonjour", "meaning": "hello"}}\n```\n')),
      };
      final result = await lcImport(lc, LcImportPreview(files));
      expect(lcPluginById('words', w), isNotNull);
      final track = w.lcTrack(result.firstTrack)!;
      expect(track.plugins, ['words']);
      final doc = await lc.doc(w.lcPageByTitle('Bonjour')!.id);
      expect(lcPluginPlain(doc.blocks.single, w), 'bonjour: hello');

      // Exporting the space takes the definition along.
      final out = await lcExport(lc, track: track.id);
      final defs = jsonDecode(utf8.decode(out['plugins.json']!)) as List;
      expect(defs.single['id'], 'words');
    });
  });

  testWidgets('a form block edits normally and shows read-only when the vault is read-only', (tester) async {
    final def = LcPluginDefinition.parse(lcPluginTemplate).$1!;
    final plugin = LcFormPlugin(def);
    var block = plugin.commands(const LcText(false)).single.create();
    final page = LcPage(id: 'p', title: 'P');
    Widget host(bool readOnly) => MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, set) =>
              plugin.block(context, LcPluginBlockContext(block: block, page: page, controller: lc, readOnly: readOnly, onChanged: (b) => set(() => block = b), onExit: () {}, onDelete: () {}))!,
        ),
      ),
    );
    await tester.pumpWidget(host(false));
    await tester.enterText(find.byType(TextField).first, 'ephemeral');
    await tester.tap(find.text('B2'));
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(block.fields['word'], 'ephemeral');
    expect(block.fields['level'], 'B2');
    expect(block.fields['known'], 'true');

    await tester.pumpWidget(host(true));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('ephemeral'), findsOneWidget);
    expect(find.byIcon(LcIcons.success), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('[[ in the thinking box lists pages; Enter picks, then Enter saves', (tester) async {
    await tester.runAsync(() async {
      final space = await lc.createTrack(name: 'Links');
      await lc.createPage(track: space.id, title: 'Photosynthesis');
    });
    final c = TextEditingController();
    final focus = FocusNode();
    var saved = 0;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: w,
        child: MaterialApp(
          home: Scaffold(
            body: LcLinkingField(controller: c, focusNode: focus, autofocus: true, onChanged: () {}, onSubmit: () => saved++),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'See [[photo');
    await tester.pump();
    expect(find.text('Photosynthesis'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(c.text, 'See [[Photosynthesis]]');
    expect(saved, 0, reason: 'Enter picked the page, it did not save');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(saved, 1);
    expect(tester.takeException(), isNull);
  });

  test('deleting a space removes all of it; shared tags stay', () async {
    await w.addTag('Exams'); // an app tag, made outside LearnCraft
    final keep = await lc.createTrack(name: 'Keep');
    final kept = await lc.createPage(track: keep.id, title: 'Kept page');
    lc.updateDoc((await lc.doc(kept.id)).copyWith(blocks: [LcBlock.create(text: 'Shared #biology')]), immediate: true);
    final gone = await lc.createTrack(name: 'Gone');
    final page = await lc.createPage(track: gone.id, title: 'Gone page');
    final file = await lc.addFile('pic.png', Uint8List.fromList(List.filled(64, 7)));
    lc.updateDoc(
      (await lc.doc(page.id)).copyWith(
        blocks: [
          LcBlock.create(text: 'Only here #mitosis and #biology and #exams'),
          LcBlock(id: 'img', type: LcBlockType.image, file: file),
        ],
      ),
      immediate: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await lc.addQuestion('Why?', track: gone.id, page: page.id);
    await w.lcLogStudy(track: gone.id, minutes: 20);
    expect(w.tags.map((t) => t.toLowerCase()), containsAll(['mitosis', 'biology', 'exams']));
    expect(w.tags.where((t) => t.toLowerCase() == 'exams').length, 1, reason: 'one spelling per tag');
    expect(await lc.local!.fileHashes(), contains(file.hash));

    await lc.deleteTrack(w.lcTrack(gone.id)!);

    expect(w.lcTrack(gone.id), isNull);
    expect(w.lcPage(page.id), isNull);
    expect(w.lcQuestions.where((q) => q.track == gone.id), isEmpty);
    expect(await lc.local!.readDoc(page.id), isNull);
    expect(await lc.local!.fileHashes(), isNot(contains(file.hash)), reason: 'its files are gone from the PC');
    expect(w.lcStudyDays.any((d) => d.minutes.containsKey(gone.id)), isFalse);
    final tags = w.tags.map((t) => t.toLowerCase());
    expect(tags, isNot(contains('mitosis')), reason: 'only the deleted space used it');
    expect(tags, containsAll(['biology', 'exams']), reason: 'still used elsewhere in the app');
    // Deleting really erases: no item of it is left, nor its files in the vault.
    await w.flush();
    expect(w.records.where((r) => r.id.contains(page.id) || r.id.contains(gone.id)), isEmpty);
    final left = await w.vault.listFilesDeep('');
    expect(left.where((f) => f.contains(page.id) || f.contains(gone.id)), isEmpty, reason: left.join(', '));
  });

  testWidgets('mouse: click places the cursor, drag selects without clicking in first', (tester) async {
    final key = GlobalKey<LcEditorState>();
    var doc = LcPageDoc(
      page: 'sel',
      blocks: [
        LcBlock(id: 'a', type: LcBlockType.text, text: 'First block'),
        LcBlock(id: 'b', type: LcBlockType.text, text: 'Select these words please'),
      ],
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: w,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => LcEditor(
                key: key,
                page: LcPage(id: 'sel', title: 'S'),
                doc: doc,
                controller: lc,
                onChanged: (d) => set(() => doc = d),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing, reason: 'nothing is being edited yet');
    final text = find.textContaining('Select these', findRichText: true);
    final box = tester.getRect(text);
    final gesture = await tester.startGesture(box.centerLeft + const Offset(2, 0), kind: PointerDeviceKind.mouse);
    await tester.pump();
    for (var i = 1; i <= 8; i++) {
      await gesture.moveTo(box.centerLeft + Offset(2 + (box.width - 6) * i / 8, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    final c = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(c.text, 'Select these words please');
    expect(c.selection.isCollapsed, isFalse, reason: 'the drag selected text');
    expect(c.selection.start, lessThan(2));
    expect(c.selection.end, greaterThan(15));
    // A click on another block puts the cursor where you click, not the end.
    final first = tester.getRect(find.textContaining('First', findRichText: true));
    await tester.tapAt(first.centerLeft + const Offset(3, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final c2 = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(c2.text, 'First block');
    expect(c2.selection.baseOffset, lessThan(3));
  });

  test('a place in formatted text maps to its place in the source', () {
    expect(lcSourceOffset('**Bold** text', 'Bold text', 0), 0);
    expect(lcSourceOffset('**Bold** text', 'Bold text', 4), 6, reason: 'inside the closing marks');
    expect(lcSourceOffset('**Bold** text', 'Bold text', 6), 10);
    expect(lcSourceOffset('See [google](https://g.com) now', 'See google now', 11), 28);
    expect(lcSourceOffset('Go to [[Page one]] ok', 'Go to Page one ok', 15), 19);
    expect(lcSourceOffset(r'Area $x$ grows', 'Area \u{FFFC} grows', 7), 9, reason: 'an equation is one placeholder');
  });

  testWidgets('mouse: a click on formatted text puts the cursor on the letter you clicked', (tester) async {
    final key = GlobalKey<LcEditorState>();
    var doc = LcPageDoc(
      page: 'fmt2',
      blocks: [LcBlock(id: 'b', type: LcBlockType.text, text: '**Select** these words')],
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: w,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => LcEditor(
                key: key,
                page: LcPage(id: 'fmt2', title: 'F'),
                doc: doc,
                controller: lc,
                onChanged: (d) => set(() => doc = d),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final para = tester.renderObject<RenderParagraph>(find.textContaining('these', findRichText: true));
    // The "t" of "these": shown at 7, in the source at 11.
    Offset at(int i) => para.localToGlobal(para.getOffsetForCaret(TextPosition(offset: i), Rect.zero) + Offset(1, para.size.height / 2));
    final start = at(7);
    final gesture = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await tester.pump();
    for (var x = 10.0; x <= 150; x += 10) {
      await gesture.moveTo(start + Offset(x, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    final c = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(c.selection.baseOffset, 11, reason: 'starts on the letter under the mouse');
    expect(c.selection.extentOffset, greaterThan(11));
  });

  testWidgets('selected text: Ctrl+B-style formatting toggles; a pasted address makes a link', (tester) async {
    final key = GlobalKey<LcEditorState>();
    var doc = LcPageDoc(
      page: 'fmt',
      blocks: [LcBlock(id: 'b', type: LcBlockType.text, text: 'Go to google now')],
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: w,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => LcEditor(
                key: key,
                page: LcPage(id: 'fmt', title: 'F'),
                doc: doc,
                controller: lc,
                onChanged: (d) => set(() => doc = d),
              ),
            ),
          ),
        ),
      ),
    );
    key.currentState!.editBlock('b');
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    c.selection = const TextSelection(baseOffset: 6, extentOffset: 13); // "google "
    key.currentState!.format('**');
    await tester.pumpAndSettle();
    expect(doc.blocks.single.text, 'Go to **google** now', reason: 'the trailing space stays outside');
    key.currentState!.format('**');
    await tester.pumpAndSettle();
    expect(doc.blocks.single.text, 'Go to google now', reason: 'pressing it again removes it');

    c.selection = const TextSelection(baseOffset: 6, extentOffset: 12);
    key.currentState!.link('www.google.com');
    await tester.pumpAndSettle();
    expect(doc.blocks.single.text, 'Go to [google](https://www.google.com) now');

    // Ctrl+V over selected text with an address on the clipboard.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': 'https://example.com/x'};
      return null;
    });
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 2); // "Go"
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(doc.blocks.single.text, startsWith('[Go](https://example.com/x) to'));
    expect(tester.takeException(), isNull);
  });

  test('web addresses, and shortcuts saved, shown and checked for clashes', () async {
    expect(lcWebAddress('www.google.com'), 'https://www.google.com');
    expect(lcWebAddress(' https://a.b/c?d=1 '), 'https://a.b/c?d=1');
    expect(lcWebAddress('google'), isNull);
    expect(lcWebAddress('two words.com'), isNull);

    final prefs = w.preferences;
    LcKeys.load(prefs);
    expect(LcKeys.current.label('bold'), 'Ctrl+B');
    expect(LcKeys.current.label('keys'), 'Ctrl+Space');
    expect(LcKeys.current.clash('bold', const SingleActivator(LogicalKeyboardKey.keyH, control: true)), 'Highlight');
    await LcKeys.set(prefs, 'bold', const SingleActivator(LogicalKeyboardKey.keyB, control: true, shift: true));
    LcKeys.load(prefs); // as after a restart
    expect(LcKeys.current.label('bold'), 'Ctrl+Shift+B');
    expect(LcKeys.current.isCustom('bold'), isTrue);
    await LcKeys.resetAll(prefs);
    expect(LcKeys.current.label('bold'), 'Ctrl+B');
    // Keys with a fixed meaning, and plain typing keys, can't be taken.
    expect(LcKeys.current.clash('apphome', const SingleActivator(LogicalKeyboardKey.keyC, control: true)), 'Copy');
    expect(LcKeys.current.clash('apphome', const SingleActivator(LogicalKeyboardKey.keyQ)), isNotNull);
    expect(LcKeys.current.clash('apphome', const SingleActivator(LogicalKeyboardKey.backslash, control: true)), isNull, reason: 'its own keys');
    expect(LcKeys.current.clash('apphome', const SingleActivator(LogicalKeyboardKey.backslash, control: true, shift: true)), 'Show or hide the toolbar');
    expect(LcKeys.current.clash('apphome', const SingleActivator(LogicalKeyboardKey.f2)), isNull);
    // Shift+7 arriving as "&" is still the 7 key.
    expect(lcBaseKey(const KeyDownEvent(physicalKey: PhysicalKeyboardKey.digit7, logicalKey: LogicalKeyboardKey.ampersand, timeStamp: Duration.zero)), LogicalKeyboardKey.digit7);
    // Every default is unique.
    final seen = <String>{};
    for (final k in lcKeyDefs) {
      expect(seen.add(LcKeys.describe(k.activator)), isTrue, reason: '${k.label} clashes');
    }
  });

  test('any plugin can be deleted; usage shows; spaces never take plugins with them', () async {
    // A plugin made while working in a space…
    final space = await lc.createTrack(name: 'Spanish');
    final def = LcPluginDefinition.parse(lcPluginTemplate.replaceAll('"vocab"', '"verbs"')).$1!;
    await lc.savePluginDef(def);
    await lc.saveTrack(w.lcTrack(space.id)!.copyWith(plugins: ['verbs', 'plot']));
    final page = await lc.createPage(track: space.id, title: 'Ser');
    lc.updateDoc(
      (await lc.doc(page.id)).copyWith(
        blocks: [
          LcBlock.create(type: LcBlockType.plugin, style: 'verbs', fields: {'_b': 'word', 'word': 'ser'}),
        ],
      ),
      immediate: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final usage = await lc.pluginUsage();
    expect(usage['verbs']?.$1, 1);
    expect(usage['verbs']?.$2, isNotNull);
    expect(usage['html'], isNull, reason: 'never used');

    // …outlives the space.
    await lc.deleteTrack(w.lcTrack(space.id)!);
    expect(lcPluginById('verbs', w), isNotNull);

    // Built-in plugins can be deleted too, and restored.
    final other = await lc.createTrack(name: 'Maths');
    await lc.saveTrack(w.lcTrack(other.id)!.copyWith(plugins: ['plot']));
    await lc.deletePlugin('plot');
    expect(lcAllPlugins(w).map((p) => p.id), isNot(contains('plot')));
    expect(lcPluginById('plot', w), isNull);
    expect(w.lcTrack(other.id)!.plugins, isEmpty, reason: 'it left every space');
    await lc.restoreBuiltInPlugins();
    expect(lcAllPlugins(w).map((p) => p.id), contains('plot'));
    await lc.deletePlugin('verbs');
    expect(lcPluginById('verbs', w), isNull);
  });

  test('the AI inbox keeps no copies: added or declined items are deleted', () async {
    final inbox = lc.local!.inboxPath;
    await LcIo.writeFolder(LcIo.join(inbox, 'course-a'), {'track.json': Uint8List.fromList(utf8.encode('{"name":"A"}'))});
    await LcIo.writeFolder(LcIo.join(inbox, 'imported'), {'old/track.json': Uint8List.fromList(utf8.encode('{}'))});
    final items = await LcIo.inbox(inbox);
    expect(items.map((i) => i.name), ['course-a']);
    expect(Directory(LcIo.join(inbox, 'imported')).existsSync(), isFalse, reason: 'old copies are cleaned up');
    await LcIo.remove(items.single);
    expect(await LcIo.inbox(inbox), isEmpty);
    expect(Directory(LcIo.join(inbox, 'course-a')).existsSync(), isFalse);
  });

  testWidgets('/ lists everything, grouped and searchable, files included', (tester) async {
    final key = GlobalKey<LcEditorState>();
    var doc = LcPageDoc(
      page: 'sl',
      blocks: [LcBlock(id: 'b', type: LcBlockType.text, text: '')],
    );
    final picked = <String>[];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: w,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => LcEditor(
                key: key,
                page: LcPage(id: 'sl', title: 'S'),
                doc: doc,
                controller: lc,
                onChanged: (d) => set(() => doc = d),
                plugins: [lcPluginById('plot')!],
                onInsertFile: (kind, at) => picked.add('$kind@$at'),
              ),
            ),
          ),
        ),
      ),
    );
    key.currentState!.editBlock('b');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '/');
    await tester.pumpAndSettle();
    expect(find.text('TEXT'), findsOneWidget);
    expect(find.text('FILES'), findsOneWidget);
    expect(find.textContaining('PLUGIN'), findsOneWidget, reason: 'plugins come last');
    await tester.enterText(find.byType(TextField), '/pdf prev');
    await tester.pumpAndSettle();
    expect(find.text('PDF · preview in the page'), findsOneWidget);
    expect(find.text('Heading 1'), findsNothing);
    await tester.tap(find.text('PDF · preview in the page'));
    await tester.pumpAndSettle();
    expect(picked, ['pdf-preview@b']);

    // Files land where the / was typed, replacing the empty line.
    final ref = LcFileRef(hash: 'h', name: 'a.pdf', mime: 'application/pdf', size: 1);
    key.currentState!.placeAt('b', [LcBlock.create(type: LcBlockType.file, file: ref)]);
    await tester.pumpAndSettle();
    expect(doc.blocks.single.type, LcBlockType.file);
    expect(tester.takeException(), isNull);
  });

  test('AI mate: off in every space until added; its page edits keep untouched blocks', () async {
    expect(lcPluginById('aimate', w), isNotNull);
    expect(w.lcTracks.any((t) => t.plugins.contains('aimate')), isFalse);
    expect(lcMateRules(), contains('| Write | You get |'));
    expect(lcMateRules(), contains('lc-plugin:'));

    final page = LcPage(id: 'pm', title: 'Vectors');
    final img = LcFileRef(hash: 'abc', name: 'v.png', mime: 'image/png', size: 3);
    final before = LcPageDoc(
      page: 'pm',
      blocks: [
        LcBlock(id: 'h', type: LcBlockType.heading, style: '1', text: 'Dot product'),
        LcBlock(id: 'i', type: LcBlockType.image, file: img, fields: {'w': '0.5'}),
        LcBlock(id: 'p', type: LcBlockType.text, text: 'It mesures alignment.'),
        LcBlock(id: 'c', type: LcBlockType.code, style: 'python', text: 'a@b'),
      ],
    );
    String asset(LcFileRef f) => 'C:/lc/files/${f.storedName}';
    final md = lcPageMarkdown(page, before, assetPath: asset);
    final edited = md.replaceFirst('mesures', 'measures').replaceFirst('```python\na@b\n```', '```python\na @ b  # dot\n```\n\nIt is zero for perpendicular vectors.');
    final after = lcMateMerge(page, before, edited, asset: asset);
    expect(after.blocks.map((b) => b.text), ['Dot product', '', 'It measures alignment.', 'a @ b  # dot', 'It is zero for perpendicular vectors.']);
    expect(after.blocks[0].id, 'h', reason: 'unchanged: same block');
    expect(after.blocks[1].id, 'i');
    expect(after.blocks[1].fields['w'], '0.5', reason: 'the image keeps its size');
    expect(after.blocks[2].id, isNot('p'));
  });

  test('AI mate: each page keeps its conversation; a space lists its chats', () async {
    final space = await lc.createTrack(name: 'Mate space');
    final page = await lc.createPage(track: space.id, title: 'Chatted');
    final chat = lcMateChat(page.id);
    final job = LcCompanionJob('q', '')
      ..result = '## Answer\n\n- one\n- two'
      ..state = LcJobState.done;
    chat.messages
      ..add(LcMateMessage.me('What is it?', const []))
      ..add(LcMateMessage.mate(job)..edit = 'changed');
    chat.session = 'sess-1';
    await chat.save(lc);

    // As after a restart.
    final again = LcMateChat(page.id);
    await again.load(lc);
    expect(again.messages.length, 2);
    expect(again.messages.first.text, 'What is it?');
    expect(again.messages.last.job!.result, contains('## Answer'));
    expect(again.messages.last.edit, 'changed');
    expect(again.session, 'sess-1');

    final list = await lcMateChatsOf(lc, space.id);
    expect(list.single.$1.id, page.id);

    // Deleting a chat removes its file.
    final file = File('${lc.mateFolder(page.id)}/chat.json');
    expect(file.existsSync(), isTrue);
    await chat.clear(lc); // the cached chat, as the app uses
    expect(file.existsSync(), isFalse);
    expect(await lcMateChatsOf(lc, space.id), isEmpty);
    chat.messages.add(LcMateMessage.me('again', const []));
    await chat.save(lc);

    // Deleting the space deletes its conversations.
    final folder = lc.mateFolder(page.id)!;
    await lc.deleteTrack(w.lcTrack(space.id)!);
    expect(Directory(folder).existsSync(), isFalse);
  });

  test('AI mate sees only what you allow (default: this page)', () async {
    final a = LcMateAccess.read(lc);
    expect((a.page, a.space, a.canEdit), (true, false, false));
    final space = await lc.createTrack(name: 'Scoped');
    final page = await lc.createPage(track: space.id, title: 'Here');
    final other = await lc.createPage(track: space.id, title: 'Elsewhere');
    lc.updateDoc((await lc.doc(other.id)).copyWith(blocks: [LcBlock.create(text: 'other secret')]), immediate: true);
    final work = '${lc.mateFolder(page.id)}/work';
    List<String> files() => Directory(work).listSync(recursive: true).whereType<File>().map((f) => f.path.replaceAll(r'\', '/').split('/work/').last).toList()..sort();

    await lcMateWorkspace(lc: lc, work: work, page: page, doc: await lc.doc(page.id), access: a, files: const []);
    expect(files(), ['RULES.md', 'page.md']);

    await lcMateWorkspace(lc: lc, work: work, page: page, doc: await lc.doc(page.id), access: const LcMateAccess(page: false), files: const []);
    expect(files(), ['RULES.md'], reason: 'nothing of yours when nothing is allowed');

    await lcMateWorkspace(lc: lc, work: work, page: page, doc: await lc.doc(page.id), access: const LcMateAccess(space: true), files: const []);
    expect(files(), containsAll(['page.md', 'space/INDEX.md']));
    expect(files().where((x) => x.startsWith('space/') && x.endsWith('.md')).length, 3);
    expect(const LcMateAccess(page: false, edit: true).canEdit, isFalse, reason: 'editing needs the page');
  });

  testWidgets('AI mate tab: box at the bottom, chat scrolls, long text and wide tables fit', (tester) async {
    final page = LcPage(id: 'lay', title: 'Layout');
    final chat = lcMateChat('lay');
    final long = List.generate(40, (i) => 'Line $i with a fairly long sentence that has to wrap nicely inside the side panel.').join('\n\n');
    final table = '| ${List.generate(12, (i) => 'Column $i').join(' | ')} |\n|${List.filled(12, '---').join('|')}|\n| ${List.filled(12, 'value').join(' | ')} |';
    chat.messages.addAll([
      LcMateMessage.me('A very long question ' * 30, const ['C:/x/picture.png']),
      LcMateMessage.mate(
        LcCompanionJob('', '')
          ..result = '$long\n\n$table\n\n```python\n${'x = 1  # ' * 40}\n```'
          ..state = LcJobState.done,
      ),
    ]);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: w,
        child: ChangeNotifierProvider.value(
          value: lc,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  height: 640,
                  child: LcMatePanel(
                    page: page,
                    doc: LcPageDoc(page: 'lay'),
                    onEdit: (_) {},
                    onInsert: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'nothing overflows');
    final box = tester.getRect(find.byType(TextField));
    final panel = tester.getRect(find.byType(LcMatePanel));
    expect(panel.bottom - box.bottom, lessThan(12), reason: 'the box sits at the bottom');
    expect(find.byType(ListView), findsWidgets);
    chat.messages.clear();
  });
}
