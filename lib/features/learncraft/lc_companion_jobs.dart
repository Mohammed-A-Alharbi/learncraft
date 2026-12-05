import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../ui/design/design.dart';
import 'lc_io.dart';
import 'lc_text.dart';

/// The only tools a companion run has: reading, writing files and the web.
/// No commands, so nothing pops up and nothing runs on the PC.
const lcCompanionTools = ['Read', 'Write', 'Edit', 'MultiEdit', 'WebSearch', 'WebFetch', 'TodoWrite'];

/// What a run may do without asking (nothing else is ever granted): read
/// its guide, the requests, the space it adds into and its own output (not
/// AI mate's chats beside them), write only the package it is building
/// ([work], relative to that folder), and use the web.
List<String> lcCompanionRules(String work) => [
  'Read(./CLAUDE.md)',
  'Read(./requests/**)',
  'Read(./context/**)',
  'Read(./$work/**)',
  for (final tool in ['Write', 'Edit', 'MultiEdit']) '$tool(./$work/**)',
  'WebSearch',
  'WebFetch',
  'TodoWrite',
];

enum LcJobState { running, done, failed, stopped }

/// One AI Companion build running in the background.
class LcCompanionJob extends ChangeNotifier {
  LcCompanionJob(this.topic, this.output);
  final String topic;

  /// The package folder it is writing.
  final String output;
  final started = DateTime.now();
  LcJobState state = LcJobState.running;

  /// What it did, newest last ("Writing 02-vectors.md").
  final steps = <String>[];

  /// Its latest words (what it is thinking about), and the final message.
  String note = '', result = '';

  /// Claude Code's session, to continue the conversation (`--resume`).
  String? session;
  int files = 0;
  LcClaudeRun? _run;

  bool get running => state == LcJobState.running;

  void _step(String s) {
    steps.add(s);
    if (steps.length > 200) steps.removeAt(0);
    notifyListeners();
  }

  static String _short(String path) {
    final parts = path.replaceAll(r'\', '/').split('/');
    return parts.length >= 2 ? '${parts[parts.length - 2]}/${parts.last}' : parts.last;
  }

  /// Reads one line of Claude Code's stream-json output.
  void read(String line) {
    Map<String, dynamic> e;
    try {
      e = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (e['type']) {
      case 'system' when e['subtype'] == 'init':
        session = '${e['session_id'] ?? ''}'.isEmpty ? session : '${e['session_id']}';
        _step('Started');
      case 'assistant':
        final content = (e['message'] as Map?)?['content'] as List? ?? const [];
        for (final c in content.whereType<Map>()) {
          if (c['type'] == 'text') {
            final text = '${c['text']}'.trim();
            if (text.isNotEmpty) {
              note = text.length > 220 ? '${text.substring(0, 220)}…' : text;
              notifyListeners();
            }
          } else if (c['type'] == 'tool_use') {
            final input = (c['input'] as Map?) ?? const {};
            final path = '${input['file_path'] ?? ''}';
            switch (c['name']) {
              case 'Write':
                files++;
                _step('Writing ${_short(path)}');
              case 'Edit' || 'MultiEdit':
                _step('Fixing ${_short(path)}');
              case 'Read':
                _step('Reading ${_short(path)}');
              case 'WebSearch':
                _step('Searching the web: ${input['query'] ?? ''}');
              case 'WebFetch':
                _step('Reading ${input['url'] ?? 'a web page'}');
              case 'TodoWrite':
                break;
              default:
                _step('${c['name']}');
            }
          }
        }
      case 'result':
        final error = e['is_error'] == true || (e['subtype'] != null && e['subtype'] != 'success');
        result = '${e['result'] ?? ''}'.trim();
        state = error ? LcJobState.failed : LcJobState.done;
        notifyListeners();
    }
  }

  /// The process ended; without a result event, judge by what it wrote.
  void ended(List<String> errors) => _ended(errors);

  void changed() => notifyListeners();

  void attach(LcClaudeRun run) => _run = run;

  void _ended(List<String> errors) {
    if (state != LcJobState.running) return;
    state = files > 0 ? LcJobState.done : LcJobState.failed;
    if (state == LcJobState.failed && result.isEmpty) {
      result = errors.isEmpty ? 'Claude Code stopped without writing anything.' : errors.join('\n');
    }
    notifyListeners();
  }

  void stop() {
    _run?.stop();
    state = LcJobState.stopped;
    notifyListeners();
  }
}

/// Companion builds this session (memory only).
final lcCompanionJobs = ValueNotifier<List<LcCompanionJob>>(const []);

/// Starts Claude Code in the background on a prepared request. Null when
/// Claude Code isn't installed; [onFinished] runs when it ends.
Future<LcCompanionJob?> lcStartCompanionJob({
  required String topic,
  required String folder,
  required String prompt,
  required String output,
  required String work,
  required String inbox,
  VoidCallback? onFinished,
}) async {
  // Locked: these tools only, no MCP servers or user settings, and nothing
  // readable or writable outside its folder (web content it reads can't
  // make it touch the rest of the PC).
  final run = await LcIo.runClaude(folder, prompt, only: lcCompanionTools, tools: lcCompanionRules(work));
  if (run == null) return null;
  final name = output.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).last;
  final job = LcCompanionJob(topic, LcIo.join(inbox, name)).._run = run;
  lcCompanionJobs.value = [job, ...lcCompanionJobs.value.where((j) => j.running || DateTime.now().difference(j.started).inHours < 6)];
  run.lines.listen(job.read);
  unawaited(
    run.exitCode.then((_) async {
      // The finished package goes to the inbox (where it can be added); one
      // you stopped is thrown away, never offered half-written.
      try {
        if (job.state == LcJobState.stopped) {
          await LcIo.deleteTree(output);
        } else {
          await LcIo.moveFolder(output, job.output);
        }
      } catch (_) {}
      job._ended(run.errors);
      onFinished?.call();
    }),
  );
  return job;
}

/// The running and finished builds, with what each is doing.
class LcCompanionJobList extends StatelessWidget {
  const LcCompanionJobList({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<LcCompanionJob>>(
    valueListenable: lcCompanionJobs,
    builder: (context, jobs, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final j in jobs) _JobCard(key: ObjectKey(j), job: j)],
    ),
  );
}

class _JobCard extends StatefulWidget {
  const _JobCard({super.key, required this.job});
  final LcCompanionJob job;
  @override
  State<_JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<_JobCard> {
  bool _open = true;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // The elapsed time ticks while it runs.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.job.running) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    return ListenableBuilder(
      listenable: widget.job,
      builder: (context, _) {
        final j = widget.job;
        final secs = DateTime.now().difference(j.started).inSeconds;
        final elapsed = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
        final (icon, color, title) = switch (j.state) {
          LcJobState.running => (Icons.auto_awesome_rounded, p.gradients[2][1], t('Building "{t}"…', {'t': j.topic})),
          LcJobState.done => (LcIcons.success, p.success[1], t('"{t}" is ready below', {'t': j.topic})),
          LcJobState.failed => (LcIcons.error, p.error[1], t('"{t}" didn\'t finish', {'t': j.topic})),
          LcJobState.stopped => (Icons.stop_circle_outlined, p.mute, t('"{t}" stopped', {'t': j.topic})),
        };
        return Padding(
          padding: const EdgeInsets.only(top: K.s12),
          child: Soft(
            padding: const EdgeInsets.all(K.s14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(icon, color: color, size: 22),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                      ),
                    ),
                    Text(j.running ? t('{f} files · {e}', {'f': j.files, 'e': elapsed}) : t('{f} files', {'f': j.files}), style: TextStyle(color: p.mute, fontSize: 12.5)),
                    if (j.running)
                      TextButton(onPressed: j.stop, child: Text(t('Stop')))
                    else
                      IconButton(
                        tooltip: t('Dismiss'),
                        visualDensity: VisualDensity.compact,
                        icon: Icon(LcIcons.close, size: 18, color: p.mute),
                        onPressed: () => lcCompanionJobs.value = [...lcCompanionJobs.value]..remove(j),
                      ),
                    IconButton(
                      tooltip: _open ? t('Hide steps') : t('Show steps'),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(_open ? LcIcons.chevronUp : LcIcons.chevronDown, size: 20, color: p.mute),
                      onPressed: () => setState(() => _open = !_open),
                    ),
                  ],
                ),
                if (j.running) ...[
                  const SizedBox(height: K.s6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(minHeight: 4, color: color, backgroundColor: p.field),
                  ),
                ],
                if (j.note.isNotEmpty || (!j.running && j.result.isNotEmpty)) ...[
                  const SizedBox(height: K.s6),
                  Text(
                    j.running ? j.note : j.result,
                    maxLines: j.running ? 2 : 6,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: j.state == LcJobState.failed ? p.error[1] : p.mute, fontSize: 13),
                  ),
                ],
                if (_open && j.steps.isNotEmpty) ...[
                  const SizedBox(height: K.s6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 150),
                    decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(8)),
                    child: ListView.builder(
                      reverse: true,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 6),
                      itemCount: j.steps.length,
                      itemBuilder: (context, i) {
                        final s = j.steps[j.steps.length - 1 - i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            s,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: i == 0 && j.running ? p.ink : p.mute, fontSize: 12.5, fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas']),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
