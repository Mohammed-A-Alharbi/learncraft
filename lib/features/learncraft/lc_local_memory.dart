import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/search_text.dart';
import 'lc_local.dart';
import 'lc_models.dart';

/// [LcLocal] kept in memory: for tests and previews. Same contract as the
/// PC store, without a disk.
class LcMemoryLocal implements LcLocal {
  final _docs = <String, Map<String, dynamic>>{};
  final _files = <String, (LcFileRef, Uint8List)>{};
  final _notes = <String, Map<String, dynamic>>{};
  final _recalls = <String, Map<String, dynamic>>{};

  @override
  bool get available => true;
  @override
  String get root => 'memory';
  @override
  String get inboxPath => 'memory/inbox';
  @override
  String get exportsPath => 'memory/exports';

  @override
  Future<LcPageDoc?> readDoc(String page) async {
    final raw = _docs[page];
    return raw == null ? null : LcPageDoc.fromJson(raw);
  }

  @override
  Future<void> writeDoc(LcPageDoc doc) async => _docs[doc.page] = doc.toJson();
  @override
  Future<void> deleteDoc(String page) async {
    _docs.remove(page);
    _recalls.remove(page);
  }

  @override
  Future<List<String>> docIds() async => _docs.keys.toList();
  @override
  Future<Map<String, String>> searchIndex() async => {for (final e in _docs.entries) e.key: normalize(LcPageDoc.fromJson(e.value).plain)};

  @override
  Future<LcFileRef> addFile(String name, Uint8List bytes, {String? mime}) async {
    final ref = LcFileRef(hash: sha256.convert(bytes).toString(), name: name, size: bytes.length, mime: mime ?? lcMimeFor(name));
    _files[ref.hash] = (ref, bytes);
    sessionFiles.add(ref.hash);
    return ref;
  }

  @override
  final Set<String> sessionFiles = {};

  @override
  Future<LcFileRef> addFilePath(String path) => throw UnsupportedError('No disk in memory store');
  @override
  String? pathOf(LcFileRef file) => null;
  @override
  Future<bool> hasFile(LcFileRef file) async => _files.containsKey(file.hash);
  @override
  Future<Uint8List?> readFile(LcFileRef file) async => _files[file.hash]?.$2;
  @override
  Future<void> removeFile(LcFileRef file) async => _files.remove(file.hash);
  @override
  Future<List<String>> fileHashes() async => _files.keys.toList();

  @override
  Future<List<LcAnnotation>> annotations(String source) async => [
    for (final a in (_notes[source]?['items'] as List? ?? const []))
      if (a is Map) LcAnnotation.fromJson(Map<String, dynamic>.from(a)),
  ];
  @override
  Future<void> writeAnnotations(String source, List<LcAnnotation> list) async => _notes[source] = {
    'items': [for (final a in list) a.toJson()],
  };

  @override
  Future<List<Map<String, dynamic>>> recalls(String page) async => [
    for (final a in (_recalls[page]?['items'] as List? ?? const []))
      if (a is Map) Map<String, dynamic>.from(a),
  ];
  @override
  Future<void> addRecall(String page, Map<String, dynamic> attempt) async => _recalls[page] = {
    'items': [...await recalls(page), attempt],
  };

  @override
  Future<Map<String, dynamic>> dumpStores() async => {
    'docs': {..._docs},
    'annotations': {..._notes},
    'recalls': {..._recalls},
  };

  @override
  Future<void> restoreStores(Map<String, dynamic> stores, {bool replace = false}) async {
    for (final (name, map) in [('docs', _docs), ('annotations', _notes), ('recalls', _recalls)]) {
      final data = stores[name];
      if (data is! Map) continue;
      if (replace) map.clear();
      for (final e in data.entries) {
        if (e.value is Map) map['${e.key}'] = Map<String, dynamic>.from(e.value as Map);
      }
    }
  }

  @override
  Future<void> close() async {}
}
