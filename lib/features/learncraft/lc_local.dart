import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../vault/vault_fs.dart';
import 'lc_local_vault.dart';
import 'lc_models.dart';

/// LearnCraft's content: page blocks, highlights, PDF notes, recall
/// attempts and files, kept in the vault folder ([LcVaultLocal]).
abstract class LcLocal {
  bool get available;

  /// Folder holding everything (database, files, inbox, exports).
  String get root;
  String get inboxPath;
  String get exportsPath;

  Future<LcPageDoc?> readDoc(String page);
  Future<void> writeDoc(LcPageDoc doc);
  Future<void> deleteDoc(String page);
  Future<List<String>> docIds();

  /// Normalized full text of every page (for search), cached.
  Future<Map<String, String>> searchIndex();

  /// Stores [bytes] by content hash; the same file is kept once.
  Future<LcFileRef> addFile(String name, Uint8List bytes, {String? mime});

  /// Files added since this store was opened: file cleanup never removes
  /// them (an import may still be writing the page that uses them).
  Set<String> get sessionFiles;
  Future<LcFileRef> addFilePath(String path);
  String? pathOf(LcFileRef file);
  Future<bool> hasFile(LcFileRef file);
  Future<Uint8List?> readFile(LcFileRef file);
  Future<void> removeFile(LcFileRef file);
  Future<List<String>> fileHashes();

  Future<List<LcAnnotation>> annotations(String source);
  Future<void> writeAnnotations(String source, List<LcAnnotation> list);

  Future<List<Map<String, dynamic>>> recalls(String page);
  Future<void> addRecall(String page, Map<String, dynamic> attempt);

  /// Everything as plain maps, for backups: docs, annotations, recalls.
  Future<Map<String, dynamic>> dumpStores();
  Future<void> restoreStores(Map<String, dynamic> stores, {bool replace});
  Future<void> close();

  static Future<LcLocal> open(VaultFs vault) async => debugOpen?.call() ?? LcVaultLocal(vault);

  /// Bumped when a backup was restored into the store, so an open
  /// LearnCraft drops what it had read before.
  static final restored = ValueNotifier<int>(0);

  /// Tests substitute an in-memory store (widget tests can't wait on disk).
  static LcLocal Function()? debugOpen;
}

String lcMimeFor(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'bmp' => 'image/bmp',
    'svg' => 'image/svg+xml',
    'pdf' => 'application/pdf',
    'txt' || 'md' => 'text/plain',
    'zip' => 'application/zip',
    'mp4' => 'video/mp4',
    'mp3' => 'audio/mpeg',
    'ppt' || 'pptx' => 'application/vnd.ms-powerpoint',
    'doc' || 'docx' => 'application/msword',
    'xls' || 'xlsx' => 'application/vnd.ms-excel',
    _ => 'application/octet-stream',
  };
}
