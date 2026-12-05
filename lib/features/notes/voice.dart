import 'dart:typed_data';

const _sampleRate = 16000;

/// 16-bit mono PCM → WAV file bytes (plays everywhere, no codec needed).
Uint8List wavFromPcm(Uint8List pcm, {int sampleRate = _sampleRate}) {
  final data = pcm.length;
  final header = ByteData(44);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + data, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little); // PCM chunk size
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  header.setUint16(32, 2, Endian.little); // block align
  header.setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  header.setUint32(40, data, Endian.little);
  return Uint8List(44 + data)
    ..setRange(0, 44, header.buffer.asUint8List())
    ..setRange(44, 44 + data, pcm);
}

/// Length of a voice message from its WAV size.
Duration voiceDuration(int bytes) => Duration(milliseconds: ((bytes - 44).clamp(0, 1 << 31) * 1000) ~/ (_sampleRate * 2));

String formatDuration(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
