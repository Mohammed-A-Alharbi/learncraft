import 'dart:typed_data';

import 'lc_io_stub.dart' if (dart.library.io) 'lc_io_native.dart' as impl;

/// An item waiting in the AI inbox folder.
class LcInboxItem {
  const LcInboxItem(this.path, this.name, this.modified, {required this.isZip});
  final String path, name;
  final DateTime modified;
  final bool isZip;
}

/// File-system helpers for packages, the AI inbox and backups (desktop).
abstract final class LcIo {
  static Future<Map<String, Uint8List>> readFolder(String path) => impl.readFolder(path);
  static Future<Uint8List> readBytes(String path) => impl.readBytes(path);
  static Future<void> writeFolder(String path, Map<String, Uint8List> files) => impl.writeFolder(path, files);
  static Future<void> writeBytes(String path, Uint8List bytes) => impl.writeBytes(path, bytes);
  static Future<List<LcInboxItem>> inbox(String path) => impl.inbox(path);

  /// Deletes an inbox item (after it was added to the library, or declined):
  /// no second copy stays behind.
  static Future<void> remove(LcInboxItem item) => impl.deleteTree(item.path);

  /// Deletes a file or a whole folder (missing is fine).
  static Future<void> deleteTree(String path) => impl.deleteTree(path);

  /// Moves a folder (replacing nothing: false when [to] exists).
  static Future<bool> moveFolder(String from, String to) => impl.moveFolder(from, to);
  static Future<List<String>> backups(String folder) => impl.backups(folder);
  static Future<void> delete(String path) => impl.delete(path);
  static String join(String a, String b) => impl.join(a, b);

  /// Opens a terminal in [dir] running Claude Code with [prompt]. False when
  /// Claude Code isn't installed (or off Windows).
  static Future<bool> launchClaude(String dir, String prompt) => impl.launchClaude(dir, prompt);

  /// Runs Claude Code in the background (no window) in [dir] with [prompt]
  /// and only the [tools] given, allowed without asking; it may also write in
  /// [addDirs]. Null when Claude Code isn't installed (or off Windows).
  static Future<LcClaudeRun?> runClaude(String dir, String prompt, {List<String> addDirs = const [], List<String> tools = const [], List<String> extra = const [], List<String>? only}) =>
      impl.runClaude(dir, prompt, addDirs: addDirs, tools: tools, extra: extra, only: only);
}

/// A background Claude Code run: its output (one JSON event per line).
class LcClaudeRun {
  LcClaudeRun({required this.lines, required this.exitCode, required this.stop, required this.errors});
  final Stream<String> lines;
  final Future<int> exitCode;
  final void Function() stop;

  /// The last lines it wrote to stderr.
  final List<String> errors;
}
