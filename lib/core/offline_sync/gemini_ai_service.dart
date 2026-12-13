import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/constants/clinical_prompts.dart';
import 'package:shuchona/core/localization/app_locale.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_models.dart';

/// Lightweight conversation turn passed to the AI chat model for multi-turn memory.
class ChatTurn {
  const ChatTurn({
    required this.isUser,
    required this.content,
  });

  final bool isUser;
  final String content;
}

/// AI-generated personalized daily habit suggestion derived from a user's chats.
class SuggestedHabit {
  const SuggestedHabit({
    required this.id,
    required this.titleBn,
    required this.titleEn,
    required this.reasonBn,
    required this.reasonEn,
    required this.emoji,
    required this.isQuitHabit,
  });

  final String id;
  final String titleBn;
  final String titleEn;
  final String reasonBn;
  final String reasonEn;
  final String emoji;
  final bool isQuitHabit;
}

/// Structured result from Groq habit suggestion endpoint so the UI can distinguish
/// invalid/missing keys from offline state or transient API errors.
class SuggestedHabitsResult {
  const SuggestedHabitsResult({
    this.habits = const [],
    this.errorCode,
    this.errorDetail,
  });

  final List<SuggestedHabit> habits;
  final String? errorCode;
  final String? errorDetail;

  bool get hasError => errorCode != null;
}

/// Unified AI Service supporting:
/// 1. Live Groq multi-turn conversational AI (`GROQ_API_KEY` via Hive setting,
///    `--dart-define`, or gitignored `assets/config/api_keys.json`)
/// 2. Live Gemini Multimodal Vision OCR & fallback chat (`GEMINI_API_KEY`)
/// 3. WHO & DGHS Bangladesh grounded offline clinical RAG fallback when offline
class GeminiAiService {
  GeminiAiService._();

  static final GeminiAiService instance = GeminiAiService._();

  String _hiveGroqKey = '';
  String _runtimeGroqKey = '';
  String _runtimeGeminiKey = '';
  bool _localKeysLoaded = false;

  /// Loads API keys from local Hive override and the gitignored local asset
  /// `assets/config/api_keys.json` if present.
  Future<void> loadLocalApiKeys() async {
    final saved = HiveStorageService.instance.read<String>(
      AppConstants.boxProfile,
      'groq_api_key',
      defaultValue: '',
    );
    if (saved != null && saved.trim().isNotEmpty) {
      _hiveGroqKey = saved.trim();
    }

    if (_localKeysLoaded) return;
    _localKeysLoaded = true;
    try {
      final raw = await rootBundle.loadString('assets/config/api_keys.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final groq = (decoded['GROQ_API_KEY'] as String? ?? '').trim();
        final gemini = (decoded['GEMINI_API_KEY'] as String? ?? '').trim();
        if (groq.isNotEmpty && !groq.startsWith('YOUR_')) {
          _runtimeGroqKey = groq;
        }
        if (gemini.isNotEmpty && !gemini.startsWith('YOUR_')) {
          _runtimeGeminiKey = gemini;
        }
      }
    } catch (_) {
      // Optional gitignored local file — safe to ignore if absent.
    }
  }

  /// Saves or updates a user-provided Groq API key locally in Hive so AI features
  /// continue working even if a bundled key expires or needs rotation.
  Future<void> setGroqApiKey(String key) async {
    final clean = key.trim();
    _hiveGroqKey = clean;
    await HiveStorageService.instance.write(
      AppConstants.boxProfile,
      'groq_api_key',
      clean,
    );
  }

  String get _effectiveGroqKey {
    if (_hiveGroqKey.isNotEmpty) return _hiveGroqKey;
    final envKey = AppConstants.groqApiKey.trim();
    return envKey.isNotEmpty ? envKey : _runtimeGroqKey;
  }

  String get maskedGroqKey {
    final key = _effectiveGroqKey;
    if (key.length < 10) return key.isEmpty ? 'Not set' : 'Configured';
    return '${key.substring(0, 8)}...${key.substring(key.length - 4)}';
  }

  String get _effectiveGeminiKey {
    final envKey = AppConstants.geminiApiKey.trim();
    return envKey.isNotEmpty ? envKey : _runtimeGeminiKey;
  }

  bool get hasGroqApiKey => _effectiveGroqKey.isNotEmpty;
  bool get hasGeminiApiKey => _effectiveGeminiKey.isNotEmpty;
  bool get hasApiKey => hasGroqApiKey || hasGeminiApiKey;

  /// Generates a real, multi-turn, safety-aligned conversational response for
  /// SHUCHONA AI Chatbot in Bangla or English.
  /// Note: Tier 1 RedFlagEngine ALWAYS runs before calling this method.
  Future<({String text, String sourceBadgeBn, String sourceBadgeEn})>
      generateHealthGuidance({
    required String userQuery,
    required AppLocale locale,
    required bool isOnline,
    List<ChatTurn> history = const [],
    int? moodSupportScore,
    int moodUserTurns = 0,
  }) async {
    await loadLocalApiKeys();

    final systemPrompt = moodSupportScore != null
        ? ClinicalPrompts.moodComfortSystemPrompt(
            isBangla: locale.isBangla,
            moodScore: moodSupportScore,
            userTurnsInSession: moodUserTurns,
          )
        : ClinicalPrompts.chatbotSystemPrompt(isBangla: locale.isBangla);

    // 1. Primary: Live Groq Multi-Turn Conversational AI
    if (hasGroqApiKey && isOnline) {
      final groqReply = await _callGroqChat(
        userQuery: userQuery,
        systemPrompt: systemPrompt,
        history: history,
      );
      if (groqReply != null && groqReply.isNotEmpty) {
        return (
          text: groqReply,
          sourceBadgeBn: moodSupportScore != null
              ? 'সূচনা AI • মানসিক প্রশান্তি ও সহমর্মিতা'
              : 'সূচনা AI • স্বাস্থ্য সহায়ক',
          sourceBadgeEn: moodSupportScore != null
              ? 'SHUCHONA AI • Caring Mood Support'
              : 'SHUCHONA AI • Health Companion',
        );
      }
    }

    // 2. Secondary: Live Gemini Multi-Turn Chat (if configured)
    if (hasGeminiApiKey && isOnline) {
      try {
        final model = GenerativeModel(
          model: AppConstants.geminiModel,
          apiKey: _effectiveGeminiKey,
          systemInstruction: Content.system(systemPrompt),
        );
        final contents = <Content>[
          for (final turn in history)
            turn.isUser
                ? Content.text(turn.content)
                : Content.model([TextPart(turn.content)]),
          Content.text(userQuery),
        ];
        final response = await model.generateContent(contents);
        final text = _cleanAiText(response.text ?? '');
        if (text.isNotEmpty) {
          return (
            text: text,
            sourceBadgeBn: 'সূচনা AI • WHO ও DGHS নির্দেশিকা',
            sourceBadgeEn: 'SHUCHONA AI • WHO & DGHS Grounded',
          );
        }
      } catch (e) {
        debugPrint('SHUCHONA Gemini fallback triggered: $e');
      }
    }

    // 3. Offline Clinical RAG Fallback (WHO & DGHS Bangladesh)
    return _offlineClinicalRagReply(userQuery, locale);
  }

  Future<String?> _callGroqChat({
    required String userQuery,
    required String systemPrompt,
    required List<ChatTurn> history,
  }) async {
    final recentHistory = history.length > 16
        ? history.sublist(history.length - 16)
        : history;

    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content': systemPrompt,
      },
      for (final turn in recentHistory)
        {
          'role': turn.isUser ? 'user' : 'assistant',
          'content': turn.content,
        },
      {
        'role': 'user',
        'content': userQuery,
      },
    ];

    final uri = Uri.parse(AppConstants.groqChatEndpoint);

    for (final modelId in AppConstants.groqChatModels) {
      try {
        final payload = <String, dynamic>{
          'model': modelId,
          'messages': messages,
          'temperature': 0.45,
          'max_completion_tokens': 1200,
        };
        if (modelId.startsWith('openai/gpt-oss')) {
          payload['reasoning_effort'] = 'low';
        }

        final response = await http
            .post(
              uri,
              headers: {
                'Authorization': 'Bearer $_effectiveGroqKey',
                'Content-Type': 'application/json; charset=utf-8',
              },
              body: utf8.encode(jsonEncode(payload)),
            )
            .timeout(const Duration(seconds: 22));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes))
              as Map<String, dynamic>;
          final choices = decoded['choices'] as List<dynamic>?;
          if (choices != null && choices.isNotEmpty) {
            final first = choices.first as Map<String, dynamic>;
            final message = first['message'] as Map<String, dynamic>?;
            final content = _cleanAiText(message?['content'] as String? ?? '');
            if (content.isNotEmpty) {
              return content;
            }
          }
        } else {
          debugPrint(
            'SHUCHONA Groq ($modelId) HTTP ${response.statusCode}: ${utf8.decode(response.bodyBytes)}',
          );
        }
      } catch (e) {
        debugPrint('SHUCHONA Groq ($modelId) error: $e');
      }
    }
    return null;
  }

  /// Dynamically generates 3–4 personalized daily habit suggestions from the
  /// user's latest SHUCHONA AI chat messages using the Groq API endpoint.
  Future<SuggestedHabitsResult> suggestHabitsFromChats({
    required List<ChatTurn> recentChats,
    required List<String> existingHabitTitles,
    required bool isOnline,
  }) async {
    await loadLocalApiKeys();
    if (!isOnline) {
      return const SuggestedHabitsResult(errorCode: 'offline');
    }
    if (!hasGroqApiKey) {
      return const SuggestedHabitsResult(errorCode: 'missing_key');
    }
    if (recentChats.isEmpty) {
      return const SuggestedHabitsResult();
    }

    // Use the MOST RECENT 14 turns so new symptom discussions drive habit ideas.
    final latestTurns = recentChats.length > 14
        ? recentChats.sublist(recentChats.length - 14)
        : recentChats;
    final transcript = latestTurns
        .map((t) => '${t.isUser ? "User" : "SHUCHONA"}: ${t.content}')
        .join('\n');

    final uri = Uri.parse(AppConstants.groqChatEndpoint);
    var sawRateLimit = false;
    String? lastErrDetail;

    for (final modelId in AppConstants.groqChatModels) {
      try {
        final payload = <String, dynamic>{
          'model': modelId,
          'temperature': 0.4,
          'max_completion_tokens': 1200,
          'messages': [
            {
              'role': 'system',
              'content': ClinicalPrompts.habitSuggestionsPrompt(
                existingHabitTitles: existingHabitTitles,
              ),
            },
            {
              'role': 'user',
              'content':
                  'Here are the user\'s recent health/wellness chats:\n$transcript\n\nReturn the JSON with 3 to 4 personalized daily habits.',
            },
          ],
        };
        if (modelId.startsWith('openai/gpt-oss')) {
          payload['reasoning_effort'] = 'low';
        }

        final response = await http
            .post(
              uri,
              headers: {
                'Authorization': 'Bearer $_effectiveGroqKey',
                'Content-Type': 'application/json; charset=utf-8',
              },
              body: utf8.encode(jsonEncode(payload)),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes))
              as Map<String, dynamic>;
          final choices = decoded['choices'] as List<dynamic>?;
          if (choices != null && choices.isNotEmpty) {
            final msg = (choices.first as Map<String, dynamic>)['message']
                as Map<String, dynamic>?;
            final raw = (msg?['content'] as String? ?? '').trim();
            final parsed = parseSuggestedHabitsJson(raw);
            if (parsed.isNotEmpty) {
              return SuggestedHabitsResult(habits: parsed);
            }
            lastErrDetail = 'parse_empty';
          }
        } else if (response.statusCode == 401 || response.statusCode == 403) {
          final body = utf8.decode(response.bodyBytes);
          debugPrint('SHUCHONA Groq Auth HTTP ${response.statusCode}: $body');
          return SuggestedHabitsResult(
            errorCode: 'invalid_key',
            errorDetail: 'HTTP ${response.statusCode}',
          );
        } else if (response.statusCode == 429) {
          sawRateLimit = true;
          lastErrDetail = 'HTTP 429';
        } else {
          lastErrDetail = 'HTTP ${response.statusCode}';
          debugPrint(
            'SHUCHONA Habit Suggestion ($modelId) HTTP ${response.statusCode}: ${utf8.decode(response.bodyBytes)}',
          );
        }
      } catch (e) {
        lastErrDetail = e.toString();
        debugPrint('SHUCHONA Habit Suggestion ($modelId) error: $e');
      }
    }

    return SuggestedHabitsResult(
      errorCode: sawRateLimit ? 'rate_limit' : 'api_error',
      errorDetail: lastErrDetail,
    );
  }

  /// Parses Groq JSON into typed `SuggestedHabit` cards.
  List<SuggestedHabit> parseSuggestedHabitsJson(String rawText) {
    final cleaned = rawText.replaceAll(
      RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
      '',
    );
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start == -1 || end <= start) return const [];

    try {
      final map =
          jsonDecode(cleaned.substring(start, end + 1)) as Map<String, dynamic>;
      final list = map['habits'] as List<dynamic>? ?? const [];
      final out = <SuggestedHabit>[];
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is! Map<String, dynamic>) continue;
        final titleEn = _cleanAiText(item['titleEn'] as String? ?? '');
        final titleBn = _cleanAiText(item['titleBn'] as String? ?? '');
        if (titleEn.isEmpty && titleBn.isEmpty) continue;
        final reasonEn = _cleanAiText(item['reasonEn'] as String? ?? '');
        final reasonBn = _cleanAiText(item['reasonBn'] as String? ?? '');
        final emoji = (item['emoji'] as String? ?? '🌿').trim();
        final kindStr = (item['kind'] as String? ?? 'buildHealthy').trim();
        out.add(
          SuggestedHabit(
            id: 'ai_hab_${titleEn.toLowerCase().hashCode}_$i',
            titleBn: titleBn.isNotEmpty ? titleBn : titleEn,
            titleEn: titleEn.isNotEmpty ? titleEn : titleBn,
            reasonBn: reasonBn.isNotEmpty ? reasonBn : reasonEn,
            reasonEn: reasonEn.isNotEmpty ? reasonEn : reasonBn,
            emoji: emoji.isNotEmpty ? emoji : '🌿',
            isQuitHabit: kindStr == 'quitHarmful',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  String _cleanAiText(String raw) {
    var text = raw.replaceAll(
      RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
      '',
    );
    text = text.replaceAll('**', '');
    text = text.replaceAll('__', '');
    text = text.replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '');
    text = text.replaceAll(RegExp(r'^\*\s+', multiLine: true), '• ');
    text = text.replaceAll('*', '');
    return text.trim();
  }

  /// Detects image MIME type from raw file magic bytes so JPEG, PNG, and WebP
  /// camera photos or screenshots all work seamlessly with Vision AI.
  String _detectImageMimeType(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  /// Multimodal Vision OCR for ANY uploaded camera/gallery prescription photo.
  /// Primary: Live Groq Vision (`qwen/qwen3.8-27b`) using the same GROQ_API_KEY.
  /// Secondary: Live Gemini Vision if GEMINI_API_KEY is configured.
  /// Never returns fake/dummy prescriptions if reading fails.
  Future<({
    String doctorName,
    String clinicName,
    String patientInfo,
    String clinicalNotes,
    String overallSummaryBn,
    String overallSummaryEn,
    List<RawExtractedMed> items,
    bool usedLiveVisionApi,
    String? errorMessageBn,
    String? errorMessageEn,
  })> extractPrescriptionFromImage({
    required Uint8List imageBytes,
    required bool isOnline,
  }) async {
    await loadLocalApiKeys();

    if (!isOnline) {
      return (
        doctorName: '',
        clinicName: '',
        patientInfo: '',
        clinicalNotes: '',
        overallSummaryBn: '',
        overallSummaryEn: '',
        items: const <RawExtractedMed>[],
        usedLiveVisionApi: false,
        errorMessageBn:
            'প্রেসক্রিপশন ছবি পড়ার জন্য ইন্টারনেট সংযোগ প্রয়োজন। অফলাইন মোড বন্ধ করে আবার চেষ্টা করুন।',
        errorMessageEn:
            'Internet connection is needed to read a prescription photo. Turn off offline mode and try again.',
      );
    }

    if (!hasApiKey) {
      return (
        doctorName: '',
        clinicName: '',
        patientInfo: '',
        clinicalNotes: '',
        overallSummaryBn: '',
        overallSummaryEn: '',
        items: const <RawExtractedMed>[],
        usedLiveVisionApi: false,
        errorMessageBn:
            'AI API কী পাওয়া যায়নি। অনুগ্রহ করে লোকাল কনফিগ যাচাই করুন।',
        errorMessageEn:
            'AI API key is not configured. Please check your local configuration.',
      );
    }

    final mimeType = _detectImageMimeType(imageBytes);

    // 1. Primary: Live Groq Vision (`qwen/qwen3.8-27b`)
    if (hasGroqApiKey) {
      try {
        final dataUrl = 'data:$mimeType;base64,${base64Encode(imageBytes)}';
        final payload = <String, dynamic>{
          'model': AppConstants.groqVisionModel,
          'temperature': 0.2,
          'max_completion_tokens': 2400,
          'messages': [
            {
              'role': 'user',
              'content': [
                {
                  'type': 'text',
                  'text': ClinicalPrompts.prescriptionVisionPrompt,
                },
                {
                  'type': 'image_url',
                  'image_url': {'url': dataUrl},
                },
              ],
            },
          ],
        };

        final response = await http
            .post(
              Uri.parse(AppConstants.groqChatEndpoint),
              headers: {
                'Authorization': 'Bearer $_effectiveGroqKey',
                'Content-Type': 'application/json; charset=utf-8',
              },
              body: utf8.encode(jsonEncode(payload)),
            )
            .timeout(const Duration(seconds: 45));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes))
              as Map<String, dynamic>;
          final choices = decoded['choices'] as List<dynamic>?;
          if (choices != null && choices.isNotEmpty) {
            final msg =
                (choices.first as Map<String, dynamic>)['message']
                    as Map<String, dynamic>?;
            final rawContent = (msg?['content'] as String? ?? '').trim();
            final parsed = _parsePrescriptionJson(rawContent);
            if (parsed != null) {
              return parsed;
            }
          }
        } else {
          debugPrint(
            'SHUCHONA Groq Vision HTTP ${response.statusCode}: ${utf8.decode(response.bodyBytes)}',
          );
        }
      } catch (e) {
        debugPrint('SHUCHONA Groq Vision error: $e');
      }
    }

    // 2. Secondary: Live Gemini Vision (if configured)
    if (hasGeminiApiKey) {
      try {
        final model = GenerativeModel(
          model: AppConstants.geminiModel,
          apiKey: _effectiveGeminiKey,
        );
        final response = await model.generateContent([
          Content.multi([
            TextPart(ClinicalPrompts.prescriptionVisionPrompt),
            DataPart(mimeType, imageBytes),
          ]),
        ]);
        final raw = response.text?.trim() ?? '';
        final parsed = _parsePrescriptionJson(raw);
        if (parsed != null) {
          return parsed;
        }
      } catch (e) {
        debugPrint('SHUCHONA Gemini Vision error: $e');
      }
    }

    return (
      doctorName: '',
      clinicName: '',
      patientInfo: '',
      clinicalNotes: '',
      overallSummaryBn: '',
      overallSummaryEn: '',
      items: const <RawExtractedMed>[],
      usedLiveVisionApi: false,
      errorMessageBn:
          'ছবিটি থেকে ওষুধের নাম পড়া যায়নি। অনুগ্রহ করে ভালো আলোয় প্রেসক্রিপশনের পরিষ্কার ছবি তুলে আবার চেষ্টা করুন।',
      errorMessageEn:
          'Could not read medicines from this image. Please take a clearer, well-lit photo of the prescription and try again.',
    );
  }

  ({
    String doctorName,
    String clinicName,
    String patientInfo,
    String clinicalNotes,
    String overallSummaryBn,
    String overallSummaryEn,
    List<RawExtractedMed> items,
    bool usedLiveVisionApi,
    String? errorMessageBn,
    String? errorMessageEn,
  })? _parsePrescriptionJson(String rawText) {
    final cleaned = rawText.replaceAll(
      RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
      '',
    );
    final jsonStart = cleaned.indexOf('{');
    final jsonEnd = cleaned.lastIndexOf('}');
    if (jsonStart == -1 || jsonEnd <= jsonStart) return null;

    final parsed =
        jsonDecode(cleaned.substring(jsonStart, jsonEnd + 1))
            as Map<String, dynamic>;
    final isRx = parsed['isPrescription'] as bool? ?? true;
    final itemsJson = (parsed['items'] as List<dynamic>? ?? []);

    if (!isRx || itemsJson.isEmpty) {
      return (
        doctorName: '',
        clinicName: '',
        patientInfo: '',
        clinicalNotes: '',
        overallSummaryBn: '',
        overallSummaryEn: '',
        items: const <RawExtractedMed>[],
        usedLiveVisionApi: true,
        errorMessageBn:
            'এই ছবিতে কোনো প্রেসক্রিপশন বা ওষুধের নাম পাওয়া যায়নি। অনুগ্রহ করে প্রেসক্রিপশনের পরিষ্কার ছবি আপলোড করুন।',
        errorMessageEn:
            'No prescription or readable medicine names were found in this photo. Please upload a clear photo of a prescription.',
      );
    }

    final items = itemsJson
        .whereType<Map<String, dynamic>>()
        .map((m) {
          final brand = (m['brandName'] as String? ?? '').trim();
          if (brand.isEmpty) return null;
          return RawExtractedMed(
            brandName: brand,
            genericName: (m['genericName'] as String? ?? '').trim(),
            dosageForm: (m['dosageForm'] as String? ?? 'Tab').trim(),
            strength: (m['strength'] as String? ?? '').trim(),
            scheduleCode: (m['scheduleCode'] as String? ?? '1+0+1').trim(),
            mealInstruction:
                (m['mealInstruction'] as String? ?? 'after_meal').trim(),
            durationDays: (m['durationDays'] as num?)?.toInt() ?? 0,
            durationTextBn: _cleanAiText(m['durationTextBn'] as String? ?? ''),
            durationTextEn: _cleanAiText(m['durationTextEn'] as String? ?? ''),
            basicDescriptionBn:
                _cleanAiText(m['basicDescriptionBn'] as String? ?? ''),
            basicDescriptionEn:
                _cleanAiText(m['basicDescriptionEn'] as String? ?? ''),
            specialInstructionsBn:
                _cleanAiText(m['specialInstructionsBn'] as String? ?? ''),
            specialInstructionsEn:
                _cleanAiText(m['specialInstructionsEn'] as String? ?? ''),
            ocrConfidence: (m['ocrConfidence'] as num?)?.toDouble() ?? 0.88,
          );
        })
        .whereType<RawExtractedMed>()
        .toList();

    if (items.isEmpty) return null;

    return (
      doctorName:
          (parsed['doctorName'] as String? ?? '').trim().isNotEmpty
              ? (parsed['doctorName'] as String).trim()
              : 'Prescription',
      clinicName: (parsed['clinicName'] as String? ?? '').trim(),
      patientInfo: (parsed['patientInfo'] as String? ?? '').trim(),
      clinicalNotes: _cleanAiText(parsed['clinicalNotes'] as String? ?? ''),
      overallSummaryBn:
          _cleanAiText(parsed['overallSummaryBn'] as String? ?? ''),
      overallSummaryEn:
          _cleanAiText(parsed['overallSummaryEn'] as String? ?? ''),
      items: items,
      usedLiveVisionApi: true,
      errorMessageBn: null,
      errorMessageEn: null,
    );
  }

  ({String text, String sourceBadgeBn, String sourceBadgeEn})
      _offlineClinicalRagReply(String query, AppLocale locale) {
    final q = query.toLowerCase();

    // Irregular periods / PCOS
    if (q.contains('মাসিক') ||
        q.contains('অনিয়মিত') ||
        q.contains('period') ||
        q.contains('pcos') ||
        q.contains('পিসিওএস') ||
        q.contains('পিরিয়ড')) {
      return (
        text: locale.isBangla
            ? 'অনিয়মিত মাসিক বা পিসিওএস (PCOS) নিয়ে চিন্তা করা স্বাভাবিক। অনেক নারীর ক্ষেত্রে হরমোনের পরিবর্তন, মানসিক চাপ, ঘুমের অভাব বা ওজনের পরিবর্তনের কারণে মাসিক দেরি হতে পারে।\n\n• প্রতি মাসে মাসিকের তারিখ লিখে রাখুন।\n• প্রতিদিন ২০ মিনিট হাঁটা, পর্যাপ্ত পানি পান এবং অতিরিক্ত চিনি কমানো হরমোনের ভারসাম্য রাখতে সাহায্য করে।\n• যদি ৩ মাসের বেশি মাসিক বন্ধ থাকে, অতিরিক্ত মুখের লোম বা ব্রণ বাড়ে, তবে নিকটস্থ নারী স্বাস্থ্য কেন্দ্র বা গাইনি ডাক্তারের পরামর্শ নিন।'
            : 'Irregular periods are very common and can relate to hormonal shifts (such as PCOS), stress, sleep disruption, or anemia.\n\n• Track your cycle start dates each month.\n• Walking 20 minutes daily, staying hydrated, and reducing excess sugar support hormonal balance.\n• If cycles are regularly >35 days apart or missed for 2+ months, visit a female doctor at your Upazila Health Complex.',
        sourceBadgeBn: 'অফলাইন ক্লিনিক্যাল গাইড • WHO ও DGHS',
        sourceBadgeEn: 'Offline Clinical RAG • WHO & DGHS',
      );
    }

    // Menstrual cramps / pain
    if (q.contains('ব্যথা') ||
        q.contains('তলপেট') ||
        q.contains('cramp') ||
        q.contains('pain')) {
      return (
        text: locale.isBangla
            ? 'মাসিকের সময় হালকা থেকে মাঝারি তলপেটে ব্যথা (ডিসমেনোরিয়া) অনেক নারীরই হয়।\n\n• তলপেটে হালকা গরম সেঁক (হট ওয়াটার ব্যাগ) দিন — এটি পেশীর সংকোচন কমায়।\n• আদা-চা বা কুসুম গরম পানি পান করুন এবং হালকা বিশ্রাম নিন।\n• যদি ব্যথা এত তীব্র হয় যে দৈনন্দিন কাজ করা যায় না বা সাথে অতিরিক্ত রক্তপাত/জ্বর থাকে, তবে অবশ্যই চিকিৎসকের পরামর্শ নিন।'
            : 'Mild to moderate menstrual cramps are common due to natural uterine contractions.\n\n• Apply a warm compress to the lower abdomen to relax muscles.\n• Drink warm water or ginger tea and rest.\n• If pain stops you from daily activities or comes with fever or heavy bleeding, please consult a doctor.',
        sourceBadgeBn: 'অফলাইন ক্লিনিক্যাল গাইড • WHO ও DGHS',
        sourceBadgeEn: 'Offline Clinical RAG • WHO & DGHS',
      );
    }

    // Anemia / weakness / iron / pregnancy nutrition
    if (q.contains('দুর্বল') ||
        q.contains('রক্তশূন্য') ||
        q.contains('আয়রন') ||
        q.contains('গর্ভ') ||
        q.contains('anemia') ||
        q.contains('weak') ||
        q.contains('iron') ||
        q.contains('pregnant')) {
      return (
        text: locale.isBangla
            ? 'ক্লান্তি, মাথা ঘোরা বা দুর্বলতা বাংলাদেশের নারীদের মধ্যে প্রায়ই রক্তশূন্যতার (Anemia) লক্ষণ হতে পারে।\n\n• খাদ্যতালিকায় কচু শাক, পালং শাক, লাল শাক, ডাল, ডিম ও ছোট মাছ রাখুন।\n• আয়রন ট্যাবলেট খাওয়ার সাথে ভিটামিন সি (লেবু বা আমলকি) খেলে শরীরে আয়রন ভালো শোষিত হয়। চা বা কফি আয়রন ট্যাবলেটের ১ ঘণ্টা পর খান।\n• নিকটস্থ কমিউনিটি ক্লিনিক থেকে বিনামূল্যে আয়রন-ফলিক এসিড ট্যাবলেট ও হিমোগ্লোবিন পরীক্ষা করান।'
            : 'Fatigue, dizziness, or pale palms are common signs of iron-deficiency anemia among women and adolescents.\n\n• Include iron-rich local foods: spinach, taro leaves (kochu shak), lentils, eggs, and small fish.\n• Pair iron tablets with lemon/vitamin C and avoid tea/coffee for 1 hour around iron intake.\n• Visit your local Community Clinic for free iron-folic acid tablets and hemoglobin screening.',
        sourceBadgeBn: 'অফলাইন ক্লিনিক্যাল গাইড • DGHS পুষ্টি',
        sourceBadgeEn: 'Offline Clinical RAG • DGHS Nutrition',
      );
    }

    // Breast awareness
    if (q.contains('স্তন') || q.contains('চাকা') || q.contains('breast') || q.contains('lump')) {
      return (
        text: locale.isBangla
            ? 'স্তনে হালকা ব্যথা বা মাসিকের আগে ভারী ভাব হরমোনের কারণে হতে পারে এবং অনেক সময়ই এটি সাধারণ ও নিরাময়যোগ্য।\n\n• প্রতি মাসে মাসিক শেষ হওয়ার ৫–৭ দিন পর নিজেই হালকাভাবে স্তন পরীক্ষা করুন।\n• তবে কোনো শক্ত চাকা, চামড়া কুঁচকে যাওয়া বা বোঁটা থেকে অস্বাভাবিক তরল দেখলে দেরি না করে নারী চিকিৎসকের কাছে যান। প্রাথমিক পর্যায়ে পরীক্ষা করালে সম্পূর্ণ সুস্থ থাকা সম্ভব।'
            : 'Mild cyclic breast tenderness before periods is often a normal hormonal change.\n\n• Perform gentle self-awareness checks 5–7 days after your period ends.\n• If you notice any new firm lump, skin dimpling, or discharge, visit a female doctor promptly — early evaluation brings peace of mind and effective care.',
        sourceBadgeBn: 'অফলাইন ক্লিনিক্যাল গাইড • WHO নারী স্বাস্থ্য',
        sourceBadgeEn: 'Offline Clinical RAG • WHO Women’s Health',
      );
    }

    // Stress, mental wellness, cravings
    if (q.contains('মন খারাপ') ||
        q.contains('দুশ্চিন্তা') ||
        q.contains('কষ্ট') ||
        q.contains('জর্দা') ||
        q.contains('stress') ||
        q.contains('anxious') ||
        q.contains('sad') ||
        q.contains('craving')) {
      return (
        text: locale.isBangla
            ? 'আপনার মনের কথা বলার জন্য ধন্যবাদ — মানসিক চাপ বা মন খারাপ হওয়া খুবই স্বাভাবিক এবং এতে লজ্জার কিছু নেই।\n\n• এখনই ধীরে ধীরে ৪ সেকেন্ড নাক দিয়ে শ্বাস নিন, ৪ সেকেন্ড ধরে রাখুন এবং ৬ সেকেন্ড ধরে মুখ দিয়ে ছেড়ে দিন।\n• জর্দা বা ধূমপানের তাড়না হলে এক গ্লাস ঠান্ডা পানি পান করুন অথবা সূচনার "আমি কষ্টে আছি" বাটনে চাপ দিন।\n• প্রয়োজনে গোপনে ১৬২৬৩ অথবা কান পেতে রই (০১৭৭৯৫৫৪৩৯১)-এ কথা বলতে পারেন।'
            : 'Thank you for opening up — feeling stressed, anxious, or battling a craving is completely human and nothing to feel ashamed of.\n\n• Try 4-4-6 breathing right now: inhale 4 seconds, hold 4 seconds, exhale slowly for 6 seconds.\n• Tap SHUCHONA’s "I’m Struggling" SOS button anytime for guided audio breathing.\n• Confidential counselors are ready to listen at 16263 or Kaan Pete Roi (01779554391).',
        sourceBadgeBn: 'অফলাইন মানসিক স্বাস্থ্য গাইড • WHO',
        sourceBadgeEn: 'Offline Mental Wellness • WHO mhGAP',
      );
    }

    // Default helpful response
    return (
      text: locale.isBangla
          ? 'সূচনা আপনার কথা শুনেছে। আমি আপনাকে নারী স্বাস্থ্য (মাসিক, পিসিওএস, স্তন সচেতনতা), হাতে লেখা প্রেসক্রিপশন পড়া ও ওষুধের দাম যাচাই, সুস্থ অভ্যাস গড়া এবং জরুরি রক্ত ও ক্লিনিক খুঁজে পেতে সাহায্য করতে পারি।\n\n• আপনার নির্দিষ্ট কোনো লক্ষণ থাকলে সহজ বাংলায় বলুন বা লিখুন।\n• জরুরি কোনো সমস্যায় দেরি না করে ১৬২৬৩ নম্বরে কল করুন অথবা নিকটস্থ উপজেলা স্বাস্থ্য কমপ্লেক্সে যোগাযোগ করুন।'
          : 'SHUCHONA hears you clearly. I can help guide you on women’s health (cycles, PCOS, breast awareness), decoding handwritten prescriptions with PrescribeSafe BD, building healthy habits, emotional support, and finding nearby Upazila clinics or blood donors.\n\n• Share your specific symptoms in simple Bangla or English.\n• For any urgent medical concern, call 16263 or visit your nearest Upazila Health Complex.',
      sourceBadgeBn: 'সূচনা অফলাইন স্বাস্থ্য সহায়ক • WHO/DGHS',
      sourceBadgeEn: 'SHUCHONA Offline Clinical RAG • WHO/DGHS',
    );
  }
}
