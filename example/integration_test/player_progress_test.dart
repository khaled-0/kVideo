import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kvideo/kvideo.dart';

// Six seconds of silent 8 kHz mono PCM, with no network or media fixture needed.
Uint8List silentWave() {
  const sampleRate = 8000;
  const sampleBytes = 2;
  const pcmBytes = 6 * sampleRate * sampleBytes;
  final wave = ByteData(44 + pcmBytes);
  wave.setUint32(0, 0x52494646); // RIFF
  wave.setUint32(4, 36 + pcmBytes, Endian.little);
  wave.setUint32(8, 0x57415645); // WAVE
  wave.setUint32(12, 0x666d7420); // fmt
  wave.setUint32(16, 16, Endian.little);
  wave.setUint16(20, 1, Endian.little); // PCM
  wave.setUint16(22, 1, Endian.little); // Mono
  wave.setUint32(24, sampleRate, Endian.little);
  wave.setUint32(28, sampleRate * sampleBytes, Endian.little);
  wave.setUint16(32, sampleBytes, Endian.little);
  wave.setUint16(34, sampleBytes * 8, Endian.little);
  wave.setUint32(36, 0x64617461); // data
  wave.setUint32(40, pcmBytes, Endian.little);
  return wave.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('getProgress reports whole seconds after seeking', (_) async {
    final folder = await Directory.systemTemp.createTemp('kvideo-progress-');
    addTearDown(() => folder.delete(recursive: true));
    final file = await File(
      '${folder.path}/silent.wav',
    ).writeAsBytes(silentWave());
    final player = PlayerController(androidViewMode: AndroidViewMode.hybrid);
    await player.initialize(
      configuration: PlayerConfiguration(initializeIMA: false),
    );
    addTearDown(player.dispose);

    await player.play(Media(url: file.uri.toString()));
    await player.pause();
    await player.seekTo(const Duration(milliseconds: 2698));
    final deadline = DateTime.now().add(const Duration(seconds: 6));
    while (player.state.progress.value.inSeconds != 2 &&
        DateTime.now().isBefore(deadline)) {
      expect(player.state.error.value, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    expect(player.state.progress.value, const Duration(seconds: 2));
    expect(await player.getProgress(), const Duration(seconds: 2));
  });
}
