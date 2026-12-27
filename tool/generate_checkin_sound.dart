// Generates the safety check-in ring sound:
// android/app/src/main/res/raw/eyye24_checkin_ring.wav
//
// Synthesized here from plain sine waves, like the SOS sound, so the project
// owns it outright: no third-party recording, no licence to track. Re-run
// after changing it:
//
//   dart run tool/generate_checkin_sound.dart
//
// A phone that already has the channel keeps playing its sound under the
// same file name, so listen to it again on a phone after any change.
//
// Shape: a soft two-note bell going UP (E5, A5; the SOS sound goes down),
// eight times, 9.5 s in total. It plays once per notification.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _sampleRate = 44100;
const _seconds = 9.5;
const _chimes = 8;
const _chimeEvery = 1.15; // Seconds from one chime to the next.
const _secondNoteAfter = 0.28;
const _attack = 0.006; // Short ramp: no click.
const _endFade = 0.06;
final _peak = pow(10, -1 / 20).toDouble(); // -1 dBFS: loud, no clipping.

/// The bell's partials: frequency ratio, level, decay in seconds.
const _bell = [(1.0, 1.0, 0.38), (2.0, 0.35, 0.22), (3.0, 0.12, 0.10)];

void main() {
  final samples = Float64List((_sampleRate * _seconds).round());

  void strike(double at, double hz) {
    final start = (at * _sampleRate).round();
    for (var i = start; i < samples.length; i++) {
      final t = (i - start) / _sampleRate;
      final attack = min(1.0, t / _attack);
      for (final (ratio, level, decay) in _bell) {
        samples[i] +=
            attack * level * exp(-t / decay) * sin(2 * pi * hz * ratio * t);
      }
    }
  }

  for (var chime = 0; chime < _chimes; chime++) {
    strike(chime * _chimeEvery, 659.26); // E5
    strike(chime * _chimeEvery + _secondNoteAfter, 880); // A5
  }

  final fade = (_endFade * _sampleRate).round();
  for (var i = 0; i < fade; i++) {
    samples[samples.length - 1 - i] *= i / fade;
  }
  final loudest = samples.fold<double>(0, (m, v) => max(m, v.abs()));
  for (var i = 0; i < samples.length; i++) {
    samples[i] *= _peak / loudest;
  }

  final out = File('android/app/src/main/res/raw/eyye24_checkin_ring.wav');
  out.writeAsBytesSync(_wav(samples));
  stdout.writeln('Wrote ${out.path} ($_seconds s).');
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
    bytes.setInt16(44 + i * 2, (samples[i] * 32767).round(), Endian.little);
  }
  return bytes.buffer.asUint8List();
}
