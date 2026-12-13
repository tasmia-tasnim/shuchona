import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/location/location_picker_sheet.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';
import 'package:shuchona/features/habit_tracker/habit_tracker_provider.dart';
import 'package:shuchona/features/mental_wellness/mental_wellness_provider.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Account & Profile Tab:
/// - Shows user identity, saved location/address (Foodpanda-style editable)
/// - Google Sheets Database connector + 1-tap Sync All User Data (login, mood,
///   chats, habits, reminders, prescriptions)
/// - Groq AI API Key configuration, Language, Contrast & Sign Out
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key, this.showBackButton = false});

  final bool showBackButton;

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _isSyncingAll = false;

  Future<void> _syncAllToSheets(AppStrings s) async {
    final session = ref.read(userSessionProvider);
    if (!GoogleSheetsDbService.instance.isGoogleSheetsConnected) {
      await _showSheetsConnectorDialog(s);
      return;
    }

    setState(() => _isSyncingAll = true);
    final habits = ref.read(habitTrackerProvider).map((h) => h.toMap()).toList();
    final moods =
        ref.read(mentalWellnessProvider).sevenDayMoods.map((m) => m.toMap()).toList();
    final reminders = ref.read(remindersProvider).map((r) => r.toMap()).toList();

    final ok = await GoogleSheetsDbService.instance.syncAllUserData(
      userId: session.userId,
      fullName: session.fullName,
      identifier: session.displayIdentifier,
      upazila: session.upazila,
      address: session.address,
      latitude: session.latitude,
      longitude: session.longitude,
      cumulativeBdtSaved: session.cumulativeBdtSaved,
      prescriptionsScannedCount: session.prescriptionsScannedCount,
      habits: habits,
      moods: moods,
      reminders: reminders,
    );

    if (!mounted) return;
    setState(() => _isSyncingAll = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor:
            ok ? AppColors.secondaryEmeraldDark : AppColors.alertCrimsonDark,
        content: Text(
          ok
              ? s.tr(
                  'আপনার সব তথ্য (অ্যাকাউন্ট, ঠিকানা, মানসিক স্বাস্থ্য, অভ্যাস ও রিমাইন্ডার) Google Sheet-এ সিঙ্ক হয়েছে!',
                  'All your data (profile, address, mental health, habits & reminders) synced to Google Sheets!',
                )
              : s.tr(
                  'Google Sheet-এ সিঙ্ক করা যায়নি। ইন্টারনেট ও Apps Script URL যাচাই করুন।',
                  'Could not sync to Google Sheets. Check your internet and Apps Script URL.',
                ),
        ),
      ),
    );
  }

  Future<void> _showSheetsConnectorDialog(AppStrings s) async {
    await GoogleSheetsDbService.instance.loadConfig();
    if (!mounted) return;
    final ctrl = TextEditingController(
      text: GoogleSheetsDbService.instance.webAppUrl,
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          s.tr('Google Sheets ডাটাবেজ সংযোগ', 'Connect Google Sheets Database'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.tr(
                'আপনার Google Sheet (${AppConstants.googleSheetId}) থেকে Apps Script Web App URL (https://script.google.com/.../exec) পেস্ট করুন।',
                'Paste your deployed Apps Script Web App URL (https://script.google.com/.../exec) for your Google Sheet (${AppConstants.googleSheetId}).',
              ),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Apps Script Web App URL',
                hintText: 'https://script.google.com/macros/s/.../exec',
                border: OutlineInputBorder(),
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
              await GoogleSheetsDbService.instance.setWebAppUrl(ctrl.text.trim());
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
            },
            child: Text(s.tr('সংরক্ষণ করুন', 'Save URL')),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showGroqKeyDialog(AppStrings s) async {
    await GeminiAiService.instance.loadLocalApiKeys();
    if (!mounted) return;
    final ctrl = TextEditingController();
    final currentMask = GeminiAiService.instance.maskedGroqKey;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.tr('Groq AI API কী', 'Configure Groq AI API Key')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.tr(
                'বর্তমান কী: $currentMask\nনতুন Groq API কী (gsk_...) এখানে পেস্ট করতে পারেন।',
                'Current key: $currentMask\nPaste a Groq API key (gsk_...) below.',
              ),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Groq API Key',
                hintText: 'gsk_...',
                border: OutlineInputBorder(),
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
              if (ctrl.text.trim().isNotEmpty) {
                await GeminiAiService.instance.setGroqApiKey(ctrl.text.trim());
              }
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
            },
            child: Text(s.tr('সংরক্ষণ করুন', 'Save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final session = ref.watch(userSessionProvider);
    final habits = ref.watch(habitTrackerProvider);
    final moods = ref.watch(mentalWellnessProvider).sevenDayMoods;
    final chatCount = ref
        .watch(chatbotProvider)
        .messages
        .where((m) => m.isUser)
        .length;
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;
    final sheetsConnected =
        GoogleSheetsDbService.instance.isGoogleSheetsConnected;

    final displayName = session.fullName.isNotEmpty
        ? session.fullName
        : session.displayIdentifier;
    final gutter = ((MediaQuery.sizeOf(context).width - 780) / 2).clamp(
      16.0,
      double.infinity,
    );

    return Scaffold(
      appBar: ShuchonaAppBar(
        title: s.tr('আমার অ্যাকাউন্ট', 'My Account'),
        showBackButton: widget.showBackButton,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 100),
        children: [
          // 1. User Profile Header Card
          AccessibleCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: primary.withValues(alpha: 0.16),
                  child: Text(
                    displayName.isNotEmpty
                        ? displayName.substring(0, 1).toUpperCase()
                        : '🪷',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        session.displayIdentifier,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      SeverityBadge(
                        label: sheetsConnected
                            ? s.tr('Google Sheets সংযুক্ত', 'Google Sheets Connected')
                            : s.tr('লোকাল ডিভাইস সংরক্ষণ', 'Saved on Device'),
                        tone: sheetsConnected
                            ? BadgeTone.emeraldSafe
                            : BadgeTone.clinicalTeal,
                        icon: sheetsConnected
                            ? Icons.cloud_done_rounded
                            : Icons.smartphone_rounded,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Saved Address / Location Card (Foodpanda-style editable)
          AccessibleCard(
            onTap: () => showFoodpandaLocationPicker(context, ref),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.alertCrimson.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.location_on_rounded,
                    color: AppColors.alertCrimson,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.tr('আমার ঠিকানা / লোকেশন', 'Saved Address / Location'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        session.hasSetLocation
                            ? session.address
                            : s.tr(
                                'এখনো ঠিকানা সেট করা হয়নি — সেট করতে ট্যাপ করুন',
                                'Address not set yet — tap to pick on map',
                              ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => showFoodpandaLocationPicker(context, ref),
                  child: Text(
                    session.hasSetLocation
                        ? s.tr('পরিবর্তন', 'Edit')
                        : s.tr('সেট করুন', 'Set'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. Stored Personal Data Summary
          AccessibleCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.tr('সংরক্ষিত ব্যক্তিগত তথ্য', 'Your Stored Health Data'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SeverityBadge(
                      label: s.tr(
                        'চ্যাট: ${s.formatDigits(chatCount.toString())}টি',
                        'Chats: $chatCount',
                      ),
                      tone: BadgeTone.clinicalTeal,
                      icon: Icons.chat_bubble_outline_rounded,
                    ),
                    SeverityBadge(
                      label: s.tr(
                        'অভ্যাস: ${s.formatDigits(habits.length.toString())}টি',
                        'Habits: ${habits.length}',
                      ),
                      tone: BadgeTone.emeraldSafe,
                      icon: Icons.check_circle_outline_rounded,
                    ),
                    SeverityBadge(
                      label: s.tr(
                        'মুড লগ: ${s.formatDigits(moods.length.toString())} দিন',
                        'Mood Logs: ${moods.length}d',
                      ),
                      tone: BadgeTone.neutral,
                      icon: Icons.mood_rounded,
                    ),
                    SeverityBadge(
                      label: s.tr(
                        'প্রেসক্রিপশন: ${s.formatDigits(session.prescriptionsScannedCount.toString())}টি',
                        'Rx Scans: ${session.prescriptionsScannedCount}',
                      ),
                      tone: BadgeTone.amberCaution,
                      icon: Icons.document_scanner_outlined,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. Google Sheets Database Card
          AccessibleCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.table_chart_rounded, color: primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.tr('Google Sheets ডাটাবেজ', 'Google Sheets Database'),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  s.tr(
                    'লগইন, ঠিকানা, মানসিক স্বাস্থ্য, চ্যাট, অভ্যাস ও রিমাইন্ডার সব তথ্য আপনার Google Sheet-এ সংরক্ষিত থাকে।',
                    'Stores your login profile, address, mental health moods, chats, habits, prescriptions & reminders in your Google Sheet.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          _isSyncingAll ? null : () => _syncAllToSheets(s),
                      icon: _isSyncingAll
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.cloud_sync_rounded, size: 18),
                      label: Text(
                        sheetsConnected
                            ? s.tr('সব তথ্য সিঙ্ক করুন', 'Sync All Data Now')
                            : s.tr('Google Sheet যুক্ত করুন', 'Connect Google Sheet'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showSheetsConnectorDialog(s),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: Text(s.tr('URL সেট করুন', 'Edit URL')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final uri = Uri.parse(
                          'https://docs.google.com/spreadsheets/d/${AppConstants.googleSheetId}/edit',
                        );
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(s.tr('শিট খুলুন', 'Open Sheet')),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 5. App Preferences & Sign Out
          AccessibleCard(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.vpn_key_outlined, color: primary),
                  title: Text(s.tr('Groq AI API কী', 'Groq AI API Key')),
                  subtitle: Text(GeminiAiService.instance.maskedGroqKey),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _showGroqKeyDialog(s),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.translate_rounded, color: primary),
                  title: Text(s.tr('ভাষা পরিবর্তন', 'App Language')),
                  subtitle: Text(s.isBn ? 'বাংলা (Bangla)' : 'English'),
                  trailing: Switch.adaptive(
                    value: !s.isBn,
                    onChanged: (_) => ref.read(localeProvider.notifier).toggle(),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    color: primary,
                  ),
                  title: Text(s.tr('ডার্ক / হাই কনট্রাস্ট মোড', 'Dark / High Contrast')),
                  trailing: Switch.adaptive(
                    value: isDark,
                    onChanged: (_) =>
                        ref.read(highContrastDarkProvider.notifier).toggle(),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.logout_rounded,
                    color: AppColors.alertCrimson,
                  ),
                  title: Text(
                    s.tr('লগ আউট করুন', 'Sign Out'),
                    style: const TextStyle(
                      color: AppColors.alertCrimson,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onTap: () {
                    ref.read(locationPromptShownProvider.notifier).state = false;
                    ref.read(userSessionProvider.notifier).signOutToOnboarding();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
