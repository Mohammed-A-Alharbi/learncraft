import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'lc_io.dart';

Future<Map<String, Uint8List>> readFolder(String path) async {
  final root = Directory(path);
  final out = <String, Uint8List>{};
  await for (final e in root.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final rel = p.relative(e.path, from: root.path).replaceAll(r'\', '/');
    out[rel] = await e.readAsBytes();
  }
  return out;
}

Future<Uint8List> readBytes(String path) => File(path).readAsBytes();

/// Writes and deletes only ever touch absolute paths: a vault without a
/// folder on this device (browser storage, tests) has no root, and a
/// relative path would land in whatever the working directory is.
void _absolute(String path) {
  if (!p.isAbsolute(path)) {
    throw FileSystemException('This needs a vault in a folder on this device.', path);
  }
}

Future<void> writeFolder(String path, Map<String, Uint8List> files) async {
  _absolute(path);
  for (final e in files.entries) {
    final f = File(p.join(path, e.key));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(e.value, flush: true);
  }
}

Future<void> writeBytes(String path, Uint8List bytes) async {
  _absolute(path);
  final f = File(path);
  await f.parent.create(recursive: true);
  final temp = File('$path.part');
  await temp.writeAsBytes(bytes, flush: true);
  if (await f.exists()) await f.delete();
  await temp.rename(path);
}

Future<List<LcInboxItem>> inbox(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) return const [];
  final out = <LcInboxItem>[];
  await for (final e in dir.list(followLinks: false)) {
    final name = p.basename(e.path);
    if (name == 'imported' || name == 'rejected') {
      // Older versions kept copies here; the library holds what was added.
      try {
        await e.delete(recursive: true);
      } catch (_) {}
      continue;
    }
    if (name.startsWith('.')) continue;
    if (e is Directory) {
      final hasContent = await File(p.join(e.path, 'manifest.json')).exists() || await File(p.join(e.path, 'track.json')).exists() || await Directory(p.join(e.path, 'pages')).exists();
      if (!hasContent) continue;
      out.add(LcInboxItem(e.path, name, (await e.stat()).modified, isZip: false));
    } else if (e is File && name.toLowerCase().endsWith('.zip')) {
      out.add(LcInboxItem(e.path, name, (await e.stat()).modified, isZip: true));
    }
  }
  out.sort((a, b) => b.modified.compareTo(a.modified));
  return out;
}

Future<bool> moveFolder(String from, String to) async {
  _absolute(to);
  final src = Directory(from);
  if (!await src.exists() || await FileSystemEntity.type(to) != FileSystemEntityType.notFound) return false;
  await Directory(p.dirname(to)).create(recursive: true);
  try {
    await src.rename(to);
  } on FileSystemException {
    // Another drive: copy, then remove the original.
    await for (final e in src.list(recursive: true, followLinks: false)) {
      final target = p.join(to, p.relative(e.path, from: from));
      if (e is Directory) {
        await Directory(target).create(recursive: true);
      } else if (e is File) {
        await Directory(p.dirname(target)).create(recursive: true);
        await e.copy(target);
      }
    }
    await src.delete(recursive: true);
  }
  return true;
}

Future<void> deleteTree(String path) async {
  _absolute(path);
  switch (await FileSystemEntity.type(path, followLinks: false)) {
    case FileSystemEntityType.directory:
      await Directory(path).delete(recursive: true);
    case FileSystemEntityType.file || FileSystemEntityType.link:
      await File(path).delete();
    default:
      break;
  }
}

Future<List<String>> backups(String folder) async {
  final dir = Directory(folder);
  if (!await dir.exists()) return const [];
  final out = <String>[];
  await for (final e in dir.list()) {
    final name = p.basename(e.path);
    if (e is File && name.startsWith('LearnCraft-backup-') && name.endsWith('.zip')) {
      out.add(e.path);
    }
  }
  return out..sort();
}

Future<void> delete(String path) async {
  final f = File(path);
  if (await f.exists()) await f.delete();
}

String join(String a, String b) => p.join(a, b);

/// Claude Code's executable, looked up on PATH without starting a shell
/// (a shell would flash a console window).
String? _claudeExe() {
  if (!Platform.isWindows) return null;
  final home = Platform.environment['USERPROFILE'] ?? '';
  final dirs = [...(Platform.environment['PATH'] ?? '').split(';'), p.join(home, '.local', 'bin'), p.join(Platform.environment['APPDATA'] ?? '', 'npm')].where((d) => d.trim().isNotEmpty);
  for (final d in dirs) {
    final exe = File(p.join(d.trim(), 'claude.exe'));
    if (exe.existsSync()) return exe.path;
  }
  for (final d in dirs) {
    final cmd = File(p.join(d.trim(), 'claude.cmd'));
    if (cmd.existsSync()) return cmd.path;
  }
  return null;
}

/// [only]: locked mode. Just these built-in tools exist, nothing outside
/// [dir] is readable (no permission is ever granted), no MCP servers or
/// user settings load; [tools] then holds the scoped allow rules.
Future<LcClaudeRun?> runClaude(String dir, String prompt, {List<String> addDirs = const [], List<String> tools = const [], List<String> extra = const [], List<String>? only}) async {
  final exe = _claudeExe();
  if (exe == null) return null;
  await Directory(dir).create(recursive: true);
  final args = [
    '-p',
    prompt,
    '--output-format',
    'stream-json',
    '--verbose',
    '--permission-mode',
    only == null ? 'acceptEdits' : 'default',
    if (only != null) ...['--tools', only.join(','), '--strict-mcp-config', '--setting-sources', 'project'],
    if (tools.isNotEmpty) ...['--allowedTools', ...tools],
    for (final a in addDirs) ...['--add-dir', a],
    ...extra,
  ];
  // Detached with pipes: no console window, output still readable.
  final process = await Process.start(exe, args, workingDirectory: dir, runInShell: exe.toLowerCase().endsWith('.cmd'), mode: ProcessStartMode.detachedWithStdio);
  unawaited(process.stdin.close());
  final errors = <String>[];
  process.stderr.transform(const SystemEncoding().decoder).transform(const LineSplitter()).listen((l) {
    errors.add(l);
    if (errors.length > 30) errors.removeAt(0);
  });
  final done = Completer<int>();
  final lines = process.stdout.transform(utf8.decoder).transform(const LineSplitter()).asBroadcastStream();
  lines.listen(
    (_) {},
    onDone: () async {
      // Detached processes give no exit code: the end of output is the end.
      if (!done.isCompleted) done.complete(0);
    },
  );
  return LcClaudeRun(
    lines: lines,
    exitCode: done.future,
    stop: () {
      process.kill();
      if (!done.isCompleted) done.complete(-1);
    },
    errors: errors,
  );
}

Future<bool> launchClaude(String dir, String prompt) async {
  if (!Platform.isWindows) return false;
  try {
    final found = await Process.run('where', ['claude'], runInShell: true);
    if (found.exitCode != 0) return false;
    await Directory(dir).create(recursive: true);
    // One line, no quotes: it travels through `start` and cmd intact.
    final safe = prompt.replaceAll(RegExp(r'["\r\n%^&|<>]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    await Process.start('cmd', ['/c', 'start', 'LearnCraft AI Companion', '/d', dir, 'cmd', '/k', 'claude', safe], workingDirectory: dir, mode: ProcessStartMode.detached);
    return true;
  } catch (_) {
    return false;
  }
}
