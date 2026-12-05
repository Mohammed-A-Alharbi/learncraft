import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../core/search_text.dart';
import '../../vault/vault_fs.dart';
import 'lc_io.dart';
import 'lc_local.dart';
import 'lc_models.dart';

/// LearnCraft's content in the vault folder:
///
/// ```
/// content/<page>.json       page blocks and highlights (LcPageDoc)
/// annotations/<source>.json PDF highlights and notes
/// recalls/<page>.json       last 20 recall attempts
/// files/<sha256>.<ext>      images, PDFs, recordings: stored once by content
/// exports/                  "Export for AI" and other exports (desktop)
/// .learncraft/              app working folders: AI inbox, AI chats,
///                           HTML playgrounds (desktop)
/// ```
class LcVaultLocal implements LcLocal {
  LcVaultLocal(this.vault);
  final VaultFs vault;

  @override
  bool get available => true;

  /// The app's working folder inside the vault ('' on the web, where there
  /// is no folder to hand to other programs).
  @override
  String get root => vault.nativePath == null ? '' : p.join(vault.nativePath!, '.learncraft');
  @override
  String get inboxPath => root.isEmpty ? '' : p.join(root, 'inbox');
  @override
  String get exportsPath => vault.nativePath == null ? '' : p.join(vault.nativePath!, 'exports');

  static String docPath(String page) => 'content/${vaultSafeName(page)}.json';
  static String _notesPath(String source) => 'annotations/${vaultSafeName(source)}.json';
  static String _recallsPath(String page) => 'recalls/${vaultSafeName(page)}.json';
  static String _filePath(LcFileRef f) => 'files/${f.storedName}';

  Map<String, String>? _index;

  /// Another program changed vault files: forget what was read from them.
  void invalidate(Set<String> paths) {
    if (paths.contains('*')) {
      _index = null;
      return;
    }
    for (final path in paths) {
      if (path.startsWith('content/')) {
        _index = null;
        return;
      }
    }
  }

  @override
  Future<LcPageDoc?> readDoc(String page) async {
    final raw = await vault.readJson(docPath(page));
    if (raw == null) return null;
    try {
      return LcPageDoc.fromJson(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeDoc(LcPageDoc doc) async {
    await vault.writeJson(docPath(doc.page), doc.toJson());
    _index?[doc.page] = normalize(doc.plain);
  }

  @override
  Future<void> deleteDoc(String page) async {
    await vault.delete(docPath(page));
    await vault.delete(_recallsPath(page));
    _index?.remove(page);
  }

  @override
  Future<List<String>> docIds() async => [
    for (final e in await vault.list('content'))
      if (!e.isDir && e.name.endsWith('.json')) vaultUnsafeName(e.name.substring(0, e.name.length - 5)),
  ];

  Future<Map<String, String>>? _indexing;

  /// Every page's normalized text, read once, then kept current by
  /// [writeDoc] and [deleteDoc].
  @override
  Future<Map<String, String>> searchIndex() async {
    if (_index != null) return _index!;
    return _indexing ??= () async {
      final index = <String, String>{};
      for (final id in await docIds()) {
        final doc = await readDoc(id);
        if (doc != null) index[id] = normalize(doc.plain);
      }
      _indexing = null;
      return _index = index;
    }();
  }

  @override
  Future<LcFileRef> addFile(String name, Uint8List bytes, {String? mime}) async {
    final ref = LcFileRef(hash: sha256.convert(bytes).toString(), name: name, size: bytes.length, mime: mime ?? lcMimeFor(name));
    final path = _filePath(ref);
    final existing = await vault.readBytes(path);
    if (existing == null || existing.length != bytes.length) {
      await vault.writeBytes(path, bytes);
    }
    sessionFiles.add(ref.hash);
    return ref;
  }

  @override
  final Set<String> sessionFiles = {};

  @override
  Future<LcFileRef> addFilePath(String path) async {
    final bytes = await LcIo.readBytes(path);
    return addFile(p.basename(path), bytes);
  }

  @override
  String? pathOf(LcFileRef file) {
    final base = vault.nativePath;
    return base == null ? null : p.join(base, 'files', file.storedName);
  }

  @override
  Future<bool> hasFile(LcFileRef file) => vault.exists(_filePath(file));

  @override
  Future<Uint8List?> readFile(LcFileRef file) => vault.readBytes(_filePath(file));

  @override
  Future<void> removeFile(LcFileRef file) async {
    // Hash-only refs (cleanup) don't know the extension: match by hash.
    for (final e in await vault.list('files')) {
      if (!e.isDir && e.name.split('.').first == file.hash) await vault.delete('files/${e.name}');
    }
  }

  @override
  Future<List<String>> fileHashes() async => [
    for (final e in await vault.list('files'))
      if (!e.isDir && RegExp(r'^[0-9a-f]{64}').hasMatch(e.name)) e.name.substring(0, 64),
  ];

  @override
  Future<List<LcAnnotation>> annotations(String source) async {
    final list = (await vault.readJson(_notesPath(source)))?['items'];
    if (list is! List) return [];
    return [
      for (final a in list)
        if (a is Map) LcAnnotation.fromJson(Map<String, dynamic>.from(a)),
    ];
  }

  @override
  Future<void> writeAnnotations(String source, List<LcAnnotation> list) => vault.writeJson(_notesPath(source), {
    'items': [for (final a in list) a.toJson()],
  });

  @override
  Future<List<Map<String, dynamic>>> recalls(String page) async {
    final list = (await vault.readJson(_recallsPath(page)))?['items'];
    if (list is! List) return [];
    return [
      for (final a in list)
        if (a is Map) Map<String, dynamic>.from(a),
    ];
  }

  @override
  Future<void> addRecall(String page, Map<String, dynamic> attempt) async {
    final list = await recalls(page);
    await vault.writeJson(_recallsPath(page), {
      'items': [...list, attempt].reversed.take(20).toList().reversed.toList(),
    });
  }

  Future<Map<String, dynamic>> _dumpFolder(String folder) async => {
    for (final e in await vault.list(folder))
      if (!e.isDir && e.name.endsWith('.json')) vaultUnsafeName(e.name.substring(0, e.name.length - 5)): ?await vault.readJson('$folder/${e.name}'),
  };

  @override
  Future<Map<String, dynamic>> dumpStores() async => {'docs': await _dumpFolder('content'), 'annotations': await _dumpFolder('annotations'), 'recalls': await _dumpFolder('recalls')};

  @override
  Future<void> restoreStores(Map<String, dynamic> stores, {bool replace = false}) async {
    for (final (name, folder) in [('docs', 'content'), ('annotations', 'annotations'), ('recalls', 'recalls')]) {
      final data = stores[name];
      if (data is! Map) continue;
      // Page content is never wiped wholesale here (lcImport removes the
      // pages it replaces); other stores are replaced when asked.
      if (replace && name != 'docs') await vault.delete(folder);
      for (final e in data.entries) {
        if (e.value is! Map) continue;
        final value = Map<String, dynamic>.from(e.value as Map);
        final path = '$folder/${vaultSafeName('${e.key}')}.json';
        final old = await vault.readJson(path);
        if (!replace && old != null) {
          if (name != 'docs') continue; // merge keeps this vault's entries
          final oldAt = DateTime.tryParse('${old['updated'] ?? ''}');
          final newAt = DateTime.tryParse('${value['updated'] ?? ''}');
          if (oldAt != null && newAt != null && oldAt.isAfter(newAt)) continue;
        }
        await vault.writeJson(path, value);
      }
    }
    _index = null;
  }

  @override
  Future<void> close() async {}
}
