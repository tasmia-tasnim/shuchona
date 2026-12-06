import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/core/seed_data/habits_seed.dart';
import 'package:uuid/uuid.dart';

/// Dynamic per-user Habit Tracker (starts empty — zero dummy pre-filled habits!).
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

  Future<void> toggleHabitToday(String id) async {
    state = [
      for (final h in state)
        if (h.id == id)
          h.copyWith(
            completedToday: !h.completedToday,
            streakDays: !h.completedToday
                ? h.streakDays + 1
                : (h.streakDays - 1).clamp(0, 999),
            weeklyHistory: [
              ...h.weeklyHistory.take(6),
              !h.completedToday,
            ],
          )
        else
          h,
    ];
    await _persist();
  }

  Future<void> addCustomHabit({
    required String titleBn,
    required String titleEn,
    required String emoji,
    required HabitKind kind,
  }) async {
    final newHabit = HabitItem(
      id: _uuid.v4(),
      titleBn: titleBn,
      titleEn: titleEn,
      subtitleBn: kind == HabitKind.buildHealthy
          ? 'নিজের গড়া সুস্থ অভ্যাস'
          : 'ক্ষতিকর অভ্যাস ত্যাগের লক্ষ্য',
      subtitleEn: kind == HabitKind.buildHealthy
          ? 'Personal healthy routine'
          : 'Harmful habit quit goal',
      emoji: emoji,
      kind: kind,
      streakDays: 0,
      completedToday: false,
      reminderTime: '09:00',
      weeklyHistory: const [false, false, false, false, false, false, false],
    );
    state = [...state, newHabit];
    await _persist();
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
