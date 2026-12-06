import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/localization/app_locale.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/core/seed_data/red_flag_rules.dart';
import 'package:uuid/uuid.dart';

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.textEn,
    this.sourceBadgeBn,
    this.sourceBadgeEn,
    this.redFlagMatch,
  });

  final String id;
  final bool isUser;
  final String text;
  final String? textEn;
  final DateTime timestamp;
  final String? sourceBadgeBn;
  final String? sourceBadgeEn;
  final RedFlagMatch? redFlagMatch;

  String localizedText(AppLocale locale) =>
      locale.isEnglish && textEn != null ? textEn! : text;
}

class ChatbotState {
  const ChatbotState({
    required this.messages,
    this.isThinking = false,
  });

  final List<ChatMessage> messages;
  final bool isThinking;

  ChatbotState copyWith({
    List<ChatMessage>? messages,
    bool? isThinking,
  }) {
    return ChatbotState(
      messages: messages ?? this.messages,
      isThinking: isThinking ?? this.isThinking,
    );
  }
}

class ChatbotNotifier extends StateNotifier<ChatbotState> {
  ChatbotNotifier(this._ref, this._userId)
      : super(ChatbotState(messages: _loadInitial(_userId)));

  final Ref _ref;
  final String _userId;
  final _uuid = const Uuid();
  List<ChatMessage>? _savedPersonalMessages;

  static List<ChatMessage> _loadInitial(String userId) {
    final base = [_defaultWelcomeMessage()];
    if (userId.isEmpty) return base;
    final saved = HiveStorageService.instance
        .read<List<dynamic>>(AppConstants.boxChats, 'chats_$userId');
    if (saved == null || saved.isEmpty) return base;
    for (final raw in saved) {
      if (raw is! Map) continue;
      base.add(
        ChatMessage(
          id: (raw['id'] as String? ?? 'msg_${base.length}'),
          isUser: raw['isUser'] == true,
          text: (raw['text'] as String? ?? ''),
          timestamp: DateTime.tryParse(raw['timestamp'] as String? ?? '') ??
              DateTime.now(),
          sourceBadgeBn: raw['sourceBadgeBn'] as String?,
          sourceBadgeEn: raw['sourceBadgeEn'] as String?,
        ),
      );
    }
    return base;
  }

  Future<void> _persistPersonalMessages() async {
    if (_userId.isEmpty || _ref.read(shgGuestModeProvider)) return;
    final toSave = state.messages
        .where(
          (m) =>
              m.id != 'welcome_msg' &&
              m.sourceBadgeEn != 'Zero-Trace Guest Session',
        )
        .toList();
    final trimmed =
        toSave.length > 40 ? toSave.sublist(toSave.length - 40) : toSave;
    await HiveStorageService.instance.write(
      AppConstants.boxChats,
      'chats_$_userId',
      trimmed
          .map(
            (m) => {
              'id': m.id,
              'isUser': m.isUser,
              'text': m.text,
              'timestamp': m.timestamp.toIso8601String(),
              'sourceBadgeBn': m.sourceBadgeBn,
              'sourceBadgeEn': m.sourceBadgeEn,
            },
          )
          .toList(),
    );
  }

  static ChatMessage _defaultWelcomeMessage() => ChatMessage(
        id: 'welcome_msg',
        isUser: false,
        text:
            'আসসালামু আলাইকুম! আমি সূচনা — আপনার স্বাস্থ্য ও মানসিক প্রশান্তির বন্ধুর মতো AI সাথী। যেকোনো শারীরিক লক্ষণ, স্বাস্থ্য সমস্যা বা মানসিক চাপ নিয়ে মন খুলে লিখুন বা মাইকে বলুন।',
        textEn:
            'Hello! I am SHUCHONA — here to help like a caring friend for your health, symptoms, and mental stress. Type or speak freely in Bangla or English.',
        timestamp: DateTime.now(),
        sourceBadgeBn: 'সূচনা AI • স্বাস্থ্য ও মানসিক সহায়ক',
        sourceBadgeEn: 'SHUCHONA AI • Health & Support Companion',
      );

  /// Enters SHG Facilitator Guest Mode: stashes personal thread safely and starts
  /// a fresh zero-trace guest thread.
  void resetForGuestMode(AppLocale locale) {
    _savedPersonalMessages ??= List<ChatMessage>.from(state.messages);
    state = ChatbotState(
      messages: [
        ChatMessage(
          id: _uuid.v4(),
          isUser: false,
          text:
              'স্বনির্ভর দল (SHG) অতিথি সেশন শুরু হয়েছে। এই কথোপকথন আপনার ব্যক্তিগত অ্যাকাউন্টে সংরক্ষণ হবে না। নির্ভয়ে প্রশ্ন করুন।',
          textEn:
              'SHG Facilitator Guest session started. Nothing from this conversation will be saved to your personal logs. Ask freely.',
          timestamp: DateTime.now(),
          sourceBadgeBn: 'জিরো-ট্রেস অতিথি সেশন',
          sourceBadgeEn: 'Zero-Trace Guest Session',
        ),
      ],
    );
  }

  /// Exits SHG Facilitator Guest Mode: permanently discards guest conversation
  /// and restores the facilitator's personal thread untouched.
  void restorePersonalSession() {
    final restored = _savedPersonalMessages;
    _savedPersonalMessages = null;
    state = ChatbotState(
      messages: restored != null && restored.isNotEmpty
          ? restored
          : [_defaultWelcomeMessage()],
    );
  }

  /// Starts a fresh chat thread (clears prior symptom context).
  void clearConversation() {
    state = ChatbotState(messages: [_defaultWelcomeMessage()]);
    _persistPersonalMessages();
  }

  /// Sends a user query through Tier 1 Red-Flag Gatekeeper FIRST,
  /// then Tier 2 Live Groq / Gemini Multi-Turn AI (with offline RAG fallback).
  Future<ChatMessage> sendMessage(String rawInput) async {
    final text = rawInput.trim();
    final locale = _ref.read(localeProvider);
    final isGuest = _ref.read(shgGuestModeProvider);
    final syncState = _ref.read(offlineSyncProvider);

    // Capture prior conversation turns BEFORE appending this message
    // (skip static welcome/guest banner so the LLM sees clean user/assistant turns)
    final priorHistory = state.messages
        .where(
          (m) =>
              m.id != 'welcome_msg' &&
              m.sourceBadgeEn != 'Zero-Trace Guest Session',
        )
        .map(
          (m) => ChatTurn(
            isUser: m.isUser,
            content: m.localizedText(locale),
          ),
        )
        .toList();

    final userMsg = ChatMessage(
      id: _uuid.v4(),
      isUser: true,
      text: text,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      messages: [...state.messages, userMsg],
      isThinking: true,
    );

    // TIER 1: Deterministic On-Device Red-Flag Gatekeeper BEFORE any LLM API call
    final redFlag = RedFlagEngine.evaluate(text);
    if (redFlag != null) {
      final urgentReply = ChatMessage(
        id: _uuid.v4(),
        isUser: false,
        text:
            '${redFlag.urgentTitleBn}\n\n${redFlag.actionStepsBn.map((e) => "• $e").join("\n")}',
        textEn:
            '${redFlag.urgentTitleEn}\n\n${redFlag.actionStepsEn.map((e) => "• $e").join("\n")}',
        timestamp: DateTime.now(),
        sourceBadgeBn: 'টিয়ার ১: জরুরি রেড-ফ্ল্যাগ সুরক্ষা',
        sourceBadgeEn: 'Tier 1: Deterministic Red-Flag Gatekeeper',
        redFlagMatch: redFlag,
      );

      state = state.copyWith(
        messages: [...state.messages, urgentReply],
        isThinking: false,
      );
      return urgentReply;
    }

    // TIER 2: Live Groq/Gemini Multi-Turn AI (unless user toggled simulated offline)
    final reply = await GeminiAiService.instance.generateHealthGuidance(
      userQuery: text,
      locale: locale,
      isOnline: !syncState.simulatedOffline,
      history: priorHistory,
    );

    final assistantMsg = ChatMessage(
      id: _uuid.v4(),
      isUser: false,
      text: reply.text,
      timestamp: DateTime.now(),
      sourceBadgeBn: reply.sourceBadgeBn,
      sourceBadgeEn: reply.sourceBadgeEn,
    );

    state = state.copyWith(
      messages: [...state.messages, assistantMsg],
      isThinking: false,
    );

    // Persist locally per user (for AI Habit Suggestions) + sync to Google Sheets
    if (!isGuest) {
      await _persistPersonalMessages();
      final userId = _ref.read(userSessionProvider).userId;
      if (userId.isNotEmpty) {
        GoogleSheetsDbService.instance.saveChatTurn(
          userId: userId,
          userMessage: text,
          aiReply: reply.text,
        );
      }
    }

    return assistantMsg;
  }
}

final chatbotProvider =
    StateNotifierProvider<ChatbotNotifier, ChatbotState>((ref) {
  final userId = ref.watch(userSessionProvider.select((s) => s.userId));
  return ChatbotNotifier(ref, userId);
});
