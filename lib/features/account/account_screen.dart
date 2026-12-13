import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/location/location_picker_sheet.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';

/// Clean consumer Account & Profile Tab:
/// - User profile (Name & Email/Phone)
/// - Saved Address / Location (Foodpanda-style editable picker)
/// - Language, Dark/High-Contrast Mode & Sign Out
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key, this.showBackButton = false});

  final bool showBackButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final session = ref.watch(userSessionProvider);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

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
        showBackButton: showBackButton,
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

          // 3. App Preferences & Sign Out
          AccessibleCard(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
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
                  title: Text(
                    s.tr('ডার্ক / হাই কনট্রাস্ট মোড', 'Dark / High Contrast'),
                  ),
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
