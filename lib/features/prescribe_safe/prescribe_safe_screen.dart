import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/seed_data/ddi_matrix.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/tts_stt/tts_listen_button.dart';
import 'package:shuchona/core/tts_stt/voice_service.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/mandatory_disclaimer_banner.dart';
import 'package:shuchona/core/widgets/progress_ring.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_models.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_provider.dart';

/// Module 7: PrescribeSafe AI — Reads ANY uploaded prescription photo using live
/// Vision AI, explains what each medicine is for, how many days & when to take it,
/// checks drug interactions & confidence (<85%), and sets voice dosage alarms.
class PrescribeSafeScreen extends ConsumerStatefulWidget {
  const PrescribeSafeScreen({super.key});

  @override
  ConsumerState<PrescribeSafeScreen> createState() =>
      _PrescribeSafeScreenState();
}

class _PrescribeSafeScreenState extends ConsumerState<PrescribeSafeScreen> {
  final _picker = ImagePicker();

  Future<void> _captureImage(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 1600,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final result = await ref
          .read(prescribeSafeProvider.notifier)
          .analyzeCapturedImage(bytes);
      if (result != null) {
        _speakQuickSummary(result);
      }
    } catch (_) {
      if (!mounted) return;
      final s = AppStrings(ref.read(localeProvider));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.tr(
              'ক্যামেরা বা গ্যালারি খোলা যায়নি। অনুগ্রহ করে অনুমতি যাচাই করে আবার চেষ্টা করুন।',
              'Could not open camera or gallery. Please check permissions and try again.',
            ),
          ),
        ),
      );
    }
  }

  void _speakQuickSummary(PrescriptionAnalysisResult result) {
    final locale = ref.read(localeProvider);
    final s = AppStrings(locale);
    final aiOverview = s.tr(result.overallSummaryBn, result.overallSummaryEn);
    final summary = locale.isBangla
        ? 'প্রেসক্রিপশন পড়া সম্পন্ন হয়েছে। মোট ${s.formatDigits(result.items.length.toString())}টি ওষুধ পাওয়া গেছে। ${aiOverview.isNotEmpty ? "$aiOverview " : ""}${result.ddiAlerts.isNotEmpty ? "সতর্কতা: ${s.formatDigits(result.ddiAlerts.length.toString())}টি গুরুত্বপূর্ণ ওষুধ বিক্রিয়া বা দ্বৈত উপাদান পাওয়া গেছে।" : ""}'
        : 'Prescription analyzed. Found ${result.items.length} medicines. ${aiOverview.isNotEmpty ? "$aiOverview " : ""}${result.ddiAlerts.isNotEmpty ? "Warning: ${result.ddiAlerts.length} drug interaction or duplicate ingredient alert found." : ""}';

    ref
        .read(voiceControllerProvider.notifier)
        .speak(summary, locale: locale, tag: 'rx_summary_${result.id}');
  }

  Future<void> _scheduleAllVoiceAlarms() async {
    final count = await ref
        .read(prescribeSafeProvider.notifier)
        .scheduleVoiceDosageAlarms();
    if (!mounted) return;
    final locale = ref.read(localeProvider);
    final s = AppStrings(locale);
    final msg = count > 0
        ? s.tr(
            'সফল! ${s.formatDigits(count.toString())}টি বাংলা ভয়েস ওষুধের অ্যালার্ম সেট করা হয়েছে।',
            'Scheduled $count spoken Bangla & English voice dosage reminders!',
          )
        : s.tr(
            'অস্পষ্ট ওষুধগুলো ফার্মাসিস্টের সাথে যাচাই না করা পর্যন্ত অ্যালার্ম সেট করা হয়নি।',
            'Alarms were skipped for low-confidence medicines until verified with a pharmacist.',
          );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: count > 0
            ? AppColors.secondaryEmeraldDark
            : AppColors.cautionAmberDark,
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        action: count > 0
            ? SnackBarAction(
                label: s.tr('অ্যালার্ম দেখুন', 'View Alarms'),
                textColor: Colors.white,
                onPressed: () => context.push('/care?tab=alarms'),
              )
            : null,
      ),
    );
    if (count > 0) {
      await ref
          .read(voiceControllerProvider.notifier)
          .speak(
            s.tr(
              'ওষুধের অ্যালার্ম সেট হয়েছে।',
              'Dosage alarms have been scheduled.',
            ),
            locale: locale,
            tag: 'alarm_confirm',
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final state = ref.watch(prescribeSafeProvider);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

    final gutter = ((MediaQuery.sizeOf(context).width - 760) / 2).clamp(
      16.0,
      double.infinity,
    );

    return Scaffold(
      appBar: ShuchonaAppBar(
        title: s.tr('প্রেসক্রিপশন', 'Prescription'),
        extraActions: [
          if (state.currentResult != null)
            IconButton(
              tooltip: s.tr('নতুন প্রেসক্রিপশন', 'Scan another'),
              onPressed: () =>
                  ref.read(prescribeSafeProvider.notifier).clearResult(),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 24),
        children: [
          // Hero Capture Card
          AccessibleCard(
            backgroundColor: isDark
                ? AppColors.darkTealBg
                : AppColors.primaryTealLight,
            borderColor: primary.withValues(alpha: 0.4),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: primary,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.document_scanner_rounded,
                        color: isDark ? AppColors.darkCanvas : Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.tr(
                              'যেকোনো প্রেসক্রিপশনের ছবি দিন',
                              'Upload any prescription photo',
                            ),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.tr(
                              'AI ওষুধগুলোর নাম, কী কাজে লাগে, কত দিন ও কীভাবে খাবেন তা সহজ ভাষায় বুঝিয়ে দেবে।',
                              'AI reads your medicines, explains what each is for, how many days to take them, and dosage instructions.',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: state.isAnalyzing
                          ? null
                          : () => _captureImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_rounded, size: 22),
                      label: Text(s.tr('ছবি তুলুন', 'Take a photo')),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: state.isAnalyzing
                          ? null
                          : () => _captureImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_rounded, size: 22),
                      label: Text(
                        s.tr('ফোন থেকে ছবি আপলোড করুন', 'Upload from gallery'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Pregnancy Safety Context Switch
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: state.isPregnantToggle,
                  onChanged: (v) => ref
                      .read(prescribeSafeProvider.notifier)
                      .togglePregnancyContext(v),
                  title: Text(
                    s.tr(
                      'গর্ভবতী / স্তন্যদানকারী মায়ের নিরাপত্তা যাচাই চালু করুন',
                      'Enable Pregnancy / Lactation Safety Screening',
                    ),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Analyzing Spinner
          if (state.isAnalyzing)
            AccessibleCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const CircularProgressIndicator(strokeWidth: 3),
                  const SizedBox(height: 14),
                  Text(
                    s.tr(
                      'AI প্রেসক্রিপশন পড়ছে — ওষুধের নাম, পরিচিতি ও খাওয়ার নিয়ম বের করা হচ্ছে...',
                      'AI is reading your prescription — extracting medicines, descriptions, duration & dosage...',
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
              ),
            )
          else if (state.hasError) ...[
            AccessibleCard(
              backgroundColor: isDark
                  ? AppColors.darkCautionBg
                  : AppColors.cautionAmberLight,
              borderColor: AppColors.cautionAmber,
              borderWidth: 1.5,
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: AppColors.cautionAmberDark,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.tr(
                        state.errorMessageBn ?? '',
                        state.errorMessageEn ?? '',
                      ),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const MandatoryDisclaimerBanner(),
          ] else if (state.currentResult != null) ...[
            _buildAnalysisReport(
              context,
              state.currentResult!,
              state.alarmsScheduledForId == state.currentResult!.id,
              s,
              primary,
              isDark,
            ),
          ] else ...[
            // Helpful guidance card when no prescription has been uploaded yet
            AccessibleCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.tr(
                      'ভালো ফলাফলের জন্য টিপস',
                      'Tips for best prescription reading',
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.tr(
                      '• ভালো আলোয় পুরো প্রেসক্রিপশনটি পরিষ্কারভাবে তুলুন।\n• যেকোনো হাতে লেখা বা প্রিন্ট করা প্রেসক্রিপশন আপলোড করতে পারবেন।\n• প্রতিটি ওষুধের পরিচিতি, কত দিন খেতে হবে ও খাওয়ার নিয়ম বাংলা ও ইংরেজিতে দেখাবে।',
                      '• Take a clear, well-lit photo showing the full prescription.\n• Works with any handwritten or printed prescription.\n• Shows what each medicine is for, how many days to take it, and dosage details in Bangla & English.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const MandatoryDisclaimerBanner(),
          ],
        ],
      ),
    );
  }

  Widget _buildAnalysisReport(
    BuildContext context,
    PrescriptionAnalysisResult result,
    bool alarmsScheduled,
    AppStrings s,
    Color primary,
    bool isDark,
  ) {
    final overviewText = s.tr(result.overallSummaryBn, result.overallSummaryEn);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Prescription Preview Header & AI Overview
        AccessibleCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (result.capturedImageBytes != null) ...[
                    GestureDetector(
                      onTap: () => _showFullPrescriptionDialog(context, result),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 74,
                          height: 92,
                          child: Image.memory(
                            result.capturedImageBytes!,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SeverityBadge(
                          label: s.tr(
                            'সূচনা AI প্রেসক্রিপশন বিশ্লেষণ',
                            'SHUCHONA AI Prescription Reader',
                          ),
                          tone: BadgeTone.clinicalTeal,
                          icon: Icons.verified_rounded,
                        ),
                        const SizedBox(height: 6),
                        if (result.doctorName.isNotEmpty)
                          Text(
                            result.doctorName,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        if (result.clinicName.isNotEmpty)
                          Text(
                            result.clinicName,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (result.patientInfo.isNotEmpty)
                          Text(
                            result.patientInfo,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (overviewText.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Text(
                  overviewText,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (result.clinicalNotes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkCardElevated
                        : AppColors.lightCanvas,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${s.tr("ডাক্তারের নোট / পরামর্শ", "Doctor Notes")}: ${result.clinicalNotes}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. RED DDI & Duplicate Active Ingredient Alerts (Highest Visual Priority!)
        if (result.ddiAlerts.isNotEmpty) ...[
          Text(
            s.tr(
              '⚠️ ওষুধের বিক্রিয়া ও দ্বৈত উপাদান সতর্কতা (${s.formatDigits(result.ddiAlerts.length.toString())})',
              '⚠️ Drug Interaction & Duplicate Alerts (${result.ddiAlerts.length})',
            ),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: AppColors.alertCrimson,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          ...result.ddiAlerts.map(
            (alert) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _DdiAlertCard(alert: alert, s: s, isDark: isDark),
            ),
          ),
          const SizedBox(height: 6),
        ],

        // 3. Decoded Medications List (Basic Description -> Duration & Dosage -> Optional Generic Savings)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                s.tr(
                  'ওষুধের পরিচিতি ও খাওয়ার নিয়ম (${s.formatDigits(result.items.length.toString())})',
                  'Medicines, Descriptions & Duration (${result.items.length})',
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (result.lowConfidenceCount > 0)
              SeverityBadge(
                label: s.tr(
                  '${s.formatDigits(result.lowConfidenceCount.toString())}টি যাচাই প্রয়োজন',
                  '${result.lowConfidenceCount} Verify',
                ),
                tone: BadgeTone.amberCaution,
                icon: Icons.warning_amber_rounded,
              ),
          ],
        ),
        const SizedBox(height: 12),
        ...result.items.map(
          (item) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _DecodedMedCard(
              item: item,
              s: s,
              primary: primary,
              isDark: isDark,
            ),
          ),
        ),

        // 4. Generic Price Savings Summary Card (shown when DGDA savings exist) + Voice Alarms CTA
        if (result.totalSavingsBdt > 0) ...[
          const SizedBox(height: 4),
          AccessibleCard(
            backgroundColor: isDark
                ? AppColors.darkEmeraldBg
                : AppColors.secondaryEmeraldLight,
            borderColor: AppColors.secondaryEmerald.withValues(alpha: 0.6),
            borderWidth: 1.5,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ProgressRing(
                      progress: (result.overallSavingsPercent / 100).clamp(
                        0.05,
                        1.0,
                      ),
                      centerText:
                          '${s.formatDigits(result.overallSavingsPercent.toString())}%',
                      subtitle: s.tr('সাশ্রয়', 'Saved'),
                      size: 76,
                      color: AppColors.secondaryEmerald,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SeverityBadge(
                            label: s.tr(
                              'DGDA অনুমোদিত জেনেরিক সাশ্রয়',
                              'DGDA Generic Price Savings',
                            ),
                            tone: BadgeTone.emeraldSafe,
                            icon: Icons.savings_rounded,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.tr(
                              'মোট সাশ্রয়: ${s.formatTaka(result.totalSavingsBdt)}',
                              'Total Savings: ${s.formatTaka(result.totalSavingsBdt)}',
                            ),
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: isDark
                                      ? const Color(0xFF6EE7B7)
                                      : AppColors.secondaryEmeraldDark,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.tr(
                              'ব্র্যান্ডেড মূল্য: ${s.formatTaka(result.totalBrandCostBdt)}  →  জেনেরিক: ${s.formatTaka(result.totalGenericCostBdt)}',
                              'Branded: ${s.formatTaka(result.totalBrandCostBdt)}  →  Generic: ${s.formatTaka(result.totalGenericCostBdt)}',
                            ),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildAlarmButton(alarmsScheduled, s),
              ],
            ),
          ),
        ] else ...[
          const SizedBox(height: 4),
          _buildAlarmButton(alarmsScheduled, s),
        ],
        const SizedBox(height: 14),

        // 5. Pinned Pharmacist-in-the-Loop & Clinical Disclaimer
        const MandatoryDisclaimerBanner(),
      ],
    );
  }

  Widget _buildAlarmButton(bool alarmsScheduled, AppStrings s) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.secondaryEmeraldDark,
          foregroundColor: Colors.white,
        ),
        onPressed: _scheduleAllVoiceAlarms,
        icon: Icon(
          alarmsScheduled
              ? Icons.alarm_on_rounded
              : Icons.notifications_active_rounded,
        ),
        label: Text(
          alarmsScheduled
              ? s.tr(
                  'বাংলা ভয়েস অ্যালার্ম চালু আছে',
                  'Voice Dosage Alarms Active',
                )
              : s.tr(
                  'এক ট্যাপে বাংলা ভয়েস অ্যালার্ম সেট করুন',
                  'Set Bangla Voice Dosage Alarms',
                ),
        ),
      ),
    );
  }

  void _showFullPrescriptionDialog(
    BuildContext context,
    PrescriptionAnalysisResult result,
  ) {
    if (result.capturedImageBytes == null) return;
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            children: [
              InteractiveViewer(
                child: Image.memory(result.capturedImageBytes!),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filled(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DdiAlertCard extends StatelessWidget {
  const _DdiAlertCard({
    required this.alert,
    required this.s,
    required this.isDark,
  });

  final DdiAlert alert;
  final AppStrings s;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final title = s.tr(alert.titleBn, alert.titleEn);
    final desc = s.tr(alert.explanationBn, alert.explanationEn);
    final action = s.tr(alert.actionBn, alert.actionEn);
    final speech = '$title। $desc $action';

    return AccessibleCard(
      backgroundColor: isDark
          ? AppColors.darkAlertBg
          : AppColors.alertCrimsonLight,
      borderColor: AppColors.alertCrimson,
      borderWidth: 1.8,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.dangerous_rounded,
                color: AppColors.alertCrimson,
                size: 26,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: isDark
                        ? const Color(0xFFFECACA)
                        : AppColors.alertCrimsonDark,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: alert.drugNames
                .map(
                  (d) => SeverityBadge(label: d, tone: BadgeTone.crimsonAlert),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
          Text(desc, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          Text(
            action,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          TtsListenButton(
            textToSpeak: speech,
            compact: true,
            accentColor: AppColors.alertCrimson,
            tag: 'ddi_${alert.id}',
            labelOverride: s.tr(
              '🔊 সতর্কতা বাংলায় শুনুন',
              '🔊 Listen to Alert',
            ),
          ),
        ],
      ),
    );
  }
}

class _DecodedMedCard extends StatelessWidget {
  const _DecodedMedCard({
    required this.item,
    required this.s,
    required this.primary,
    required this.isDark,
  });

  final DecodedMedicationItem item;
  final AppStrings s;
  final Color primary;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final lowConf = item.needsPharmacistVerification;
    final confPct = (item.ocrConfidence * 100).round();
    final basicDesc = s.tr(item.basicDescriptionBn, item.basicDescriptionEn);
    final dosageText = s.tr(item.dosageInstructionBn, item.dosageInstructionEn);
    final specialNote = s.tr(
      item.specialInstructionsBn,
      item.specialInstructionsEn,
    );

    final daysBadgeLabel = item.durationDays > 0
        ? s.tr(
            '${s.formatDigits(item.durationDays.toString())} দিন',
            '${item.durationDays} days',
          )
        : s.tr('নির্দেশ অনুযায়ী', 'As directed');

    final fullSpeech = lowConf
        ? s.tr(
            'সতর্কতা: ${item.rawBrandName} ওষুধটির হাতের লেখা অস্পষ্ট। খাওয়ার আগে অবশ্যই ফার্মাসিস্ট বা ডাক্তারের সাথে যাচাই করুন। $basicDesc $dosageText',
            'Caution: Handwriting for ${item.rawBrandName} is unclear. Please verify with a pharmacist before taking. $basicDesc $dosageText',
          )
        : '${item.rawBrandName}। $basicDesc $dosageText${specialNote.isNotEmpty ? " $specialNote" : ""}';

    final subtitleParts = <String>[
      if (item.genericName.isNotEmpty) item.genericName,
      if (item.matchedDrug != null) item.matchedDrug!.manufacturer,
    ];

    return AccessibleCard(
      backgroundColor: lowConf
          ? (isDark ? AppColors.darkCautionBg : AppColors.cautionAmberLight)
          : null,
      borderColor: lowConf ? AppColors.cautionAmber : null,
      borderWidth: lowConf ? 1.8 : 1.0,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Drug Name + Confidence Badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.dosageForm}. ${item.rawBrandName} ${item.strength}'
                          .trim(),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (subtitleParts.isNotEmpty)
                      Text(
                        subtitleParts.join(' • '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SeverityBadge(
                label: lowConf
                    ? s.tr(
                        'অস্পষ্ট (${s.formatDigits(confPct.toString())}%)',
                        'Low OCR ($confPct%)',
                      )
                    : '${s.formatDigits(confPct.toString())}% OCR',
                tone: lowConf ? BadgeTone.amberCaution : BadgeTone.emeraldSafe,
                icon: lowConf
                    ? Icons.help_outline_rounded
                    : Icons.verified_rounded,
              ),
            ],
          ),

          // AMBER <85% CONFIDENCE GATE BANNER
          if (lowConf) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cautionAmber,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_pharmacy_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.tr(
                        'স্থানীয় ফার্মাসিস্টের সাথে যাচাই করুন — হাতের লেখা কিছুটা অস্পষ্ট।',
                        'Verify with Local Pharmacist — handwriting confidence is below 85%.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 1. BASIC DESCRIPTION OF THE MEDICINE (shown first!)
          if (basicDesc.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkTealBg
                    : AppColors.primaryTealLight.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primary.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.medication_outlined,
                        size: 16,
                        color: primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        s.tr('ওষুধের পরিচিতি', 'About this medicine'),
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: primary,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    basicDesc,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 2. DURATION (HOW MANY DAYS) & DOSAGE INSTRUCTIONS FROM PRESCRIPTION
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkCardElevated
                  : AppColors.lightCanvas,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.scheduleCode,
                        style: TextStyle(
                          color: isDark ? AppColors.darkCanvas : Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryEmerald.withValues(
                          alpha: 0.16,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.secondaryEmerald.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.calendar_today_rounded,
                            size: 13,
                            color: AppColors.secondaryEmeraldDark,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            daysBadgeLabel,
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFF6EE7B7)
                                  : AppColors.secondaryEmeraldDark,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  dosageText,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (specialNote.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '• $specialNote',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 3. Optional Side-by-Side Generic Price Savings Box (when matched in DGDA)
          if (item.cheaperGeneric != null && item.matchedDrug != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkEmeraldBg
                    : AppColors.secondaryEmeraldLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.secondaryEmerald.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.tr('প্রেসক্রিপশন ব্র্যান্ড', 'Prescribed Brand'),
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        Text(
                          '${item.matchedDrug!.brandName} (${s.formatTaka(item.matchedDrug!.unitPriceBdt)}/${s.tr("পিস", "unit")})',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                decoration: TextDecoration.lineThrough,
                              ),
                        ),
                        Text(
                          '${s.tr("মোট", "Course")}: ${s.formatTaka(item.brandCourseCostBdt)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: AppColors.secondaryEmerald,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.tr('DGDA সাশ্রয়ী জেনেরিক', 'DGDA Generic Alt'),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.secondaryEmeraldDark,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        Text(
                          '${item.cheaperGeneric!.brandName} (${s.formatTaka(item.cheaperGeneric!.unitPriceBdt)}/${s.tr("পিস", "unit")})',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: isDark
                                    ? const Color(0xFF6EE7B7)
                                    : AppColors.secondaryEmeraldDark,
                              ),
                        ),
                        Text(
                          '${s.tr("সাশ্রয়", "Save")} ${s.formatDigits(item.savingsPercent.toString())}% (${s.formatTaka(item.savingsBdt)})',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: AppColors.secondaryEmerald,
                                fontWeight: FontWeight.w900,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          TtsListenButton(
            textToSpeak: fullSpeech,
            compact: true,
            accentColor: lowConf ? AppColors.cautionAmber : primary,
            tag: 'med_${item.rawBrandName}_${item.scheduleCode}',
            labelOverride: s.tr(
              '🔊 ওষুধের বিবরণ ও নিয়ম শুনুন',
              '🔊 Listen to Medicine Info',
            ),
          ),
        ],
      ),
    );
  }
}
