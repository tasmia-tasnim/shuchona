import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/seed_data/habits_seed.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/tts_stt/tts_listen_button.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/progress_ring.dart';
import 'package:shuchona/core/widgets/responsive_cards.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';
import 'package:shuchona/features/habit_tracker/habit_tracker_provider.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';

/// Module 8: Dynamic AI-Assisted Habit Tracker & Streak Engine.
/// - Suggests personalized habits from the user's real SHUCHONA AI chats (via Groq API)
/// - Lets users manually create or delete any habit
/// - Maintains real calendar-date streaks (breaks only if missed 2 days in a row)
class HabitTrackerScreen extends ConsumerStatefulWidget {
  const HabitTrackerScreen({super.key, this.showBackButton = true});

  final bool showBackButton;

  @override
  ConsumerState<HabitTrackerScreen> createState() => _HabitTrackerScreenState();
}

class _HabitTrackerScreenState extends ConsumerState<HabitTrackerScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(aiHabitSuggestionsProvider.notifier).refreshIfNeeded();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Auto-refresh AI habit suggestions whenever the user finishes a new AI chat
    // (critical because MainShellScaffold keeps tabs mounted in an IndexedStack).
    ref.listen<ChatbotState>(chatbotProvider, (prev, next) {
      final hasUser = next.messages.any((m) => m.isUser);
      final changed =
          (prev?.messages.length ?? 0) != next.messages.length ||
              ((prev?.isThinking ?? false) && !next.isThinking);
      if (hasUser && changed && !next.isThinking) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(aiHabitSuggestionsProvider.notifier).refreshIfNeeded();
          }
        });
      }
    });

    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final habits = ref.watch(habitTrackerProvider);
    final aiState = ref.watch(aiHabitSuggestionsProvider);
    final chatMessages = ref.watch(chatbotProvider).messages;
    final hasUserChats = chatMessages.any((m) => m.isUser);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

    final healthy = habits
        .where((h) => h.kind == HabitKind.buildHealthy)
        .toList();
    final quitHabits = habits
        .where((h) => h.kind == HabitKind.quitHarmful)
        .toList();

    final doneCount = habits.where((h) => h.completedToday).length;
    final ratio = habits.isEmpty ? 0.0 : doneCount / habits.length;
    final longestStreak = habits.fold<int>(
      0,
      (best, h) => h.streakDays > best ? h.streakDays : best,
    );

    final summarySpeech = habits.isEmpty
        ? s.tr(
            'এখনো কোনো অভ্যাস শুরু করা হয়নি। সূচনার সাথে চ্যাট করে AI সাজেশন নিন অথবা নিচের বাটনে চাপ দিয়ে নিজের অভ্যাস তৈরি করুন।',
            'No habits started yet. Chat with SHUCHONA to get personalized AI habit suggestions, or tap Add Habit to create your own.',
          )
        : s.tr(
            'আজ আপনি মোট ${s.formatDigits(habits.length.toString())}টি অভ্যাসের মধ্যে ${s.formatDigits(doneCount.toString())}টি সম্পন্ন করেছেন। আপনার সর্বোচ্চ ধারাবাহিকতা ${s.formatDigits(longestStreak.toString())} দিন। মনে রাখবেন, পরপর ২ দিন মিস হলে স্ট্রিক ভেঙে যাবে।',
            'Today you completed $doneCount out of ${habits.length} habits. Your best streak is $longestStreak days. Remember, streaks break only if you miss 2 days in a row.',
          );

    final gutter = ((MediaQuery.sizeOf(context).width - 880) / 2).clamp(
      16.0,
      double.infinity,
    );

    return Scaffold(
      appBar: ShuchonaAppBar(
        title: s.tr('অভ্যাস ও স্ট্রিক ট্র্যাকার', 'Habit & Streak Tracker'),
        showBackButton: widget.showBackButton,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddHabitDialog(context, ref, s),
        backgroundColor: primary,
        foregroundColor: isDark ? AppColors.darkCanvas : Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(s.tr('নতুন অভ্যাস', 'Add Habit')),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 100),
        children: [
          // 1. Progress Summary Header
          AccessibleCard(
            backgroundColor: isDark
                ? AppColors.darkEmeraldBg
                : AppColors.secondaryEmeraldLight,
            borderColor: AppColors.secondaryEmerald.withValues(alpha: 0.45),
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Row(
                  children: [
                    ProgressRing(
                      progress: ratio,
                      centerText:
                          '${s.formatDigits(doneCount.toString())}/${s.formatDigits(habits.length.toString())}',
                      subtitle: s.tr('আজ', 'Today'),
                      size: 80,
                      color: AppColors.secondaryEmerald,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SeverityBadge(
                            label: s.tr(
                              '২ দিন পরপর মিস করলে স্ট্রিক ভাঙে',
                              'Breaks after 2 missed days in a row',
                            ),
                            tone: BadgeTone.emeraldSafe,
                            icon: Icons.local_fire_department_rounded,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.tr(
                              'সর্বোচ্চ স্ট্রিক: ${s.formatDigits(longestStreak.toString())} দিন 🔥',
                              'Best Streak: $longestStreak Days 🔥',
                            ),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.tr(
                              '১ দিন মিস হলেও স্ট্রিক টিকে থাকবে — পরপর ২ দিন মিস হলে নতুন করে শুরু হবে।',
                              'Missing 1 day keeps your streak alive; missing 2 consecutive days resets it.',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TtsListenButton(
                    textToSpeak: summarySpeech,
                    compact: true,
                    tag: 'habit_summary',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // 2. AI HABIT SUGGESTIONS BASED ON USER'S CHATS (Groq API)
          _AiSuggestionsSection(
            aiState: aiState,
            hasUserChats: hasUserChats,
            s: s,
            primary: primary,
            isDark: isDark,
            onRefresh: () => ref
                .read(aiHabitSuggestionsProvider.notifier)
                .generateSuggestions(),
            onConfigureApiKey: () => _showGroqKeyDialog(context, ref, s),
            onAccept: (suggestion) async {
              await ref
                  .read(habitTrackerProvider.notifier)
                  .startSuggestedHabit(suggestion);
              ref
                  .read(aiHabitSuggestionsProvider.notifier)
                  .dismissSuggestion(suggestion.id);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: AppColors.secondaryEmeraldDark,
                  content: Text(
                    s.tr(
                      '"${suggestion.titleBn}" অভ্যাসটি শুরু হয়েছে!',
                      'Started habit "${suggestion.titleEn}"!',
                    ),
                  ),
                ),
              );
            },
            onDismiss: (id) => ref
                .read(aiHabitSuggestionsProvider.notifier)
                .dismissSuggestion(id),
            onOpenChat: () => context.push('/chatbot'),
          ),
          const SizedBox(height: 20),

          // 3. Active User Habits (or Empty State)
          if (habits.isEmpty) ...[
            AccessibleCard(
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  const Icon(
                    Icons.eco_rounded,
                    size: 48,
                    color: AppColors.secondaryEmerald,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.tr(
                      'এখনো কোনো অভ্যাস শুরু করা হয়নি',
                      'No active habits yet',
                    ),
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.tr(
                      'উপরের AI সাজেশন থেকে যেকোনো অভ্যাস শুরু করুন অথবা নিজের মতো করে নতুন অভ্যাস যোগ করুন।',
                      'Start an AI-suggested habit above or create your own custom daily habit.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => _showAddHabitDialog(context, ref, s),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(
                      s.tr('নিজে অভ্যাস যোগ করুন', 'Create a Habit Manually'),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            if (healthy.isNotEmpty) ...[
              Text(
                s.tr('🌱 সুস্থ অভ্যাস গড়ে তুলুন', '🌱 Build Healthy Habits'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              _HabitGrid(
                items: healthy,
                s: s,
                accent: AppColors.secondaryEmerald,
                onToggle: (id) =>
                    ref.read(habitTrackerProvider.notifier).toggleHabitToday(id),
                onDelete: (item) => _deleteHabit(context, ref, item, s),
              ),
              const SizedBox(height: 20),
            ],
            if (quitHabits.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.tr(
                        '🛡️ ক্ষতিকর অভ্যাস ত্যাগ করুন',
                        '🛡️ Quit Harmful Habits',
                      ),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.push('/craving-sos'),
                    icon: const Icon(
                      Icons.spa_rounded,
                      color: AppColors.alertCrimson,
                      size: 18,
                    ),
                    label: Text(
                      s.tr('তাড়না SOS', 'Craving SOS'),
                      style: const TextStyle(
                        color: AppColors.alertCrimson,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _HabitGrid(
                items: quitHabits,
                s: s,
                accent: primary,
                onToggle: (id) =>
                    ref.read(habitTrackerProvider.notifier).toggleHabitToday(id),
                onDelete: (item) => _deleteHabit(context, ref, item, s),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _deleteHabit(
    BuildContext context,
    WidgetRef ref,
    HabitItem item,
    AppStrings s,
  ) async {
    await ref.read(habitTrackerProvider.notifier).removeHabit(item.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.tr(
            '"${item.titleBn}" অভ্যাসটি মুছে ফেলা হয়েছে।',
            'Deleted habit "${item.titleEn}".',
          ),
        ),
      ),
    );
  }

  Future<void> _showAddHabitDialog(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) async {
    final titleCtrl = TextEditingController();
    var selectedKind = HabitKind.buildHealthy;
    var selectedEmoji = '🌿';
    final emojis = ['🌿', '💧', '🥗', '🧘‍♀️', '🚶‍♀️', '😴', '📵', '🍵'];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.tr('নতুন অভ্যাস যোগ করুন', 'Add a New Daily Habit'),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      selected: selectedKind == HabitKind.buildHealthy,
                      label: Center(
                        child: Text(s.tr('সুস্থ অভ্যাস', 'Build Healthy')),
                      ),
                      onSelected: (_) => setModalState(
                        () => selectedKind = HabitKind.buildHealthy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      selected: selectedKind == HabitKind.quitHarmful,
                      label: Center(
                        child: Text(s.tr('ক্ষতিকর ত্যাগ', 'Quit Harmful')),
                      ),
                      onSelected: (_) => setModalState(
                        () => selectedKind = HabitKind.quitHarmful,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                  labelText: s.tr('অভ্যাসের নাম লিখুন', 'Habit Name'),
                  hintText: s.tr(
                    'যেমন: প্রতিদিন ৮ গ্লাস পানি পান করা',
                    'e.g. Drink 8 glasses of water daily',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: emojis
                    .map(
                      (e) => ChoiceChip(
                        selected: selectedEmoji == e,
                        label: Text(e, style: const TextStyle(fontSize: 20)),
                        onSelected: (_) =>
                            setModalState(() => selectedEmoji = e),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  final text = titleCtrl.text.trim();
                  if (text.isEmpty) return;
                  ref
                      .read(habitTrackerProvider.notifier)
                      .addCustomHabit(
                        titleBn: text,
                        titleEn: text,
                        emoji: selectedEmoji,
                        kind: selectedKind,
                      );
                  Navigator.of(ctx).pop();
                },
                child: Text(s.tr('অভ্যাস শুরু করুন', 'Start Habit')),
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
  }

  Future<void> _showGroqKeyDialog(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) async {
    await GeminiAiService.instance.loadLocalApiKeys();
    if (!context.mounted) return;
    final keyCtrl = TextEditingController();
    final currentMask = GeminiAiService.instance.maskedGroqKey;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          s.tr('Groq AI API কী সেট করুন', 'Configure Groq AI API Key'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.tr(
                'সূচনার সাথে চ্যাট এবং আপনার চ্যাট থেকে স্বয়ংক্রিয় অভ্যাস সাজেশন তৈরি করতে একটি সক্রিয় Groq API কী (gsk_...) প্রয়োজন।\n\nবর্তমান অবস্থা: $currentMask',
                'SHUCHONA uses the Groq API (https://api.groq.com) for chat and personalized AI habit suggestions.\n\nCurrent key: $currentMask',
              ),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyCtrl,
              decoration: InputDecoration(
                labelText: s.tr('নতুন Groq API কী (gsk_...)', 'New Groq API Key (gsk_...)'),
                hintText: 'gsk_...',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.tr('বাতিল', 'Cancel')),
          ),
          FilledButton(
            onPressed: () async {
              final clean = keyCtrl.text.trim();
              if (clean.isEmpty) return;
              await GeminiAiService.instance.setGroqApiKey(clean);
              if (ctx.mounted) Navigator.of(ctx).pop();
              await ref
                  .read(aiHabitSuggestionsProvider.notifier)
                  .generateSuggestions();
            },
            child: Text(s.tr('সংরক্ষণ ও রিফ্রেশ', 'Save & Refresh')),
          ),
        ],
      ),
    );
    keyCtrl.dispose();
  }
}

class _AiSuggestionsSection extends StatelessWidget {
  const _AiSuggestionsSection({
    required this.aiState,
    required this.hasUserChats,
    required this.s,
    required this.primary,
    required this.isDark,
    required this.onRefresh,
    required this.onConfigureApiKey,
    required this.onAccept,
    required this.onDismiss,
    required this.onOpenChat,
  });

  final AiHabitSuggestionsState aiState;
  final bool hasUserChats;
  final AppStrings s;
  final Color primary;
  final bool isDark;
  final VoidCallback onRefresh;
  final VoidCallback onConfigureApiKey;
  final void Function(SuggestedHabit suggestion) onAccept;
  final void Function(String id) onDismiss;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    return AccessibleCard(
      backgroundColor: isDark
          ? AppColors.darkTealBg
          : AppColors.primaryTealLight.withValues(alpha: 0.75),
      borderColor: primary.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.tr(
                    'আপনার চ্যাট অনুযায়ী AI অভ্যাস সাজেশন',
                    'AI Habit Suggestions From Your Chats',
                  ),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                tooltip: s.tr('Groq API কী সেট করুন', 'Configure Groq API key'),
                onPressed: aiState.isLoading ? null : onConfigureApiKey,
                icon: const Icon(Icons.vpn_key_outlined, size: 20),
              ),
              if (hasUserChats)
                IconButton(
                  tooltip: s.tr('নতুন সাজেশন নিন', 'Refresh AI suggestions'),
                  onPressed: aiState.isLoading ? null : onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (!hasUserChats) ...[
            Text(
              s.tr(
                'আপনার স্বাস্থ্য লক্ষণ বা মানসিক চাপ নিয়ে সূচনার সাথে চ্যাট করুন — আপনার কথোপকথন বুঝে AI এখানে উপযোগী দৈনিক অভ্যাস সাজেস্ট করবে।',
                'Chat with SHUCHONA about your symptoms or stress — AI will dynamically suggest tailored daily habits here based on your conversations.',
              ),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onOpenChat,
              icon: const Icon(Icons.chat_bubble_rounded, size: 18),
              label: Text(
                s.tr('সূচনার সাথে চ্যাট করুন', 'Chat with SHUCHONA'),
              ),
            ),
          ] else if (aiState.isLoading) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    s.tr(
                      'আপনার চ্যাট বিশ্লেষণ করে AI উপযোগী অভ্যাস তৈরি করছে...',
                      'AI is reading your chats to suggest personalized health habits...',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ] else if (aiState.errorEn != null) ...[
            Text(
              s.tr(aiState.errorBn ?? '', aiState.errorEn ?? ''),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(s.tr('আবার চেষ্টা করুন', 'Try Again')),
                ),
                if (aiState.isKeyProblem)
                  FilledButton.icon(
                    onPressed: onConfigureApiKey,
                    icon: const Icon(Icons.vpn_key_rounded, size: 18),
                    label: Text(s.tr('API কী সেট করুন', 'Set API Key')),
                  ),
              ],
            ),
          ] else if (aiState.suggestions.isEmpty) ...[
            Text(
              s.tr(
                'আপনার সাম্প্রতিক চ্যাট থেকে নতুন AI অভ্যাস সাজেশন দেখতে নিচের বাটনে চাপ দিন।',
                'Tap below to generate fresh AI habit ideas from your latest chats.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(
                s.tr('AI অভ্যাস সাজেশন তৈরি করুন', 'Generate AI Habit Suggestions'),
              ),
            ),
          ] else ...[
            Text(
              s.tr(
                'যেকোনো একটিতে "+ শুরু করুন" চাপলেই আপনার অভ্যাস ও স্ট্রিক চালু হয়ে যাবে:',
                'Tap "+ Start" on any suggestion to begin tracking it and building your streak:',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            ...aiState.suggestions.map((sug) {
              final title = s.tr(sug.titleBn, sug.titleEn);
              final reason = s.tr(sug.reasonBn, sug.reasonEn);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sug.emoji, style: const TextStyle(fontSize: 26)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              if (reason.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  reason,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: s.tr('বাদ দিন', 'Dismiss'),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => onDismiss(sug.id),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.secondaryEmeraldDark,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(56, 38),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                          ),
                          onPressed: () => onAccept(sug),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(s.tr('শুরু করুন', 'Start Habit')),
                        ),
                        const SizedBox(width: 8),
                        TtsListenButton(
                          textToSpeak: '$title। $reason',
                          compact: true,
                          tag: 'sug_${sug.id}',
                          labelOverride: s.tr('শুনুন', 'Listen'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _HabitGrid extends StatelessWidget {
  const _HabitGrid({
    required this.items,
    required this.s,
    required this.accent,
    required this.onToggle,
    required this.onDelete,
  });

  final List<HabitItem> items;
  final AppStrings s;
  final Color accent;
  final void Function(String id) onToggle;
  final void Function(HabitItem item) onDelete;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ResponsiveCards(
      children: items.map((item) {
        final title = s.tr(item.titleBn, item.titleEn);
        final sub = s.tr(item.subtitleBn, item.subtitleEn);
        final done = item.completedToday;

        return AccessibleCard(
          onTap: () => onToggle(item.id),
          backgroundColor: done
              ? (isDark
                    ? AppColors.darkEmeraldBg
                    : AppColors.secondaryEmeraldLight)
              : null,
          borderColor: done
              ? AppColors.secondaryEmerald
              : (item.missedOneDayWarning ? AppColors.cautionAmber : null),
          borderWidth: done || item.missedOneDayWarning ? 2 : 1,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(item.emoji, style: const TextStyle(fontSize: 30)),
                      if (item.aiSuggested) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '✨ AI',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  AnimatedScale(
                    scale: done ? 1.08 : 1.0,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: done
                            ? AppColors.secondaryEmerald
                            : accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '🔥 ${s.formatDigits(item.streakDays.toString())} ${s.tr("দিন", "d")}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: done ? AppColors.darkCanvas : accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(sub, style: Theme.of(context).textTheme.bodySmall),
              ],
              if (item.missedOneDayWarning) ...[
                const SizedBox(height: 6),
                Text(
                  s.tr(
                    '⚠️ গতকাল মিস হয়েছে — আজ করলে স্ট্রিক টিকে থাকবে!',
                    '⚠️ Missed yesterday — check in today to keep your streak!',
                  ),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.cautionAmberDark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ] else if (item.streakBroken) ...[
                const SizedBox(height: 6),
                Text(
                  s.tr(
                    '২ দিন পরপর মিস হওয়ায় স্ট্রিক রিসেট হয়েছে — আজ থেকে আবার শুরু করুন!',
                    'Missed 2 days in a row — tap today to start a fresh streak!',
                  ),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.alertCrimson,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              // Last 7 days visual check-in dots
              Row(
                children: item.weeklyHistory.map((checked) {
                  return Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: checked
                          ? AppColors.secondaryEmerald
                          : Theme.of(
                              context,
                            ).colorScheme.outline.withValues(alpha: 0.3),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        done
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: done
                            ? AppColors.secondaryEmerald
                            : Theme.of(context).colorScheme.outline,
                        size: 24,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        done
                            ? s.tr('সম্পন্ন', 'Done')
                            : s.tr('ট্যাপ করুন', 'Check in'),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: done ? AppColors.secondaryEmerald : null,
                        ),
                      ),
                    ],
                  ),
                  TtsListenButton(
                    textToSpeak:
                        '$title। $sub। ${s.tr("বর্তমান স্ট্রিক ${s.formatDigits(item.streakDays.toString())} দিন।", "Current streak: ${item.streakDays} days.")}',
                    compact: true,
                    tag: 'habit_${item.id}',
                  ),
                  IconButton(
                    tooltip: s.tr('অভ্যাস মুছুন', 'Delete habit'),
                    onPressed: () => onDelete(item),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
