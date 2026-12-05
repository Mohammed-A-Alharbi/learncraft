import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../../../ui/design/design.dart';
import '../../notes/voice.dart' show wavFromPcm, voiceDuration, formatDuration;
import '../lc_models.dart';
import '../lc_plugin.dart';
import '../lc_sheets.dart' show lcSay;
import '../lc_text.dart';

/// Voice recorder: one recording per block, kept on the PC with the page.
class LcVoicePlugin extends LcPlugin {
  const LcVoicePlugin();
  @override
  String get id => 'voice';
  @override
  String get name => 'Voice recorder';
  @override
  String get category => 'music';
  @override
  String get blurb => 'Record yourself: singing, pronunciation, speaking practice.';
  @override
  IconData get icon => LcIcons.microphone;
  @override
  int get tone => 2;

  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('Voice recording'),
      keywords: 'voice record audio sing speak pronunciation microphone',
      create: () => LcBlock.create(type: LcBlockType.plugin, style: id),
    ),
  ];

  @override
  Widget block(BuildContext context, LcPluginBlockContext ctx) => _VoiceBlock(key: ValueKey(ctx.block.id), ctx: ctx);

  @override
  String plain(LcBlock b) => [b.fields['label'] ?? '', b.fields['notes'] ?? ''].where((s) => s.trim().isNotEmpty).join('\n');
}

const _maxLength = Duration(minutes: 15);

class _VoiceBlock extends StatefulWidget {
  const _VoiceBlock({super.key, required this.ctx});
  final LcPluginBlockContext ctx;
  @override
  State<_VoiceBlock> createState() => _VoiceBlockState();
}

class _VoiceBlockState extends State<_VoiceBlock> {
  late final _label = TextEditingController(text: widget.ctx.block.fields['label'] ?? '');
  late final _notes = TextEditingController(text: widget.ctx.block.fields['notes'] ?? '');
  final _labelFocus = FocusNode();

  // Recording (created on first use, so a page full of blocks costs nothing).
  AudioRecorder? _recorder;
  final _pcm = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _stream;
  StreamSubscription<Amplitude>? _level;
  Timer? _tick;
  final _watch = Stopwatch();
  double _amplitude = 0;
  bool _recording = false, _saving = false;

  // Playback.
  AudioPlayer? _player;
  final _subs = <StreamSubscription<Object?>>[];
  bool _playing = false, _loading = false;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    if (widget.ctx.autofocus && !widget.ctx.readOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _labelFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _level?.cancel();
    _stream?.cancel();
    _recorder?.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    _label.dispose();
    _notes.dispose();
    _labelFocus.dispose();
    super.dispose();
  }

  void _saveFields() {
    final b = widget.ctx.block;
    widget.ctx.onChanged(b.copyWith(fields: {...b.fields, 'label': _label.text, 'notes': _notes.text}));
  }

  Future<void> _record() async {
    final t = LcText.read(context);
    await _stopPlayback();
    final rec = _recorder ??= AudioRecorder();
    try {
      if (!await rec.hasPermission()) {
        if (mounted) lcSay(context, t('Microphone access is needed to record.'), error: true);
        return;
      }
      _pcm.clear();
      final stream = await rec.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
      _stream = stream.listen(_pcm.add);
      _level = rec.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
        if (mounted) setState(() => _amplitude = ((a.current + 50) / 50).clamp(0.0, 1.0));
      });
      _watch
        ..reset()
        ..start();
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        setState(() {});
        if (_watch.elapsed >= _maxLength) _finish();
      });
      setState(() => _recording = true);
    } catch (_) {
      if (mounted) lcSay(context, t('Could not start recording on this device.'), error: true);
    }
  }

  Future<void> _finish() async {
    if (!_recording) return;
    _tick?.cancel();
    _watch.stop();
    await _level?.cancel();
    try {
      await _recorder?.stop();
    } catch (_) {}
    await _stream?.cancel();
    setState(() {
      _recording = false;
      _amplitude = 0;
    });
    if (_pcm.isEmpty) return;
    final wav = wavFromPcm(_pcm.takeBytes());
    setState(() => _saving = true);
    try {
      final name = '${_label.text.trim().isEmpty ? 'recording' : _label.text.trim().replaceAll(RegExp(r'[^\w\- ]+'), '')}-${DateTime.now().millisecondsSinceEpoch}.wav';
      final ref = await widget.ctx.controller.addFile(name, wav);
      final b = widget.ctx.block;
      widget.ctx.onChanged(b.copyWith(file: ref, fields: {...b.fields, 'label': _label.text, 'notes': _notes.text}));
      if (mounted) lcSay(context, LcText.read(context)('Recording saved'));
    } catch (_) {
      if (mounted) lcSay(context, LcText.read(context)('Could not save the recording.'), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = AudioPlayer();
    _subs
      ..add(
        player.onPositionChanged.listen((p) {
          if (mounted) setState(() => _position = p);
        }),
      )
      ..add(
        player.onPlayerComplete.listen((_) {
          if (mounted) {
            setState(() {
              _playing = false;
              _position = Duration.zero;
            });
          }
        }),
      );
    return _player = player;
  }

  Future<void> _stopPlayback() async {
    if (_player == null) return;
    await _player!.stop();
    if (mounted) {
      setState(() {
        _playing = false;
        _position = Duration.zero;
      });
    }
  }

  Future<void> _toggle() async {
    final file = widget.ctx.block.file;
    if (file == null) return;
    final player = _ensurePlayer();
    if (_playing) {
      await player.pause();
      setState(() => _playing = false);
      return;
    }
    if (_position > Duration.zero) {
      await player.resume();
      setState(() => _playing = true);
      return;
    }
    setState(() => _loading = true);
    try {
      final bytes = await widget.ctx.controller.local?.readFile(file);
      if (bytes == null) throw StateError('missing');
      await player.play(BytesSource(bytes, mimeType: 'audio/wav'));
      if (mounted) setState(() => _playing = true);
    } catch (_) {
      if (mounted) lcSay(context, LcText.read(context)('Could not play this recording.'), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _removeRecording() {
    _stopPlayback();
    final b = widget.ctx.block;
    widget.ctx.onChanged(LcBlock(id: b.id, type: b.type, text: b.text, indent: b.indent, style: b.style, caption: b.caption, collapsed: b.collapsed, fields: b.fields, ai: b.ai));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final b = widget.ctx.block;
    final file = b.file;
    final onPc = widget.ctx.controller.local != null;
    final g = p.gradients[2 % p.gradients.length];
    final total = file == null ? Duration.zero : voiceDuration(file.size);
    final progress = total.inMilliseconds == 0 ? 0.0 : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final label = (b.fields['label'] ?? '').trim();
    final notes = (b.fields['notes'] ?? '').trim();

    Widget controls;
    if (_recording) {
      controls = Row(
        children: [
          IconButton.filled(
            tooltip: t('Stop recording'),
            style: IconButton.styleFrom(backgroundColor: p.error[1]),
            icon: Icon(Icons.stop_rounded, color: Palette.on(p.error[1])),
            onPressed: _finish,
          ),
          const SizedBox(width: K.s12),
          Text(
            formatDuration(_watch.elapsed),
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(width: K.s12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: _amplitude, minHeight: 8, color: p.error[1], backgroundColor: p.surface),
            ),
          ),
        ],
      );
    } else if (_saving) {
      controls = Row(
        children: [
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: K.s12),
          Text(t('Saving…'), style: TextStyle(color: p.mute)),
        ],
      );
    } else if (file != null && onPc) {
      controls = Row(
        children: [
          IconButton.filled(
            tooltip: _playing ? t('Pause') : t('Play'),
            style: IconButton.styleFrom(backgroundColor: g[1]),
            icon: _loading
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.on(g[1])))
                : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Palette.on(g[1])),
            onPressed: _loading ? null : _toggle,
          ),
          const SizedBox(width: K.s12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: progress, minHeight: 6, color: g[1], backgroundColor: p.surface),
            ),
          ),
          const SizedBox(width: K.s12),
          Text(
            _position > Duration.zero ? '${formatDuration(_position)} / ${formatDuration(total)}' : formatDuration(total),
            style: TextStyle(color: p.mute, fontSize: 12.5, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (!widget.ctx.readOnly) ...[
            IconButton(
              tooltip: t('Record again'),
              icon: Icon(LcIcons.microphone, color: p.mute, size: 20),
              onPressed: _record,
            ),
            IconButton(
              tooltip: t('Delete recording'),
              icon: Icon(LcIcons.delete, color: p.mute, size: 20),
              onPressed: _removeRecording,
            ),
          ],
        ],
      );
    } else if (file != null) {
      controls = Row(
        children: [
          Icon(Icons.computer_rounded, color: p.mute, size: 18),
          const SizedBox(width: K.s6),
          Text(t('Recording on your PC · {d}', {'d': formatDuration(total)}), style: TextStyle(color: p.mute, fontSize: 13)),
        ],
      );
    } else if (!widget.ctx.readOnly && onPc) {
      controls = Row(
        children: [
          IconButton.filled(
            tooltip: t('Record'),
            style: IconButton.styleFrom(backgroundColor: p.error[1]),
            icon: Icon(LcIcons.microphone, color: Palette.on(p.error[1])),
            onPressed: _record,
          ),
          const SizedBox(width: K.s12),
          Text(t('Press to record'), style: TextStyle(color: p.mute, fontSize: 13)),
        ],
      );
    } else {
      controls = Text(t('No recording yet.'), style: TextStyle(color: p.mute, fontSize: 13));
    }

    InputDecoration deco(String hint) => InputDecoration(isDense: true, hintText: hint, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: K.s6),
      padding: const EdgeInsets.fromLTRB(K.s14, K.s12, K.s6, K.s12),
      decoration: BoxDecoration(color: g[0].withAlpha(p.isDark ? 30 : 45), borderRadius: BorderRadius.circular(K.rInput)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LcIcons.microphone, size: 18, color: g[1]),
              const SizedBox(width: K.s6),
              Expanded(
                child: widget.ctx.readOnly
                    ? Text(
                        label.isEmpty ? t('Voice recording') : label,
                        style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 14),
                      )
                    : TextField(
                        controller: _label,
                        focusNode: _labelFocus,
                        style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 14),
                        decoration: deco(t('Voice recording: what is it?')),
                        onChanged: (_) => _saveFields(),
                        onSubmitted: (_) => widget.ctx.onExit(),
                      ),
              ),
              if (!widget.ctx.readOnly)
                IconButton(
                  tooltip: t('Remove voice recording'),
                  iconSize: 18,
                  icon: Icon(LcIcons.close, color: p.mute),
                  onPressed: widget.ctx.onDelete,
                ),
            ],
          ),
          const SizedBox(height: K.s6),
          controls,
          if (!widget.ctx.readOnly)
            TextField(
              controller: _notes,
              maxLines: null,
              style: TextStyle(color: p.ink, fontSize: 14),
              decoration: deco(t('Notes: what to improve next time')),
              onChanged: (_) => _saveFields(),
            )
          else if (notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: K.s6),
              child: Text(notes, style: TextStyle(color: p.ink, fontSize: 14)),
            ),
        ],
      ),
    );
  }
}
