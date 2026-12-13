import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/location/location_picker_sheet.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/tts_stt/tts_listen_button.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/progress_ring.dart';
import 'package:shuchona/core/widgets/responsive_cards.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';
import 'package:shuchona/features/habit_tracker/habit_tracker_provider.dart';
import 'package:shuchona/features/mental_wellness/mental_wellness_provider.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_provider.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';

/// Home Dashboard Hub with dynamic user metrics, AI Chat hero,
/// Craving/Stress SOS, Prescription Scanner, Habit Tracker, Mental Wellness,
/// and Find Care & Reminders.
class HomeDashboardScreen extends ConsumerStatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  ConsumerState<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends ConsumerState<HomeDashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        promptSetAddressOnLaunchIfNeeded(context, ref);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final isGuest = ref.watch(shgGuestModeProvider);
    final sync = ref.watch(offlineSyncProvider);
    final session = ref.watch(userSessionProvider);
    final habits = ref.watch(habitTrackerProvider);
    final mood = ref.watch(mentalWellnessProvider);
    final nudge = ref.watch(personalizedGuidanceProvider);
    final s = AppStrings(locale);

    final completedCount = habits.where((h) => h.completedToday).length;
    final habitProgress = habits.isEmpty ? 0.0 : completedCount / habits.length;
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

    final displayName = session.fullName.isNotEmpty
        ? session.fullName
        : session.displayIdentifier;

    final upazilaLabel = session.hasSetLocation
        ? session.address
        : (s.isBn
              ? (AppConstants.upazilaBanglaNames[session.upazila] ??
                    session.upazila)
              : session.upazila);

    final greetingSpeech = s.tr(
      'আসসালামু আলাইকুম $displayName। সূচনা আপনার পাশে আছে। যেকোনো স্বাস্থ্য সমস্যা, মানসিক চাপ বা প্রেসক্রিপশন বুঝতে নিচের কার্ডে চাপ দিন।',
      'Hello $displayName. SHUCHONA is here to help. Tap below to chat with SHUCHONA about any symptoms or stress, check a prescription, or track your daily habits.',
    );

    final gutter = ((MediaQuery.sizeOf(context).width - 880) / 2).clamp(
      16.0,
      double.infinity,
    );

    return Scaffold(
      appBar: ShuchonaAppBar(title: s.tr('সূচনা', 'SHUCHONA')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 20),
        children: [
          // FOODPANDA-STYLE ADDRESS / LOCATION BAR AT TOP OF DASHBOARD
          AccessibleCard(
            onTap: () => showFoodpandaLocationPicker(context, ref),
            backgroundColor: isDark
                ? AppColors.darkCardElevated
                : Colors.white,
            borderColor: session.hasSetLocation
                ? primary.withValues(alpha: 0.35)
                : AppColors.alertCrimson.withValues(alpha: 0.45),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: (session.hasSetLocation
                            ? primary
                            : AppColors.alertCrimson)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.location_on_rounded,
                    color: session.hasSetLocation
                        ? primary
                        : AppColors.alertCrimson,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.tr('আপনার বর্তমান ঠিকানা', 'Your Location'),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        session.hasSetLocation
                            ? session.address
                            : s.tr(
                                'ঠিকানা সেট করা নেই · সেট করতে ট্যাপ করুন',
                                'Address not set · Tap to set your location',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: primary,
                  size: 26,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // HERO CTA: "SHUCHONA is here to help" / "Chat with SHUCHONA"
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [const Color(0xFF0F2940), const Color(0xFF0A1B2E)]
                    : [const Color(0xFF0D6E6E), const Color(0xFF0A5454)],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.22),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.tr('সূচনা আপনার পাশে আছে', 'SHUCHONA is here to help'),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  s.tr(
                    'যেকোনো স্বাস্থ্য লক্ষণ, মানসিক চাপ বা মনের কথা বন্ধুর মতো চ্যাট করুন বা বলে শুনান।',
                    'Chat or speak freely about any health symptoms, mental stress, or support — like talking to a caring friend.',
                  ),
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primaryTealDark,
                    minimumSize: const Size.fromHeight(54),
                  ),
                  onPressed: () => context.push('/chatbot'),
                  icon: const Icon(Icons.chat_bubble_rounded),
                  label: Text(
                    s.tr('সূচনার সাথে চ্যাট করুন', 'Chat with SHUCHONA'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Craving & Stress SOS Button
          Material(
            color: isDark ? AppColors.darkAlertBg : AppColors.alertCrimsonDark,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/craving-sos'),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.alertCrimson.withValues(alpha: 0.8),
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.spa_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.strugglingCta,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.strugglingSubtitle,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_ios_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Section Title
          Text(
            s.tr('কী সাহায্য চান?', 'What do you need help with?'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),

          // Core Module Cards (Women's Health, Blood Help, Group Progress & NGO Reports removed)
          ResponsiveCards(
            children: [
              _ServiceCard(
                icon: Icons.document_scanner_rounded,
                accent: primary,
                title: s.tr('প্রেসক্রিপশন দেখুন', 'Check a prescription'),
                subtitle: s.tr(
                  'ছবি তুলে ওষুধের পরিচিতি ও নিয়ম জানুন',
                  'Upload a photo to understand your medicines',
                ),
                onTap: () => context.go('/prescribe-safe'),
              ),
              _ServiceCard(
                icon: Icons.check_circle_rounded,
                accent: AppColors.secondaryEmerald,
                title: s.tr('দৈনিক অভ্যাস', 'Habit Tracker'),
                subtitle: s.tr(
                  'আপনার নিজের সুস্থ অভ্যাস গড়ে তুলুন',
                  'Create and track your daily habits',
                ),
                onTap: () => context.go('/habits'),
              ),
              _ServiceCard(
                icon: Icons.self_improvement_rounded,
                accent: AppColors.indigoSoft,
                title: s.tr('মানসিক স্বাস্থ্য', 'Mental Wellness'),
                subtitle: s.tr(
                  'আজকের মুড লিখুন ও মানসিক প্রশান্তির টিপ পড়ুন',
                  'Log how you feel and read calm wellness tips',
                ),
                onTap: () => context.go('/wellness'),
              ),
              _ServiceCard(
                icon: Icons.local_hospital_rounded,
                accent: AppColors.skyAccent,
                title: s.tr(
                  'হাসপাতাল ও ওষুধের সময়',
                  'Find care & set reminders',
                ),
                subtitle: s.tr(
                  'ক্লিনিক খুঁজুন, ওষুধের সময় ঠিক করুন',
                  'Find a clinic or set a medicine reminder',
                ),
                onTap: () => context.push('/care'),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Status Row: Offline Sync Pill + Guest Mode Toggle
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => ref
                    .read(offlineSyncProvider.notifier)
                    .toggleSimulatedOffline(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: sync.effectivelyOnline
                        ? (isDark
                              ? AppColors.darkEmeraldBg
                              : AppColors.secondaryEmeraldLight)
                        : (isDark
                              ? AppColors.darkCautionBg
                              : AppColors.cautionAmberLight),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: sync.effectivelyOnline
                          ? AppColors.secondaryEmerald.withValues(alpha: 0.5)
                          : AppColors.cautionAmber.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        sync.isSyncing
                            ? Icons.sync_rounded
                            : (sync.effectivelyOnline
                                  ? Icons.cloud_done_rounded
                                  : Icons.offline_pin_rounded),
                        size: 16,
                        color: sync.effectivelyOnline
                            ? AppColors.secondaryEmerald
                            : AppColors.cautionAmber,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          sync.isSyncing
                              ? s.syncingNow
                              : (sync.effectivelyOnline
                                    ? s.onlineSynced
                                    : s.offlineSaved),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: sync.effectivelyOnline
                                    ? (isDark
                                          ? const Color(0xFF6EE7B7)
                                          : AppColors.secondaryEmeraldDark)
                                    : (isDark
                                          ? const Color(0xFFFCD34D)
                                          : AppColors.cautionAmberDark),
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () {
                  final next = !isGuest;
                  ref.read(shgGuestModeProvider.notifier).state = next;
                  if (next) {
                    ref
                        .read(chatbotProvider.notifier)
                        .resetForGuestMode(locale);
                    ref.read(prescribeSafeProvider.notifier).clearResult();
                  } else {
                    ref.read(chatbotProvider.notifier).restorePersonalSession();
                    ref.read(prescribeSafeProvider.notifier).clearResult();
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isGuest
                        ? AppColors.cautionAmberDark
                        : (isDark
                              ? AppColors.darkCardElevated
                              : AppColors.lightCard),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isGuest
                          ? AppColors.cautionAmber
                          : (isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isGuest
                            ? Icons.visibility_off_rounded
                            : Icons.shield_outlined,
                        size: 16,
                        color: isGuest ? Colors.white : primary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          isGuest
                              ? s.tr('অতিথি মোড চালু', 'Guest mode on')
                              : s.tr('অতিথি মোড', 'Guest mode'),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: isGuest
                                    ? Colors.white
                                    : Theme.of(context).colorScheme.onSurface,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Dynamic Personal Snapshot Card (Zero Dummy Data!)
          AccessibleCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Center(
                        child: Text(
                          displayName.isNotEmpty
                              ? displayName.substring(0, 1).toUpperCase()
                              : '🪷',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.tr(
                              'স্বাগতম, $displayName',
                              'Welcome, $displayName',
                            ),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(
                                Icons.location_on_outlined,
                                size: 15,
                                color: primary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  upazilaLabel,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    TtsListenButton(
                      textToSpeak: greetingSpeech,
                      compact: true,
                      tag: 'home_greeting',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ProgressRing(
                      progress: habitProgress,
                      centerText:
                          '${s.formatDigits((habitProgress * 100).round().toString())}%',
                      subtitle: s.tr('অভ্যাস', 'Habits'),
                      size: 74,
                      color: AppColors.secondaryEmerald,
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 300),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MiniMetricRow(
                            icon: Icons.document_scanner_rounded,
                            color: primary,
                            label: s.tr('প্রেসক্রিপশন স্ক্যান', 'Prescriptions scanned'),
                            value: s.formatDigits(
                              session.prescriptionsScannedCount.toString(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          _MiniMetricRow(
                            icon: Icons.savings_rounded,
                            color: AppColors.secondaryEmerald,
                            label: s.tr('ওষুধে সাশ্রয়', 'Medicine savings'),
                            value: s.formatTaka(session.cumulativeBdtSaved),
                          ),
                          const SizedBox(height: 8),
                          _MiniMetricRow(
                            icon: Icons.mood_rounded,
                            color: AppColors.indigoSoft,
                            label: s.tr('আজকের মন', 'Today Mood'),
                            value: _moodEmoji(mood.todayMoodScore, s),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Context-Aware Personalized Guidance Card
          AccessibleCard(
            backgroundColor: isDark
                ? AppColors.darkTealBg
                : AppColors.primaryTealLight,
            borderColor: primary.withValues(alpha: 0.35),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(nudge.emoji, style: const TextStyle(fontSize: 26)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SeverityBadge(
                            label: s.tr(
                              'আপনার জন্য পরামর্শ',
                              'Guidance for you',
                            ),
                            tone: BadgeTone.clinicalTeal,
                            icon: Icons.auto_awesome_rounded,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.tr(nudge.titleBn, nudge.titleEn),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  s.tr(nudge.bodyBn, nudge.bodyEn),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          if (nudge.actionRoute == '/prescribe-safe' ||
                              nudge.actionRoute == '/habits' ||
                              nudge.actionRoute == '/wellness') {
                            context.go(nudge.actionRoute);
                          } else {
                            context.push(nudge.actionRoute);
                          }
                        },
                        child: Text(
                          s.tr(nudge.actionLabelBn, nudge.actionLabelEn),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TtsListenButton(
                      textToSpeak:
                          '${s.tr(nudge.titleBn, nudge.titleEn)}। ${s.tr(nudge.bodyBn, nudge.bodyEn)}',
                      compact: true,
                      tag: 'home_nudge',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  String _moodEmoji(int score, AppStrings s) {
    return switch (score) {
      1 => '😞',
      2 => '😟',
      3 => '😐',
      4 => '🙂',
      5 => '😊',
      _ => s.tr('এখনো দেওয়া হয়নি', 'Not logged'),
    };
  }
}

class _MiniMetricRow extends StatelessWidget {
  const _MiniMetricRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AccessibleCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                size: 26,
                color: theme.brightness == Brightness.dark
                    ? theme.colorScheme.onSurface
                    : accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(subtitle, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}
