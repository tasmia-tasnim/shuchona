import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/notification_service.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/widgets/shuchona_logo.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_provider.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';

/// Responsive Main App Shell:
/// - Wide Desktop / Web (>= 900px): sleek persistent left sidebar with Chat CTA
/// - Mobile / Tablet (< 900px): accessible bottom navigation bar with centered Chat CTA
class MainShellScaffold extends ConsumerStatefulWidget {
  const MainShellScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainShellScaffold> createState() => _MainShellScaffoldState();
}

class _MainShellScaffoldState extends ConsumerState<MainShellScaffold> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        NotificationService.instance.requestPermissions();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final isGuest = ref.watch(shgGuestModeProvider);
    final s = AppStrings(locale);

    final navBg = isDark ? AppColors.darkCard : AppColors.lightCard;
    final navBorder = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

    final currentIdx = navigationShell.currentIndex;
    final isWideWeb = MediaQuery.sizeOf(context).width >= 900;

    final guestBanner = isGuest
        ? Material(
            color: isDark
                ? AppColors.darkCautionBg
                : AppColors.cautionAmberDark,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      color: isDark ? const Color(0xFFFCD34D) : Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.guestModeBanner,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        ref.read(shgGuestModeProvider.notifier).state = false;
                        ref
                            .read(chatbotProvider.notifier)
                            .restorePersonalSession();
                        ref.read(prescribeSafeProvider.notifier).clearResult();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: isDark
                            ? const Color(0xFFFCD34D)
                            : Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text(
                        s.tr('বন্ধ', 'Exit'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : null;

    return BackButtonListener(
      onBackButtonPressed: () async {
        if (!GoRouter.of(context).canPop() && currentIdx != 0) {
          navigationShell.goBranch(0);
          return true;
        }
        return false;
      },
      child: Scaffold(
        body: isWideWeb
            ? Row(
                children: [
                  // Desktop Web Sidebar
                  Container(
                    width: 256,
                    decoration: BoxDecoration(
                      color: navBg,
                      border: Border(right: BorderSide(color: navBorder)),
                    ),
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const ShuchonaLogo(size: 40),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.tr('সূচনা', 'SHUCHONA'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                      Text(
                                        s.tr(
                                          'AI স্বাস্থ্য ও মানসিক সাথী',
                                          'AI Health Companion',
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: () => context.push('/chatbot'),
                              icon: const Icon(Icons.chat_bubble_rounded),
                              label: Text(
                                s.tr(
                                  'সূচনার সাথে চ্যাট',
                                  'Chat with SHUCHONA',
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            _SidebarTile(
                              icon: Icons.home_rounded,
                              label: s.navHome,
                              selected: currentIdx == 0,
                              primary: primary,
                              onTap: () => navigationShell.goBranch(
                                0,
                                initialLocation: currentIdx == 0,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _SidebarTile(
                              icon: Icons.document_scanner_rounded,
                              label: s.navRx,
                              selected: currentIdx == 1,
                              primary: primary,
                              onTap: () => navigationShell.goBranch(
                                1,
                                initialLocation: currentIdx == 1,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _SidebarTile(
                              icon: Icons.check_circle_rounded,
                              label: s.navHabits,
                              selected: currentIdx == 2,
                              primary: primary,
                              onTap: () => navigationShell.goBranch(
                                2,
                                initialLocation: currentIdx == 2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _SidebarTile(
                              icon: Icons.self_improvement_rounded,
                              label: s.navWellness,
                              selected: currentIdx == 3,
                              primary: primary,
                              onTap: () => navigationShell.goBranch(
                                3,
                                initialLocation: currentIdx == 3,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _SidebarTile(
                              icon: Icons.person_rounded,
                              label: s.navAccount,
                              selected: currentIdx == 4,
                              primary: primary,
                              onTap: () => navigationShell.goBranch(
                                4,
                                initialLocation: currentIdx == 4,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Divider(height: 1),
                            ),
                            _SidebarTile(
                              icon: Icons.local_hospital_rounded,
                              label: s.navCare,
                              selected: false,
                              primary: primary,
                              onTap: () => context.push('/care'),
                            ),
                            const SizedBox(height: 6),
                            _SidebarTile(
                              icon: Icons.spa_rounded,
                              label: s.strugglingCta,
                              selected: false,
                              primary: AppColors.alertCrimson,
                              onTap: () => context.push('/craving-sos'),
                            ),
                            const Spacer(),
                            OutlinedButton.icon(
                              onPressed: () => ref
                                  .read(userSessionProvider.notifier)
                                  .signOutToOnboarding(),
                              icon: const Icon(Icons.logout_rounded, size: 18),
                              label: Text(s.tr('লগ আউট', 'Sign Out')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Main Content Area
                  Expanded(
                    child: Column(
                      children: [
                        ?guestBanner,
                        Expanded(child: navigationShell),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  ?guestBanner,
                  Expanded(child: navigationShell),
                ],
              ),
        bottomNavigationBar: isWideWeb
            ? null
            : Material(
                color: navBg,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: navBorder)),
                  ),
                  child: SafeArea(
                    top: false,
                    minimum: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _NavItem(
                              icon: Icons.home_rounded,
                              label: s.navHome,
                              selected: currentIdx == 0,
                              onTap: () => navigationShell.goBranch(
                                0,
                                initialLocation: currentIdx == 0,
                              ),
                            ),
                            _NavItem(
                              icon: Icons.document_scanner_rounded,
                              label: s.navRx,
                              selected: currentIdx == 1,
                              onTap: () => navigationShell.goBranch(
                                1,
                                initialLocation: currentIdx == 1,
                              ),
                            ),
                            _NavItem(
                              icon: Icons.chat_bubble_rounded,
                              label: s.navChat,
                              emphasized: true,
                              onTap: () => context.push('/chatbot'),
                            ),
                            _NavItem(
                              icon: Icons.check_circle_rounded,
                              label: s.navHabits,
                              selected: currentIdx == 2,
                              onTap: () => navigationShell.goBranch(
                                2,
                                initialLocation: currentIdx == 2,
                              ),
                            ),
                            _NavItem(
                              icon: Icons.self_improvement_rounded,
                              label: s.navWellness,
                              selected: currentIdx == 3,
                              onTap: () => navigationShell.goBranch(
                                3,
                                initialLocation: currentIdx == 3,
                              ),
                            ),
                            _NavItem(
                              icon: Icons.person_rounded,
                              label: s.navAccount,
                              selected: currentIdx == 4,
                              onTap: () => navigationShell.goBranch(
                                4,
                                initialLocation: currentIdx == 4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? primary.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? primary : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: selected ? primary : theme.colorScheme.onSurface,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Expanded(
      child: Semantics(
        button: true,
        selected: emphasized ? null : selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: emphasized
                          ? colors.primary
                          : selected
                          ? colors.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      child: Icon(
                        icon,
                        size: 23,
                        color: emphasized
                            ? colors.onPrimary
                            : selected
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        color: selected || emphasized
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        fontWeight: selected || emphasized
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
