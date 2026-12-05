import 'dart:typed_data';

import 'lc_io.dart';

Never _no() => throw UnsupportedError('Available on the PC app.');
Future<Map<String, Uint8List>> readFolder(String path) async => _no();
Future<Uint8List> readBytes(String path) async => _no();
Future<void> writeFolder(String path, Map<String, Uint8List> files) async => _no();
Future<void> writeBytes(String path, Uint8List bytes) async => _no();
Future<List<LcInboxItem>> inbox(String path) async => const [];
Future<void> deleteTree(String path) async {}

Future<bool> moveFolder(String from, String to) async => false;
Future<List<String>> backups(String folder) async => const [];
Future<void> delete(String path) async {}
String join(String a, String b) => '$a/$b';
Future<bool> launchClaude(String dir, String prompt) async => false;
Future<LcClaudeRun?> runClaude(String dir, String prompt, {List<String> addDirs = const [], List<String> tools = const [], List<String> extra = const [], List<String>? only}) async => null;
