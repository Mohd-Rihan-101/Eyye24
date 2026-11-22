// Generates the SOS alert notification sound:
// android/app/src/main/res/raw/eyye24_sos_alert.wav
//
// The tone is synthesized here from plain sine waves, so the project owns
// it outright: no third-party recording, no licence to track. Re-run after
// changing it:
//
//   dart run tool/generate_sos_sound.dart
//
// Shape: three hi-lo two-tone bursts (B5 / G5, with a soft second harmonic
// so it carries on small phone speakers), ~1.5 s in total. It plays once
// per notification; Android never loops a notification-channel sound.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _sampleRate = 44100;
const _peak = 0.7; // About -3 dBFS: loud, without clipping.

void main() {
  final samples = <double>[];
  void tone(double hz, int ms) {
    final n = _sampleRate * ms ~/ 1000;
    final fade = _sampleRate * 8 ~/ 1000; // 8 ms ramps: no clicks.
    for (var i = 0; i < n; i++) {
      final t = i / _sampleRate;
      final envelope = min(1.0, min(i, n - 1 - i) / fade);
      final wave = sin(2 * pi * hz * t) + 0.25 * sin(4 * pi * hz * t);
      samples.add(_peak * envelope * wave / 1.25);
    }
  }

  void silence(int ms) =>
      samples.addAll(List.filled(_sampleRate * ms ~/ 1000, 0.0));

  for (var burst = 0; burst < 3; burst++) {
    tone(987.77, 180); // B5
    tone(783.99, 180); // G5
    silence(burst < 2 ? 110 : 40);
  }

  final out = File('android/app/src/main/res/raw/eyye24_sos_alert.wav');
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(_wav(samples));
  stdout.writeln('Wrote ${out.path} (${samples.length / _sampleRate} s).');
}

/// 16-bit PCM mono WAV.
Uint8List _wav(List<double> samples) {
  final dataBytes = samples.length * 2;
  final bytes = ByteData(44 + dataBytes);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little); // fmt chunk size
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, _sampleRate, Endian.little);
  bytes.setUint32(28, _sampleRate * 2, Endian.little); // byte rate
  bytes.setUint16(32, 2, Endian.little); // block align
  bytes.setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  bytes.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    bytes.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes.buffer.asUint8List();
}
