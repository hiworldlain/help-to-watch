import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/models/reminder_task.dart';
import 'package:help_to_watch/services/speech_service.dart';

void main() {
  group('SpeechScriptBuilder - Bilingual Detection & Extracted Script', () {
    test('detects Chinese text even when UI fallback is English', () {
      expect(
        SpeechScriptBuilder.detectLanguage('明天下午三点半参加项目会议', fallback: 'en'),
        'zh',
      );
      expect(
        SpeechScriptBuilder.detectLanguage('Meeting at 3pm 腾讯会议', fallback: 'en'),
        'zh',
      );
      expect(
        SpeechScriptBuilder.detectLanguage('Flight DL892 boarding in 2 hours', fallback: 'zh'),
        'en',
      );
    });

    test('builds Chinese call script containing sender, title, time, remark, and original message', () {
      final now = DateTime(2026, 12, 10, 10, 0);
      final task = ReminderTask(
        id: 't1',
        title: '产品评审会议',
        remark: '记得带 Q4 PPT 并提前 5 分钟入会',
        source: MessageSource.wechat,
        sender: '张总监',
        originalMessage: '明天下午三点半腾讯会议评审新方案，别迟到！',
        eventTime: DateTime(2026, 12, 11, 15, 30),
        triggerTime: DateTime(2026, 12, 11, 15, 20),
        createdAt: now,
        updatedAt: now,
      );

      // Even if app UI is in English (uiZh: false), Chinese message gets Chinese voice script!
      final script = SpeechScriptBuilder.buildCallScript(task, uiZh: false);
      expect(script.languageCode, 'zh');
      expect(script.text, contains('张总监'));
      expect(script.text, contains('产品评审会议'));
      expect(script.text, contains('12月11日 15点30分'));
      expect(script.text, contains('记得带 Q4 PPT'));
      expect(script.text, contains('明天下午三点半腾讯会议评审新方案'));
    });

    test('builds English call script without duplicating identical remark/original message', () {
      final now = DateTime(2026, 12, 10, 10, 0);
      final task = ReminderTask(
        id: 't2',
        title: 'Submit signed contract',
        remark: 'Send PDF to legal team before 2pm',
        source: MessageSource.whatsapp,
        sender: 'Sarah',
        originalMessage: 'Please submit signed contract tomorrow at 2:30pm.',
        eventTime: DateTime(2026, 12, 11, 14, 30),
        triggerTime: DateTime(2026, 12, 11, 14, 20),
        createdAt: now,
        updatedAt: now,
      );

      final script = SpeechScriptBuilder.buildCallScript(task, uiZh: true);
      expect(script.languageCode, 'en');
      expect(script.text, contains('Sarah'));
      expect(script.text, contains('Submit signed contract'));
      expect(script.text, contains('Send PDF to legal team'));
      expect(script.text, contains('Please submit signed contract'));
    });
  });

  group('SpeechService - Optional Neural TTS WAV Synthesis', () {
    test('calls OpenAI-compatible /audio/speech and writes temporary WAV file', () async {
      final fakeWav = Uint8List.fromList(List<int>.filled(256, 42));
      String? capturedUrl;
      String? capturedAuth;

      final mockClient = MockClient((request) async {
        capturedUrl = request.url.toString();
        capturedAuth = request.headers['Authorization'];
        return http.Response.bytes(fakeWav, 200);
      });

      final tempDir = await Directory.systemTemp.createTemp('htw_tts_test_');
      try {
        final service = SpeechService(client: mockClient);
        const settings = AppSettings(
          speechMode: SpeechMode.neural,
          ttsApiBaseUrl: 'https://api.openai.com/v1',
          ttsApiKey: 'sk-test-123',
          ttsModel: 'tts-1',
          ttsVoice: 'nova',
        );

        final path = await service.synthesizeNeuralWav(
          text: '明天下午三点开会',
          settings: settings,
          outputDirOverride: tempDir,
        );
        expect(path, isNotNull);
        expect(File(path!).existsSync(), isTrue);
        expect(File(path).lengthSync(), 256);
        expect(capturedUrl, 'https://api.openai.com/v1/audio/speech');
        expect(capturedAuth, 'Bearer sk-test-123');
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('returns null cleanly when speechMode is system or server errors', () async {
      final mockClient = MockClient((_) async => http.Response('err', 500));
      final service = SpeechService(client: mockClient);

      final sysPath = await service.synthesizeNeuralWav(
        text: 'hello',
        settings: const AppSettings(speechMode: SpeechMode.system),
      );
      expect(sysPath, isNull);

      final errPath = await service.synthesizeNeuralWav(
        text: 'hello',
        settings: const AppSettings(
          speechMode: SpeechMode.neural,
          ttsApiKey: 'sk-test',
        ),
      );
      expect(errPath, isNull);
    });

    test('parses TtsDiagnostics and serializes AppSettings speech fields cleanly', () {
      final diag = TtsDiagnostics.fromMap({
        'available': true,
        'engineName': 'Windows OneCore + SAPI5',
        'hasChineseVoice': true,
        'hasEnglishVoice': true,
        'installedVoiceCount': 4,
        'details': 'Windows Speech Voices: 4',
      });
      expect(diag.available, isTrue);
      expect(diag.engineName, 'Windows OneCore + SAPI5');
      expect(diag.hasChineseVoice, isTrue);
      expect(diag.hasEnglishVoice, isTrue);
      expect(diag.installedVoiceCount, 4);

      const original = AppSettings(
        alarmSoundMode: AlarmSoundMode.vibrateOnly,
        speechMode: SpeechMode.neural,
        ttsApiBaseUrl: 'https://api.siliconflow.cn/v1',
        ttsApiKey: 'sk-demo-key',
        ttsModel: 'FunAudioLLM/CosyVoice2-0.5B',
        ttsVoice: 'alex',
        updateChannel: UpdateChannel.beta,
      );
      expect(original.isNeuralTtsConfigured, isTrue);
      expect(original.effectivePlayRingtone, isFalse);
      expect(original.effectiveVibrate, isTrue);
      expect(original.effectiveAutoSpeak, isTrue);

      final roundTrip = AppSettings.decode(original.encode());
      expect(roundTrip.alarmSoundMode, AlarmSoundMode.vibrateOnly);
      expect(roundTrip.updateChannel, UpdateChannel.beta);
      expect(roundTrip.speechMode, SpeechMode.neural);
      expect(roundTrip.ttsApiBaseUrl, 'https://api.siliconflow.cn/v1');
      expect(roundTrip.ttsApiKey, 'sk-demo-key');
      expect(roundTrip.ttsModel, 'FunAudioLLM/CosyVoice2-0.5B');
      expect(roundTrip.ttsVoice, 'alex');

      // Verify the 3 AlarmSoundMode behaviors & Off mode suppression
      const ringVib = AppSettings(alarmSoundMode: AlarmSoundMode.ringAndVibrate);
      expect(ringVib.effectivePlayRingtone, isTrue);
      expect(ringVib.effectiveVibrate, isTrue);
      expect(ringVib.effectiveAutoSpeak, isTrue);

      const vibOnly = AppSettings(alarmSoundMode: AlarmSoundMode.vibrateOnly);
      expect(vibOnly.effectivePlayRingtone, isFalse);
      expect(vibOnly.effectiveVibrate, isTrue);
      expect(vibOnly.effectiveAutoSpeak, isTrue);

      // The removed "ringOnly" choice reads as ring + vibrate.
      expect(AlarmSoundMode.fromId('ringOnly'), AlarmSoundMode.ringAndVibrate);

      const offMode = AppSettings(
        alarmSoundMode: AlarmSoundMode.off,
        enableVoiceReadout: true,
      );
      expect(offMode.effectivePlayRingtone, isFalse);
      expect(offMode.effectiveVibrate, isFalse);
      expect(offMode.effectiveAutoSpeak, isFalse);

      // Verify legacy JSON without alarmSoundMode migrates cleanly from enableVibration
      final legacyNoVib = AppSettings.decode('{"enableVibration": false}');
      expect(legacyNoVib.alarmSoundMode, AlarmSoundMode.ringAndVibrate);
      expect(legacyNoVib.updateChannel, UpdateChannel.stable);
    });
  });
}
