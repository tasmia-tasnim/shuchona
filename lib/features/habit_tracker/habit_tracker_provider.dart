import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/core/seed_data/habits_seed.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';
import 'package:uuid/uuid.dart';

/// Dynamic per-user Habit Tracker with real calendar-date streaks
/// (streak is maintained across a single missed day and breaks after 2 days missed in a row).
class HabitTrackerNotifier extends StateNotifier<List<HabitItem>> {
  HabitTrackerNotifier(this._ref, this._userId) : super(_loadInitial(_userId));

  final Ref _ref;
  final String _userId;
  final _uuid = const Uuid();

  String get _storageKey =>
      _userId.isEmpty ? 'habit_list_guest' : 'habit_list_$_userId';

  static List<HabitItem> _loadInitial(String userId) {
    if (userId.isEmpty) return const [];
    final saved = HiveStorageService.instance
        .read<List<dynamic>>(AppConstants.boxHabits, 'habit_list_$userId');
    if (saved != null && saved.isNotEmpty) {
      return saved
          .whereType<Map<dynamic, dynamic>>()
          .map(HabitItem.fromMap)
          .map((h) => h.withRecalculatedStreak())
          .toList();
    }
    return const [];
  }

  Future<void> _persist() async {
    if (_ref.read(shgGuestModeProvider) || _userId.isEmpty) return;
    final serialized = state.map((h) => h.toMap()).toList();
    await HiveStorageService.instance.write(
      AppConstants.boxHabits,
      _storageKey,
      serialized,
    );
    await GoogleSheetsDbService.instance.syncHabits(_userId, serialized);
  }

  /// Toggles today's real date (`YYYY-MM-DD`) in `completedDates` and recalculates
  /// the exact streak under the 2-consecutive-missed-days break rule.
  Future<void> toggleHabitToday(String id, {DateTime? nowOverride}) async {
    final today = nowOverride ?? DateTime.now();
    final todayIso = HabitStreakCalculator.toIsoDate(today);

    state = [
      for (final h in state)
        if (h.id == id) _toggleDateForHabit(h, todayIso, today) else h,
    ];
    await _persist();
  }

  HabitItem _toggleDateForHabit(
    HabitItem h,
    String todayIso,
    DateTime today,
  ) {
    final dates = List<String>.from(h.completedDates);
    if (dates.contains(todayIso)) {
      dates.removeWhere((d) => d == todayIso);
    } else {
      dates.add(todayIso);
    }
    return h
        .copyWith(completedDates: dates)
        .withRecalculatedStreak(today: today);
  }

  Future<void> addCustomHabit({
    required String titleBn,
    required String titleEn,
    required String emoji,
    required HabitKind kind,
    String? subtitleBn,
    String? subtitleEn,
    bool aiSuggested = false,
  }) async {
    final todayIso = HabitStreakCalculator.toIsoDate(DateTime.now());
    final newHabit = HabitItem(
      id: _uuid.v4(),
      titleBn: titleBn,
      titleEn: titleEn,
      subtitleBn: subtitleBn ??
          (kind == HabitKind.buildHealthy
              ? 'নিজের গড়া সুস্থ অভ্যাস'
              : 'ক্ষতিকর অভ্যাস ত্যাগের লক্ষ্য'),
      subtitleEn: subtitleEn ??
          (kind == HabitKind.buildHealthy
              ? 'Personal healthy routine'
              : 'Harmful habit quit goal'),
      emoji: emoji,
      kind: kind,
      streakDays: 0,
      completedToday: false,
      reminderTime: '09:00',
      weeklyHistory: const [false, false, false, false, false, false, false],
      completedDates: const [],
      createdAtIso: todayIso,
      aiSuggested: aiSuggested,
    ).withRecalculatedStreak();

    state = [newHabit, ...state];
    await _persist();
  }

  /// Starts an AI-suggested habit directly from the user's chat recommendations.
  Future<void> startSuggestedHabit(SuggestedHabit suggestion) async {
    await addCustomHabit(
      titleBn: suggestion.titleBn,
      titleEn: suggestion.titleEn,
      subtitleBn: suggestion.reasonBn,
      subtitleEn: suggestion.reasonEn,
      emoji: suggestion.emoji,
      kind: suggestion.isQuitHabit
          ? HabitKind.quitHarmful
          : HabitKind.buildHealthy,
      aiSuggested: true,
    );
  }

  Future<void> removeHabit(String id) async {
    state = state.where((h) => h.id != id).toList();
    await _persist();
  }

  double get todayCompletionRatio {
    if (state.isEmpty) return 0;
    final done = state.where((h) => h.completedToday).length;
    return done / state.length;
  }
}

final habitTrackerProvider =
    StateNotifierProvider<HabitTrackerNotifier, List<HabitItem>>((ref) {
  final userId = ref.watch(userSessionProvider.select((s) => s.userId));
  return HabitTrackerNotifier(ref, userId);
});

/// State for dynamic Groq AI Habit Suggestions derived from the user's real AI chats.
class AiHabitSuggestionsState {
  const AiHabitSuggestionsState({
    this.isLoading = false,
    this.suggestions = const [],
    this.lastAnalyzedMessageCount = 0,
    this.errorCode,
    this.errorBn,
    this.errorEn,
  });

  final bool isLoading;
  final List<SuggestedHabit> suggestions;
  final int lastAnalyzedMessageCount;
  final String? errorCode;
  final String? errorBn;
  final String? errorEn;

  bool get isKeyProblem =>
      errorCode == 'invalid_key' || errorCode == 'missing_key';

  AiHabitSuggestionsState copyWith({
    bool? isLoading,
    List<SuggestedHabit>? suggestions,
    int? lastAnalyzedMessageCount,
    String? errorCode,
    String? errorBn,
    String? errorEn,
    bool clearError = false,
  }) {
    return AiHabitSuggestionsState(
      isLoading: isLoading ?? this.isLoading,
      suggestions: suggestions ?? this.suggestions,
      lastAnalyzedMessageCount:
          lastAnalyzedMessageCount ?? this.lastAnalyzedMessageCount,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      errorBn: clearError ? null : (errorBn ?? this.errorBn),
      errorEn: clearError ? null : (errorEn ?? this.errorEn),
    );
  }
}

class AiHabitSuggestionsNotifier extends StateNotifier<AiHabitSuggestionsState> {
  AiHabitSuggestionsNotifier(this._ref)
      : super(const AiHabitSuggestionsState());

  final Ref _ref;

  List<ChatTurn> _extractUserChatTurns() {
    final locale = _ref.read(localeProvider);
    final messages = _ref.read(chatbotProvider).messages;
    return messages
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
  }

  bool get hasChatHistory => _extractUserChatTurns().any((t) => t.isUser);

  /// Auto-generates suggestions when the user opens Habit Tracker or finishes new chats.
  Future<void> refreshIfNeeded() async {
    final turns = _extractUserChatTurns();
    final userCount = turns.where((t) => t.isUser).length;
    if (userCount == 0 || state.isLoading) return;
    if (userCount == state.lastAnalyzedMessageCount &&
        (state.suggestions.isNotEmpty || state.errorCode != null)) {
      return;
    }
    await generateSuggestions();
  }

  Future<void> generateSuggestions() async {
    final turns = _extractUserChatTurns();
    final userCount = turns.where((t) => t.isUser).length;
    if (userCount == 0) {
      state = const AiHabitSuggestionsState();
      return;
    }

    final allowNetwork = !_ref.read(offlineSyncProvider).simulatedOffline;
    if (!allowNetwork) {
      state = state.copyWith(
        isLoading: false,
        lastAnalyzedMessageCount: userCount,
        errorCode: 'offline',
        errorBn: 'AI অভ্যাস সাজেশন পেতে ইন্টারনেট সংযোগ চালু করুন।',
        errorEn: 'Turn on internet connection to get AI habit suggestions.',
      );
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    final existingTitles = _ref
        .read(habitTrackerProvider)
        .map((h) => '${h.titleEn} (${h.titleBn})')
        .toList();

    final result = await GeminiAiService.instance.suggestHabitsFromChats(
      recentChats: turns,
      existingHabitTitles: existingTitles,
      isOnline: allowNetwork,
    );

    if (!mounted) return;
    if (result.habits.isEmpty) {
      final code = result.errorCode ?? 'api_error';
      final (errBn, errEn) = switch (code) {
        'missing_key' => (
            'Groq API কী সেট করা নেই। নিচের বাটনে চাপ দিয়ে আপনার Groq API কী দিন।',
            'Groq API key is not configured. Tap "Set API Key" below to connect your Groq API.',
          ),
        'invalid_key' => (
            'Groq API কী-টি বাতিল বা মেয়াদোত্তীর্ণ (401 Invalid API Key)। নিচের বাটনে চাপ দিয়ে নতুন Groq API কী সেট করুন।',
            'Your Groq API key was rejected or expired (401 Invalid API Key). Tap "Set API Key" below to enter a fresh Groq key.',
          ),
        'rate_limit' => (
            'Groq API-তে এখন অতিরিক্ত অনুরোধের চাপ রয়েছে। কয়েক সেকেন্ড পর আবার রিফ্রেশ করুন।',
            'Groq API rate limit reached briefly. Please tap Try Again in a few seconds.',
          ),
        _ => (
            'এখন AI সাজেশন তৈরি করা যায়নি। ইন্টারনেট যাচাই করে আবার চেষ্টা করুন।',
            'Could not generate AI suggestions right now. Please check your connection and tap Try Again.',
          ),
      };
      state = state.copyWith(
        isLoading: false,
        lastAnalyzedMessageCount: userCount,
        errorCode: code,
        errorBn: errBn,
        errorEn: errEn,
      );
      return;
    }

    state = state.copyWith(
      isLoading: false,
      suggestions: result.habits,
      lastAnalyzedMessageCount: userCount,
      clearError: true,
    );
  }

  void dismissSuggestion(String id) {
    state = state.copyWith(
      suggestions: state.suggestions.where((s) => s.id != id).toList(),
    );
  }
}

final aiHabitSuggestionsProvider = StateNotifierProvider<
    AiHabitSuggestionsNotifier, AiHabitSuggestionsState>((ref) {
  // Recreate cleanly when user switches accounts
  ref.watch(userSessionProvider.select((s) => s.userId));
  return AiHabitSuggestionsNotifier(ref);
});
