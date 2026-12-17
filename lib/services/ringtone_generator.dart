import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Synthesizes a clean, pleasant dual-chime incoming-call WAV ringtone at runtime
/// so Windows `PlaySoundW` has a native, looping phone ringtone with zero external assets.
class RingtoneGenerator {
  static Future<String?> ensureRingtoneWavFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, 'htw_call_ringtone.wav'));
      if (!await file.exists()) {
        final bytes = buildCallRingtoneWavBytes();
        await file.writeAsBytes(bytes, flush: true);
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// Builds a 2.4-second 16-bit PCM mono WAV (22050 Hz) with a warm melodic phone ring cadence.
  static Uint8List buildCallRingtoneWavBytes() {
    const sampleRate = 22050;
    const durationSec = 2.4;
    final numSamples = (sampleRate * durationSec).toInt();
    final dataSize = numSamples * 2;
    final header = ByteData(44);

    // RIFF header
    header.setUint32(0, 0x52494646, Endian.big); // "RIFF"
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint32(8, 0x57415645, Endian.big); // "WAVE"
    // fmt chunk
    header.setUint32(12, 0x666d7420, Endian.big); // "fmt "
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, 1, Endian.little); // Mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    // data chunk
    header.setUint32(36, 0x64617461, Endian.big); // "data"
    header.setUint32(40, dataSize, Endian.little);

    final pcm = ByteData(dataSize);
    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      double sample = 0.0;

      // Two crisp melodic ring bursts (0.0-0.55s and 0.70-1.25s), then 1.15s pause
      double? burstT;
      if (t >= 0.0 && t <= 0.55) {
        burstT = t;
      } else if (t >= 0.70 && t <= 1.25) {
        burstT = t - 0.70;
      }

      if (burstT != null) {
        // Gentle attack/release envelope
        double env = 1.0;
        if (burstT < 0.03) env = burstT / 0.03;
        if (burstT > 0.50) env = (0.55 - burstT) / 0.05;
        env = env.clamp(0.0, 1.0);

        // Soft 20Hz telephone-bell tremolo modulating harmonious C6/E6/G6 chord tones
        final tremolo = 0.78 + 0.22 * math.sin(2 * math.pi * 18.0 * burstT);
        final freqA = burstT < 0.27 ? 659.25 : 783.99; // E5 -> G5
        final freqB = burstT < 0.27 ? 880.00 : 1046.50; // A5 -> C6
        sample =
            env *
            tremolo *
            0.35 *
            (0.6 * math.sin(2 * math.pi * freqA * t) +
                0.4 * math.sin(2 * math.pi * freqB * t));
      }

      final intVal = (sample * 32767).round().clamp(-32768, 32767);
      pcm.setInt16(i * 2, intVal, Endian.little);
    }

    final result = Uint8List(44 + dataSize);
    result.setRange(0, 44, header.buffer.asUint8List());
    result.setRange(44, 44 + dataSize, pcm.buffer.asUint8List());
    return result;
  }
}
