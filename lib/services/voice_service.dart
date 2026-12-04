// AME Voice Coach Engine — TTS cues and voice commands (Arabic / English).
// Uses the device's TTS/STT engines; works offline when the device has the
// language pack installed (the app reports availability honestly).
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceCommand { stop, resume, next, pause, note }

VoiceCommand? parseCommand(String words) {
  final w = words.toLowerCase().trim();
  bool has(List<String> k) => k.any(w.contains);
  if (has(['استكمل', 'كمل', 'تابع', 'استئناف', 'resume', 'continue'])) return VoiceCommand.resume;
  if (has(['التالي', 'بعده', 'next'])) return VoiceCommand.next;
  if (has(['أوقف', 'اوقف', 'توقف', 'قف', 'stop', 'end'])) return VoiceCommand.stop;
  if (has(['انتظر', 'إيقاف مؤقت', 'pause', 'wait'])) return VoiceCommand.pause;
  if (has(['ملاحظة', 'سجل', 'note'])) return VoiceCommand.note;
  return null;
}

class VoiceService {
  final FlutterTts _tts = FlutterTts();
  final SpeechToText _stt = SpeechToText();
  bool ttsReady = false;
  bool ttsLangAvailable = false;
  bool sttReady = false;
  String lang = 'ar';
  bool enabled = true;
  final Map<String, DateTime> _lastSaid = {};

  Future<void> init(String language) async {
    lang = language;
    try {
      final code = language == 'ar' ? 'ar-SA' : 'en-US';
      final avail = await _tts.isLanguageAvailable(code);
      ttsLangAvailable = avail == true || avail == 1;
      if (!ttsLangAvailable && language == 'ar') {
        final alt = await _tts.isLanguageAvailable('ar');
        ttsLangAvailable = alt == true || alt == 1;
        await _tts.setLanguage(ttsLangAvailable ? 'ar' : 'en-US');
      } else {
        await _tts.setLanguage(code);
      }
      await _tts.setSpeechRate(0.5);
      await _tts.awaitSpeakCompletion(false);
      ttsReady = true;
    } catch (_) {
      ttsReady = false;
    }
  }

  /// Speak, rate-limited per key so repeated cues don't flood the user.
  Future<void> say(String text, {String? key, Duration minGap = const Duration(seconds: 3)}) async {
    if (!enabled || !ttsReady || text.isEmpty) return;
    if (key != null) {
      final last = _lastSaid[key];
      if (last != null && DateTime.now().difference(last) < minGap) return;
      _lastSaid[key] = DateTime.now();
    }
    await _tts.speak(text);
  }

  Future<void> stopSpeaking() => _tts.stop();

  Future<bool> initStt() async {
    try {
      sttReady = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
    } catch (_) {
      sttReady = false;
    }
    return sttReady;
  }

  /// Listen once; returns recognized words via callback.
  Future<void> listen(void Function(String words) onWords, {bool offline = false}) async {
    if (!sttReady && !await initStt()) return;
    await _stt.listen(
      onResult: (r) {
        if (r.finalResult) onWords(r.recognizedWords);
      },
      listenOptions: SpeechListenOptions(
        onDevice: offline,
        partialResults: false,
        cancelOnError: true,
        localeId: lang == 'ar' ? 'ar_SA' : 'en_US',
        listenFor: const Duration(seconds: 6),
        pauseFor: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> stopListening() => _stt.stop();
  bool get isListening => _stt.isListening;

  // Phrases
  String rep(int n) => '$n';
  String rest(int s) => lang == 'ar' ? 'استرح $s ثانية' : 'Rest $s seconds';
  String breath() => lang == 'ar'
      ? 'ازفر أثناء الجهد وخذ نفساً أثناء العودة'
      : 'Exhale on effort, inhale on the way back';
  String start(String name) => lang == 'ar' ? 'ابدأ $name' : 'Start $name';
  String setDone(int s) => lang == 'ar' ? 'انتهت المجموعة $s. أحسنت' : 'Set $s done. Good work';
  String paused() => lang == 'ar'
      ? 'تم إيقاف العد. صحح الوضعية ثم قل استكمل أو اضغط زر الاستكمال'
      : 'Counting paused. Fix your form, then say continue or press resume';
  String lowConf() => lang == 'ar'
      ? 'لا أرى جسمك بوضوح. ابتعد قليلاً وحسّن الإضاءة'
      : "I can't see you clearly. Step back and improve the lighting";
}
