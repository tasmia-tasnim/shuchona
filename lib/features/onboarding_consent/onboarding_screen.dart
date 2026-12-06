import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/notification_service.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/tts_stt/tts_listen_button.dart';
import 'package:shuchona/core/tts_stt/voice_service.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_logo.dart';

/// Module 1: Real Dynamic Register & Login backed by Google Sheets Database
/// (with per-user Hive persistence and mandatory Privacy Consent).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _isRegisterMode = false;
  bool _isBusy = false;
  bool _showPassword = false;
  bool _showConfirmPassword = false;
  bool _consentChecked = false;
  bool _showSheetsConfig = false;
  String? _errorText;
  String _selectedUpazila = AppConstants.bangladeshUpazilas.first;

  final _nameController = TextEditingController();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _sheetsUrlController = TextEditingController(
    text: GoogleSheetsDbService.instance.webAppUrl,
  );

  @override
  void dispose() {
    _nameController.dispose();
    _identifierController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _sheetsUrlController.dispose();
    super.dispose();
  }

  Future<void> _submitAuth() async {
    final s = AppStrings(ref.read(localeProvider));
    setState(() => _errorText = null);

    final identifier = _identifierController.text.trim();
    final password = _passwordController.text.trim();

    if (identifier.isEmpty || identifier.length < 4) {
      setState(() {
        _errorText = s.tr(
          'অনুগ্রহ করে আপনার সঠিক ইমেইল বা মোবাইল নম্বর লিখুন।',
          'Please enter a valid email address or mobile number.',
        );
      });
      return;
    }

    if (password.length < 4) {
      setState(() {
        _errorText = s.tr(
          'পাসওয়ার্ড কমপক্ষে ৪ অক্ষরের হতে হবে।',
          'Password must be at least 4 characters long.',
        );
      });
      return;
    }

    if (_isRegisterMode) {
      final fullName = _nameController.text.trim();
      if (fullName.isEmpty) {
        setState(() {
          _errorText = s.tr(
            'অনুগ্রহ করে আপনার পূর্ণ নাম লিখুন।',
            'Please enter your full name.',
          );
        });
        return;
      }
      if (password != _confirmPasswordController.text.trim()) {
        setState(() {
          _errorText = s.tr(
            'পাসওয়ার্ড দুটি মেলেনি। আবার পরীক্ষা করুন।',
            'Passwords do not match. Please check again.',
          );
        });
        return;
      }
      if (!_consentChecked) {
        setState(() {
          _errorText = s.tr(
            'অ্যাকাউন্ট তৈরি করতে গোপনীয়তা ও AI স্বাস্থ্য সতর্কতায় সম্মতি দিন।',
            'Please agree to the privacy notice and AI disclaimer to register.',
          );
        });
        return;
      }

      setState(() => _isBusy = true);
      final res = await ref.read(userSessionProvider.notifier).register(
            fullName: fullName,
            identifier: identifier,
            password: password,
            upazila: _selectedUpazila,
          );
      if (!mounted) return;
      setState(() => _isBusy = false);

      if (!res.success) {
        setState(() {
          _errorText = s.tr(
            res.errorBn ?? 'নিবন্ধন করা যায়নি।',
            res.errorEn ?? 'Registration failed.',
          );
        });
        return;
      }

      await ref.read(voiceControllerProvider.notifier).stopSpeaking();
      await NotificationService.instance.requestPermissions();
      if (mounted) {
        context.go('/home');
      }
      return;
    }

    // Login flow
    setState(() => _isBusy = true);
    final res = await ref.read(userSessionProvider.notifier).login(
          identifier: identifier,
          password: password,
        );
    if (!mounted) return;
    setState(() => _isBusy = false);

    if (!res.success) {
      setState(() {
        _errorText = s.tr(
          res.errorBn ?? 'লগইন ব্যর্থ হয়েছে।',
          res.errorEn ?? 'Login failed.',
        );
      });
      return;
    }

    await ref.read(voiceControllerProvider.notifier).stopSpeaking();
    await NotificationService.instance.requestPermissions();
    if (mounted) {
      context.go('/home');
    }
  }

  Future<void> _saveSheetsUrl() async {
    final s = AppStrings(ref.read(localeProvider));
    final url = _sheetsUrlController.text.trim();
    if (url.isNotEmpty && !url.startsWith('https://script.google.com/')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.tr(
              'সঠিক Google Apps Script Web App URL দিন (https://script.google.com/.../exec)',
              'Please enter a valid Google Apps Script Web App URL (https://script.google.com/.../exec)',
            ),
          ),
        ),
      );
      return;
    }
    await GoogleSheetsDbService.instance.setWebAppUrl(url);
    if (!mounted) return;
    setState(() => _showSheetsConfig = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.secondaryEmeraldDark,
        content: Text(
          url.isNotEmpty
              ? s.tr(
                  'Google Sheets ডাটাবেজ সংযুক্ত হয়েছে!',
                  'Connected to your Google Sheets database!',
                )
              : s.tr(
                  'Google Sheets URL মুছে ফেলা হয়েছে।',
                  'Cleared Google Sheets Web App URL.',
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;
    final sheetsConnected = GoogleSheetsDbService.instance.isGoogleSheetsConnected;

    final introSpeech = s.tr(
      'সূচনায় স্বাগতম — নারীদের স্বাস্থ্য, মানসিক প্রশান্তি ও প্রেসক্রিপশন সহায়তার বিশ্বস্ত AI সাথী। শুরু করতে লগইন করুন অথবা নতুন অ্যাকাউন্ট নিবন্ধন করুন।',
      'Welcome to SHUCHONA — your caring AI companion for women’s healthcare, mental support, and prescription guidance. Log in or register a new account to get started.',
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const ShuchonaLogo(size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.tr('সূচনা', 'SHUCHONA'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => ref.read(localeProvider.notifier).toggle(),
            icon: const Icon(Icons.translate_rounded, size: 18),
            label: Text(
              s.isBn ? 'English' : 'বাংলা',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            tooltip: s.tr('পর্দার রং বদলান', 'Change screen contrast'),
            onPressed: () =>
                ref.read(highContrastDarkProvider.notifier).toggle(),
            icon: Icon(
              isDark ? Icons.light_mode_rounded : Icons.contrast_rounded,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWideWeb = constraints.maxWidth >= 900;
            final brandCard = AccessibleCard(
              backgroundColor: isDark
                  ? AppColors.darkTealBg
                  : AppColors.primaryTealLight,
              borderColor: primary.withValues(alpha: 0.4),
              padding: EdgeInsets.all(isWideWeb ? 28 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ShuchonaLogo(size: isWideWeb ? 72 : 60),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.tr('সূচনা (SHUCHONA)', 'SHUCHONA (সূচনা)'),
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.tr(
                                'নারীর স্বাস্থ্যসচেতনতা ও মানসিক প্রশান্তির নতুন সূচনা',
                                'A new beginning for women’s health & caring support',
                              ),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (isWideWeb) ...[
                    const SizedBox(height: 22),
                    _FeatureBullet(
                      icon: Icons.chat_bubble_rounded,
                      color: primary,
                      title: s.tr(
                        'সূচনা আপনার পাশে আছে (AI চ্যাট)',
                        'SHUCHONA AI Health & Mental Support',
                      ),
                      subtitle: s.tr(
                        'যেকোনো স্বাস্থ্য লক্ষণ বা মানসিক চাপ নিয়ে বাংলা ও ইংরেজিতে বন্ধুর মতো কথা বলুন।',
                        'Talk freely in Bangla or English about any symptoms or stress like a caring friend.',
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FeatureBullet(
                      icon: Icons.document_scanner_rounded,
                      color: AppColors.secondaryEmeraldDark,
                      title: s.tr(
                        'যেকোনো প্রেসক্রিপশন রিডার',
                        'AI Prescription Photo Reader',
                      ),
                      subtitle: s.tr(
                        'ছবি তুললেই ওষুধের পরিচিতি, কত দিন ও কীভাবে খাবেন তা সহজ ভাষায় বুঝুন।',
                        'Upload any prescription photo to understand what each medicine is for and how many days to take it.',
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FeatureBullet(
                      icon: Icons.self_improvement_rounded,
                      color: AppColors.indigoSoft,
                      title: s.tr(
                        'দৈনিক অভ্যাস ও মানসিক প্রশান্তি',
                        'Daily Habits & Mental Wellness',
                      ),
                      subtitle: s.tr(
                        'নিজের সুস্থ অভ্যাস, মুড ট্র্যাকিং ও শান্ত শ্বাস-প্রশ্বাস অনুশীলন এক জায়গায়।',
                        'Track your own healthy habits, mood trends, and guided breathing in one private place.',
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TtsListenButton(
                        textToSpeak: introSpeech,
                        compact: true,
                        tag: 'onboarding_welcome',
                        labelOverride: s.tr('🔊 শুনুন', '🔊 Listen'),
                      ),
                      SeverityBadge(
                        label: sheetsConnected
                            ? s.tr(
                                'Google Sheets সংযুক্ত',
                                'Google Sheets Live',
                              )
                            : s.tr(
                                'লোকাল ডাটাবেজ সক্রিয়',
                                'Local DB Active',
                              ),
                        tone: sheetsConnected
                            ? BadgeTone.emeraldSafe
                            : BadgeTone.clinicalTeal,
                        icon: sheetsConnected
                            ? Icons.cloud_done_rounded
                            : Icons.storage_rounded,
                      ),
                    ],
                  ),
                ],
              ),
            );

            final authColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Main Login / Register Card
                AccessibleCard(
                  padding: EdgeInsets.all(isWideWeb ? 24 : 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Login / Register Segmented Toggle
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              selected: !_isRegisterMode,
                              label: Center(
                                child: Text(
                                  s.tr('লগইন', 'Login'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              onSelected: (_) => setState(() {
                                _isRegisterMode = false;
                                _errorText = null;
                              }),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ChoiceChip(
                              selected: _isRegisterMode,
                              label: Center(
                                child: Text(
                                  s.tr('নতুন নিবন্ধন', 'Register'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              onSelected: (_) => setState(() {
                                _isRegisterMode = true;
                                _errorText = null;
                              }),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      if (_errorText != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkAlertBg
                                : AppColors.alertCrimsonLight,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.alertCrimson.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppColors.alertCrimson,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _errorText!,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: isDark
                                            ? const Color(0xFFFECACA)
                                            : AppColors.alertCrimsonDark,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      if (_isRegisterMode) ...[
                        TextField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: s.tr('আপনার পূর্ণ নাম', 'Full Name'),
                            hintText: s.tr(
                              'যেমন: তাসমিয়া তাসনিম',
                              'e.g. Tasmia Tasnim',
                            ),
                            prefixIcon: const Icon(
                              Icons.person_outline_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      TextField(
                        controller: _identifierController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: s.tr(
                            'ইমেইল অথবা মোবাইল নম্বর',
                            'Email or Mobile Number',
                          ),
                          hintText: s.tr(
                            'example@gmail.com বা 017XXXXXXXX',
                            'example@gmail.com or 017XXXXXXXX',
                          ),
                          prefixIcon: const Icon(Icons.alternate_email_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),

                      TextField(
                        controller: _passwordController,
                        obscureText: !_showPassword,
                        decoration: InputDecoration(
                          labelText: s.tr('পাসওয়ার্ড', 'Password'),
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_rounded,
                            ),
                          ),
                        ),
                      ),

                      if (_isRegisterMode) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _confirmPasswordController,
                          obscureText: !_showConfirmPassword,
                          decoration: InputDecoration(
                            labelText: s.tr(
                              'পাসওয়ার্ড নিশ্চিত করুন',
                              'Confirm Password',
                            ),
                            prefixIcon: const Icon(Icons.lock_reset_rounded),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _showConfirmPassword =
                                    !_showConfirmPassword,
                              ),
                              icon: Icon(
                                _showConfirmPassword
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _selectedUpazila,
                          decoration: InputDecoration(
                            labelText: s.tr(
                              'আপনার এলাকা / জেলা',
                              'Your Area / District',
                            ),
                            prefixIcon: const Icon(Icons.location_on_outlined),
                          ),
                          items: AppConstants.bangladeshUpazilas
                              .map(
                                (u) => DropdownMenuItem(
                                  value: u,
                                  child: Text(
                                    s.isBn
                                        ? (AppConstants.upazilaBanglaNames[u] ??
                                              u)
                                        : u,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _selectedUpazila = val);
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _consentChecked,
                          onChanged: (v) =>
                              setState(() => _consentChecked = v ?? false),
                          title: Text(
                            s.tr(
                              'আমি বুঝেছি সূচনা একটি AI স্বাস্থ্য সহায়ক (ডাক্তারের বিকল্প নয়) এবং আমার তথ্য সুরক্ষিত থাকবে।',
                              'I understand SHUCHONA gives AI health guidance only (not a real medical diagnosis) and agree to continue.',
                            ),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(54),
                        ),
                        onPressed: _isBusy ? null : _submitAuth,
                        icon: _isBusy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                _isRegisterMode
                                    ? Icons.person_add_rounded
                                    : Icons.login_rounded,
                              ),
                        label: Text(
                          _isRegisterMode
                              ? s.tr('অ্যাকাউন্ট তৈরি করুন', 'Create Account')
                              : s.tr('লগইন করুন', 'Sign In'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () => setState(() {
                          _isRegisterMode = !_isRegisterMode;
                          _errorText = null;
                        }),
                        child: Text(
                          _isRegisterMode
                              ? s.tr(
                                  'আগেই অ্যাকাউন্ট আছে? লগইন করুন',
                                  'Already have an account? Login',
                                )
                              : s.tr(
                                  'নতুন ব্যবহারকারী? অ্যাকাউন্ট তৈরি করুন',
                                  'New to SHUCHONA? Register now',
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Google Sheets Backend Connector (Optional live config)
                AccessibleCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => setState(
                          () => _showSheetsConfig = !_showSheetsConfig,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.table_chart_rounded, color: primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.tr(
                                      'Google Sheets ডাটাবেজ সংযোগ',
                                      'Google Sheets Database Connection',
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    sheetsConnected
                                        ? s.tr(
                                            'লাইভ সিঙ্ক চালু আছে',
                                            'Live sync connected',
                                          )
                                        : s.tr(
                                            'Apps Script Web App URL যুক্ত করতে ট্যাপ করুন',
                                            'Tap to connect your Apps Script Web App URL',
                                          ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _showSheetsConfig
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                            ),
                          ],
                        ),
                      ),
                      if (_showSheetsConfig) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _sheetsUrlController,
                          decoration: const InputDecoration(
                            labelText: 'Apps Script Web App URL',
                            hintText:
                                'https://script.google.com/macros/s/.../exec',
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _saveSheetsUrl,
                            icon: const Icon(Icons.link_rounded),
                            label: Text(
                              s.tr('সংযোগ সংরক্ষণ করুন', 'Save Database URL'),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );

            if (isWideWeb) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 28,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: brandCard),
                        const SizedBox(width: 28),
                        Expanded(flex: 5, child: authColumn),
                      ],
                    ),
                  ),
                ),
              );
            }

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: ((constraints.maxWidth - 540) / 2).clamp(
                  16.0,
                  double.infinity,
                ),
                vertical: 20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  brandCard,
                  const SizedBox(height: 16),
                  authColumn,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FeatureBullet extends StatelessWidget {
  const _FeatureBullet({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
