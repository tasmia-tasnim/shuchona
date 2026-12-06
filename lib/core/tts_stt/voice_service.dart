import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:shuchona/core/localization/app_locale.dart';

/// Unified Voice Engine wrapping `flutter_tts` (auto-detected Bangla & English
/// female read-aloud with sentence chunking for Web & Android reliability)
/// and `speech_to_text` (Bangla `bn_BD` & English `en_US` push-to-talk).
class VoiceState {
  const VoiceState({
    this.isSpeaking = false,
    this.speakingTag,
    this.isListening = false,
    this.sttAvailable = false,
    this.recognizedWords = '',
    this.soundLevel = 0.0,
    this.statusMessage,
  });

  final bool isSpeaking;
  final String? speakingTag;
  final bool isListening;
  final bool sttAvailable;
  final String recognizedWords;
  final double soundLevel;
  final String? statusMessage;

  VoiceState copyWith({
    bool? isSpeaking,
    String? speakingTag,
    bool clearSpeakingTag = false,
    bool? isListening,
    bool? sttAvailable,
    String? recognizedWords,
    double? soundLevel,
    String? statusMessage,
    bool clearStatus = false,
  }) {
    return VoiceState(
      isSpeaking: isSpeaking ?? this.isSpeaking,
      speakingTag: clearSpeakingTag ? null : (speakingTag ?? this.speakingTag),
      isListening: isListening ?? this.isListening,
      sttAvailable: sttAvailable ?? this.sttAvailable,
      recognizedWords: recognizedWords ?? this.recognizedWords,
      soundLevel: soundLevel ?? this.soundLevel,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

class VoiceController extends StateNotifier<VoiceState> {
  VoiceController() : super(const VoiceState()) {
    _initTts();
  }

  final FlutterTts _tts = FlutterTts();
  final SpeechToText _stt = SpeechToText();
  bool _sttInitialized = false;
  int _speakSessionId = 0;
  List<Map<String, String>> _cachedVoices = const [];

  static final RegExp _banglaScriptRegex = RegExp(r'[\u0980-\u09FF]');

  static const List<String> _femaleVoiceHints = [
    'female',
    'woman',
    'bn-bd-x-ban',
    'bn-bd-x-baa',
    'bn-in-x-bnf',
    'bn-in-x-bin',
    'tanisha',
    'nabanita',
    'neerja',
    'samantha',
    'victoria',
    'karen',
    'moira',
    'tessa',
    'veena',
    'fiona',
    'serena',
    'kate',
    'zira',
    'jenny',
    'aria',
    'sonia',
    'libby',
    'sara',
    'ava',
    'emma',
    'google us english',
    'google uk english female',
    'en-us-x-sfg',
    'en-us-x-tpf',
    'en-us-x-iob',
    'en-gb-x-gba',
    'en-gb-x-gbg',
    'en-in-x-ena',
    'en-in-x-enc',
    'wavenet-a',
    'wavenet-c',
    'wavenet-e',
    'wavenet-f',
    'neural2-c',
    'neural2-e',
    'neural2-f',
  ];

  static const List<String> _maleVoiceHints = [
    'male',
    'man',
    'bashkar',
    'pradeep',
    'david',
    'mark',
    'george',
    'daniel',
    'alex',
    'ryan',
    'guy',
    'andrew',
    'brian',
    'en-us-x-iom',
    'en-us-x-tpd',
    'en-gb-x-gbb',
    'en-gb-x-gbd',
    'bn-bd-x-bap',
    'bn-bd-x-bab',
    'bn-in-x-bnd',
    'bn-in-x-bne',
  ];

  Future<void> _initTts() async {
    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(kIsWeb ? 0.96 : 0.48);
      await _tts.setPitch(1.12); // warm natural female pitch
      await _tts.setVolume(1.0);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await _tts.setSharedInstance(true);
      }
      _tts.setErrorHandler((_) {
        if (mounted) {
          state = state.copyWith(isSpeaking: false, clearSpeakingTag: true);
        }
      });
      await _loadVoices();
    } catch (e) {
      debugPrint('SHUCHONA TTS init note: $e');
    }
  }

  Future<void> _loadVoices() async {
    if (_cachedVoices.isNotEmpty) return;
    try {
      final raw = await _tts.getVoices;
      if (raw is List) {
        _cachedVoices = raw
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (v) => {
                'name': (v['name'] ?? '').toString(),
                'locale': (v['locale'] ?? '').toString(),
              },
            )
            .where((v) => v['name']!.isNotEmpty)
            .toList();
      }
    } catch (_) {}
  }

  /// Auto-detects whether the text is primarily Bangla or English and configures
  /// the best available female voice on Android, iOS, or Web.
  Future<void> _configureFemaleVoiceForText(
    String text,
    AppLocale fallbackLocale,
  ) async {
    final banglaChars = _banglaScriptRegex.allMatches(text).length;
    final isBanglaText = banglaChars >= 3 ||
        (banglaChars > 0 && banglaChars * 3 >= text.length);
    final preferBangla =
        isBanglaText || (banglaChars == 0 && fallbackLocale.isBangla && !RegExp(r'[a-zA-Z]{4,}').hasMatch(text));

    await _loadVoices();

    final targetPrefix = preferBangla ? 'bn' : 'en';
    final preferredLocales = preferBangla
        ? ['bn-BD', 'bn_BD', 'bn-IN', 'bn_IN', 'bn']
        : ['en-US', 'en_US', 'en-GB', 'en_GB', 'en-IN', 'en_IN', 'en'];

    Map<String, String>? chosenVoice;
    if (_cachedVoices.isNotEmpty) {
      final matchingLang = _cachedVoices.where((v) {
        final loc = v['locale']!.toLowerCase().replaceAll('_', '-');
        return loc == targetPrefix || loc.startsWith('$targetPrefix-');
      }).toList();

      if (matchingLang.isNotEmpty) {
        int scoreVoice(Map<String, String> v) {
          final name = v['name']!.toLowerCase();
          final loc = v['locale']!.toLowerCase().replaceAll('_', '-');
          var score = 0;

          // Strongly prefer female voices, penalize male voices
          if (_femaleVoiceHints.any((h) => name.contains(h))) {
            score += 40;
          }
          if (_maleVoiceHints.any((h) => name.contains(h))) {
            score -= 50;
          }
          if (preferBangla && loc == 'bn-bd') score += 20;
          if (preferBangla && loc == 'bn-in') score += 12;
          if (!preferBangla && loc == 'en-us') score += 15;
          if (name.contains('google') || name.contains('natural') || name.contains('neural')) {
            score += 10;
          }
          return score;
        }

        matchingLang.sort((a, b) => scoreVoice(b).compareTo(scoreVoice(a)));
        chosenVoice = matchingLang.first;
      }
    }

    if (chosenVoice != null) {
      try {
        await _tts.setLanguage(chosenVoice['locale']!);
        await _tts.setVoice({
          'name': chosenVoice['name']!,
          'locale': chosenVoice['locale']!,
        });
      } catch (_) {
        await _setFallbackLanguage(preferredLocales);
      }
    } else {
      await _setFallbackLanguage(preferredLocales);
    }

    // Gentle female tone + natural rate per platform
    await _tts.setSpeechRate(kIsWeb ? 0.96 : 0.48);
    await _tts.setPitch(1.12);
    await _tts.setVolume(1.0);
  }

  Future<void> _setFallbackLanguage(List<String> locales) async {
    for (final code in locales) {
      try {
        final available = await _tts.isLanguageAvailable(code);
        if (available == true || available == 1) {
          await _tts.setLanguage(code);
          return;
        }
      } catch (_) {}
    }
    try {
      await _tts.setLanguage(locales.first);
    } catch (_) {}
  }

  /// Cleans bullets/emojis and splits long AI replies into ~220-char chunks so
  /// Chrome Web Speech API and Android TTS never silently truncate or fail.
  List<String> _prepareSpeechChunks(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[•*_#`]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return const [];

    final sentences = cleaned
        .split(RegExp(r'(?<=[.!?।])\s+|\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final chunks = <String>[];
    final buf = StringBuffer();
    for (final sentence in sentences) {
      if (buf.isNotEmpty && buf.length + sentence.length + 1 > 220) {
        chunks.add(buf.toString().trim());
        buf.clear();
      }
      if (sentence.length > 240) {
        if (buf.isNotEmpty) {
          chunks.add(buf.toString().trim());
          buf.clear();
        }
        for (var i = 0; i < sentence.length; i += 220) {
          final end = (i + 220).clamp(0, sentence.length);
          chunks.add(sentence.substring(i, end).trim());
        }
      } else {
        if (buf.isNotEmpty) buf.write(' ');
        buf.write(sentence);
      }
    }
    if (buf.isNotEmpty) {
      chunks.add(buf.toString().trim());
    }
    return chunks;
  }

  Future<void> speak(
    String text, {
    required AppLocale locale,
    String? tag,
  }) async {
    final chunks = _prepareSpeechChunks(text);
    if (chunks.isEmpty) return;

    // Toggle off if pressing the same speaking button
    if (state.isSpeaking && tag != null && state.speakingTag == tag) {
      await stopSpeaking();
      return;
    }

    final sessionId = ++_speakSessionId;
    final activeTag = tag ?? text.hashCode.toString();

    try {
      await _tts.stop();
      await _configureFemaleVoiceForText(text, locale);

      if (!mounted || sessionId != _speakSessionId) return;
      state = state.copyWith(
        isSpeaking: true,
        speakingTag: activeTag,
        clearStatus: true,
      );

      for (final chunk in chunks) {
        if (!mounted || sessionId != _speakSessionId) return;
        await _tts.speak(chunk);
      }
    } catch (e) {
      debugPrint('SHUCHONA TTS speak fallback: $e');
    } finally {
      if (mounted && sessionId == _speakSessionId) {
        state = state.copyWith(isSpeaking: false, clearSpeakingTag: true);
      }
    }
  }

  Future<void> stopSpeaking() async {
    _speakSessionId++;
    try {
      await _tts.stop();
    } catch (_) {}
    if (mounted) {
      state = state.copyWith(isSpeaking: false, clearSpeakingTag: true);
    }
  }

  Future<bool> _ensureSttInitialized() async {
    if (_sttInitialized && state.sttAvailable) return true;
    try {
      final ok = await _stt.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'done' || status == 'notListening') {
            state = state.copyWith(isListening: false, soundLevel: 0.0);
          }
        },
        onError: (err) {
          if (!mounted) return;
          state = state.copyWith(
            isListening: false,
            soundLevel: 0.0,
            statusMessage: err.errorMsg,
          );
        },
      );
      _sttInitialized = ok;
      state = state.copyWith(sttAvailable: ok);
      return ok;
    } catch (e) {
      debugPrint('SHUCHONA STT init unavailable on this platform: $e');
      _sttInitialized = false;
      state = state.copyWith(sttAvailable: false);
      return false;
    }
  }

  /// Starts Bangla (`bn_BD`) or English (`en_US`) voice recognition.
  Future<bool> startListening({
    required AppLocale locale,
    required void Function(String text, bool isFinal) onResult,
  }) async {
    await stopSpeaking();
    final available = await _ensureSttInitialized();
    if (!available) {
      state = state.copyWith(
        isListening: false,
        statusMessage: locale.isBangla
            ? 'মাইক্রোফোন পাওয়া যায়নি — নিচে টাইপ করে প্রশ্ন করুন'
            : 'Microphone unavailable on this device — type your question below',
      );
      return false;
    }

    try {
      state = state.copyWith(
        isListening: true,
        recognizedWords: '',
        soundLevel: 0.3,
        clearStatus: true,
      );
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: locale.sttLocaleId,
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 4),
        ),
        onSoundLevelChange: (level) {
          if (mounted) {
            final normalized = ((level + 2) / 12).clamp(0.1, 1.0);
            state = state.copyWith(soundLevel: normalized);
          }
        },
        onResult: (result) {
          if (!mounted) return;
          state = state.copyWith(recognizedWords: result.recognizedWords);
          onResult(result.recognizedWords, result.finalResult);
          if (result.finalResult) {
            state = state.copyWith(isListening: false, soundLevel: 0.0);
          }
        },
      );
      return true;
    } catch (e) {
      debugPrint('SHUCHONA STT listen error: $e');
      state = state.copyWith(isListening: false, soundLevel: 0.0);
      return false;
    }
  }

  Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (_) {}
    if (mounted) {
      state = state.copyWith(isListening: false, soundLevel: 0.0);
    }
  }

  @override
  void dispose() {
    _speakSessionId++;
    _tts.stop();
    _stt.stop();
    super.dispose();
  }
}

final voiceControllerProvider =
    StateNotifierProvider<VoiceController, VoiceState>((ref) {
  return VoiceController();
});
