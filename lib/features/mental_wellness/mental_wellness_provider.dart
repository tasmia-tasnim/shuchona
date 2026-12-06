import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/core/seed_data/habits_seed.dart';
import 'package:shuchona/features/habit_tracker/habit_tracker_provider.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_provider.dart';

class MentalWellnessState {
  const MentalWellnessState({
    required this.sevenDayMoods,
    required this.todayMoodScore,
    required this.dailyTipIndex,
  });

  final List<MoodLogEntry> sevenDayMoods;
  final int todayMoodScore; // 0 = not logged yet today, 1..5 = logged
  final int dailyTipIndex;

  MentalWellnessState copyWith({
    List<MoodLogEntry>? sevenDayMoods,
    int? todayMoodScore,
    int? dailyTipIndex,
  }) {
    return MentalWellnessState(
      sevenDayMoods: sevenDayMoods ?? this.sevenDayMoods,
      todayMoodScore: todayMoodScore ?? this.todayMoodScore,
      dailyTipIndex: dailyTipIndex ?? this.dailyTipIndex,
    );
  }
}

/// Dynamic per-user Mood & Wellness tracker (starts empty — zero dummy 7-day data!).
class MentalWellnessNotifier extends StateNotifier<MentalWellnessState> {
  MentalWellnessNotifier(this._ref, this._userId)
      : super(_loadInitial(_userId));

  final Ref _ref;
  final String _userId;

  static String _todayIso() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static (String bn, String en) _weekdayLabels(DateTime date) {
    return switch (date.weekday) {
      DateTime.monday => ('সোম', 'Mon'),
      DateTime.tuesday => ('মঙ্গল', 'Tue'),
      DateTime.wednesday => ('বুধ', 'Wed'),
      DateTime.thursday => ('বৃহ', 'Thu'),
      DateTime.friday => ('শুক্র', 'Fri'),
      DateTime.saturday => ('শনি', 'Sat'),
      _ => ('রবি', 'Sun'),
    };
  }

  static MentalWellnessState _loadInitial(String userId) {
    if (userId.isEmpty) {
      return MentalWellnessState(
        sevenDayMoods: const [],
        todayMoodScore: 0,
        dailyTipIndex: DateTime.now().day % 4,
      );
    }

    final saved = HiveStorageService.instance
        .read<List<dynamic>>(AppConstants.boxMoods, 'mood_logs_$userId');
    final moods = saved != null
        ? saved
            .whereType<Map<dynamic, dynamic>>()
            .map(MoodLogEntry.fromMap)
            .toList()
        : <MoodLogEntry>[];

    final today = _todayIso();
    final todayEntry = moods.where((m) => m.note == today).toList();

    return MentalWellnessState(
      sevenDayMoods: moods,
      todayMoodScore: todayEntry.isNotEmpty ? todayEntry.last.score : 0,
      dailyTipIndex: DateTime.now().day % 4,
    );
  }

  Future<void> setTodayMood(int score) async {
    final habits = _ref.read(habitTrackerProvider);
    final ratio = habits.isEmpty
        ? 0.0
        : habits.where((h) => h.completedToday).length / habits.length;

    final today = _todayIso();
    final (dayBn, dayEn) = _weekdayLabels(DateTime.now());
    final updatedList = [...state.sevenDayMoods];

    final existingIdx = updatedList.indexWhere((m) => m.note == today);
    final entry = MoodLogEntry(
      dayLabelBn: dayBn,
      dayLabelEn: dayEn,
      score: score,
      habitCompletionRate: ratio,
      note: today,
    );

    if (existingIdx >= 0) {
      updatedList[existingIdx] = entry;
    } else {
      updatedList.add(entry);
    }

    final trimmed = updatedList.length > 7
        ? updatedList.sublist(updatedList.length - 7)
        : updatedList;

    state = state.copyWith(
      sevenDayMoods: trimmed,
      todayMoodScore: score,
    );

    if (!_ref.read(shgGuestModeProvider) && _userId.isNotEmpty) {
      final serialized = trimmed.map((m) => m.toMap()).toList();
      await HiveStorageService.instance.write(
        AppConstants.boxMoods,
        'mood_logs_$_userId',
        serialized,
      );
      await GoogleSheetsDbService.instance.syncMoods(_userId, serialized);
    }
  }

  void nextDailyTip() {
    state = state.copyWith(dailyTipIndex: (state.dailyTipIndex + 1) % 4);
  }
}

final mentalWellnessProvider =
    StateNotifierProvider<MentalWellnessNotifier, MentalWellnessState>((ref) {
  final userId = ref.watch(userSessionProvider.select((s) => s.userId));
  return MentalWellnessNotifier(ref, userId);
});

/// Combines logged moods with today's live habit completion ratio.
final liveSevenDayMoodsProvider = Provider<List<MoodLogEntry>>((ref) {
  final wellness = ref.watch(mentalWellnessProvider);
  final habits = ref.watch(habitTrackerProvider);
  if (wellness.sevenDayMoods.isEmpty) return const [];

  final liveRatio = habits.isEmpty
      ? 0.0
      : habits.where((h) => h.completedToday).length / habits.length;

  final list = [...wellness.sevenDayMoods];
  list[list.length - 1] = list.last.copyWith(habitCompletionRate: liveRatio);
  return list;
});

/// Context-Aware Personalized Guidance Engine.
class PersonalizedNudge {
  const PersonalizedNudge({
    required this.titleBn,
    required this.titleEn,
    required this.bodyBn,
    required this.bodyEn,
    required this.actionRoute,
    required this.actionLabelBn,
    required this.actionLabelEn,
    required this.emoji,
  });

  final String titleBn;
  final String titleEn;
  final String bodyBn;
  final String bodyEn;
  final String actionRoute;
  final String actionLabelBn;
  final String actionLabelEn;
  final String emoji;
}

String _toBnDigits(Object value) {
  const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  const bn = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  var out = value.toString();
  for (var i = 0; i < 10; i++) {
    out = out.replaceAll(en[i], bn[i]);
  }
  return out;
}

final personalizedGuidanceProvider = Provider<PersonalizedNudge>((ref) {
  final mood = ref.watch(mentalWellnessProvider);
  final habits = ref.watch(habitTrackerProvider);
  final rx = ref.watch(prescribeSafeProvider);

  // Priority 1: Recent low mood dip (logged as 1 or 2)
  if (mood.todayMoodScore > 0 && mood.todayMoodScore <= 2) {
    return const PersonalizedNudge(
      titleBn: 'আজ মন কিছুটা ভারী — সূচনা আপনার পাশে আছে',
      titleEn: 'Noticed a Dip in Mood Today — Take a Gentle Pause',
      bodyBn:
          'আপনার আজকের মুড চেক-ইন অনুযায়ী মন কিছুটা খারাপ। ২ মিনিটের ৪-৪-৬ শ্বাস-প্রশ্বাস অনুশীলন করুন বা বন্ধুর মতো সূচনার সাথে কথা বলুন।',
      bodyEn:
          'Your mood check-in shows today feels heavy. Try a 2-minute guided 4-4-6 breathing session or chat freely with SHUCHONA.',
      actionRoute: '/craving-sos',
      actionLabelBn: 'শ্বাস-প্রশ্বাস শুরু করুন',
      actionLabelEn: 'Start Guided Breathing',
      emoji: '💙',
    );
  }

  // Priority 2: Active prescription has DDI alerts
  final activeRx = rx.currentResult;
  if (activeRx != null && activeRx.ddiAlerts.isNotEmpty) {
    return PersonalizedNudge(
      titleBn:
          'প্রেসক্রিপশন সতর্কতা: ${_toBnDigits(activeRx.ddiAlerts.length)}টি ওষুধ বিক্রিয়া যাচাই করুন',
      titleEn:
          'Prescription Notice: Review ${activeRx.ddiAlerts.length} Medication Safety Alert(s)',
      bodyBn:
          'আপনার সাম্প্রতিক স্ক্যান করা প্রেসক্রিপশনে গুরুত্বপূর্ণ ওষুধ সতর্কতা পাওয়া গেছে।',
      bodyEn:
          'Your recent prescription scan flagged important medication safety alerts.',
      actionRoute: '/prescribe-safe',
      actionLabelBn: 'প্রেসক্রিপশন দেখুন',
      actionLabelEn: 'Review Prescription',
      emoji: '💊',
    );
  }

  // Priority 3: Missed habit today
  final missedHabits = habits.where((h) => !h.completedToday).toList();
  if (missedHabits.isNotEmpty) {
    final firstMissed = missedHabits.first;
    return PersonalizedNudge(
      titleBn: 'আজকের বাকি অভ্যাস: ${firstMissed.titleBn}',
      titleEn: 'Keep Your Streak Alive: ${firstMissed.titleEn}',
      bodyBn:
          'আজকের "${firstMissed.titleBn}" অভ্যাসটি সম্পন্ন করে নিজের যত্ন নিন।',
      bodyEn:
          'Check in "${firstMissed.titleEn}" today to stay on track with your routine.',
      actionRoute: '/habits',
      actionLabelBn: 'অভ্যাস চেক-ইন করুন',
      actionLabelEn: 'Check In Habit',
      emoji: firstMissed.emoji,
    );
  }

  // Priority 4: Fresh user or all habits completed -> invite to chat with SHUCHONA
  if (habits.isEmpty) {
    return const PersonalizedNudge(
      titleBn: 'সূচনা আপনার পাশে আছে',
      titleEn: 'SHUCHONA is here to help',
      bodyBn:
          'যেকোনো স্বাস্থ্য লক্ষণ, মানসিক চাপ বা দৈনিক সুস্থ অভ্যাস শুরু করতে সূচনার সাথে কথা বলুন।',
      bodyEn:
          'Share any health symptoms, talk through stress like a friend, or start tracking your own daily habits.',
      actionRoute: '/chatbot',
      actionLabelBn: 'সূচনার সাথে চ্যাট করুন',
      actionLabelEn: 'Chat with SHUCHONA',
      emoji: '🪷',
    );
  }

  return const PersonalizedNudge(
    titleBn: 'দারুণ ধারাবাহিকতা! আজ সব অভ্যাস সম্পন্ন',
    titleEn: 'Amazing Consistency! All Habits Completed Today',
    bodyBn:
        'আপনি আজকের সবগুলো অভ্যাস সম্পন্ন করেছেন। এভাবেই প্রতিদিন নিজের যত্ন নিন।',
    bodyEn:
        'You completed all of your habits today. Keep taking great care of yourself!',
    actionRoute: '/habits',
    actionLabelBn: 'অভ্যাসগুলো দেখুন',
    actionLabelEn: 'View Habits',
    emoji: '🌿',
  );
});
